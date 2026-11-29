import Foundation

/// The XMP gain-map description a gain map picture may carry where the file
/// has no ISO 21496-1 data (issue #286, ruling 17: macOS 26.7.2's Core Image
/// writes only this). AC19 limits it to what describes the gain map itself:
/// the nine `http://ns.adobe.com/hdr-gain-map/1.0/` parameters and Apple's
/// three `http://ns.apple.com/pixeldatainfo/1.0/` tags. Anything else, a
/// property, a namespace, a comment, a document type or entity, fails, so
/// nothing from the photo or the library can reach the export through it.
///
/// The packet is untrusted (Core Image's output): it is at most one APP1
/// segment long, refused outright if it holds a markup declaration (`<!`:
/// no document type, entity, comment or CDATA section, so no entity is ever
/// expanded or resolved), and read with Foundation's `XMLParser` with
/// external entities off. Values are checked by form (numbers, a Boolean, a
/// URN), so they can carry no text.
enum GainMapXMP {
    /// The payload that starts an XMP APP1 segment.
    static let identifier = Data("http://ns.adobe.com/xap/1.0/\u{0}".utf8)
    /// The most an APP1 segment holds after its identifier.
    static let limit = 65_533 - identifier.count

    static let gainMapNamespace = "http://ns.adobe.com/hdr-gain-map/1.0/"
    static let pixelDataNamespace = "http://ns.apple.com/pixeldatainfo/1.0/"
    static let rdfNamespace = "http://www.w3.org/1999/02/22-rdf-syntax-ns#"
    static let metaNamespace = "adobe:ns:meta/"

    struct Property: Hashable, CustomStringConvertible {
        var namespace: String
        var name: String
        var description: String { "\(namespace)\(name)" }
    }

    /// How a property's value is written.
    enum Value {
        /// A decimal number; `channels` allows an `rdf:Seq` of up to three (one per color channel).
        case number(channels: Bool)
        /// 0, 1, True or False.
        case boolean
        /// An unsigned 32-bit integer (a pixel format code).
        case code
        /// A URN of letters, digits and `:._-`.
        case urn
    }

    /// AC19's list, and nothing more.
    static let allowed: [Property: Value] = {
        var list: [Property: Value] = [:]
        for name in ["GainMapMin", "GainMapMax", "Gamma", "OffsetSDR", "OffsetHDR"] {
            list[Property(namespace: gainMapNamespace, name: name)] = .number(channels: true)
        }
        for name in ["Version", "BaseHeadroom", "AlternateHeadroom"] {
            list[Property(namespace: gainMapNamespace, name: name)] = .number(channels: false)
        }
        list[Property(namespace: gainMapNamespace, name: "BaseRenditionIsHDR")] = .boolean
        list[Property(namespace: pixelDataNamespace, name: "AuxiliaryImageType")] = .urn
        list[Property(namespace: pixelDataNamespace, name: "NativeFormat")] = .code
        list[Property(namespace: pixelDataNamespace, name: "StoredFormat")] = .code
        return list
    }()

    /// Without these there is no gain map to apply: its version, how far
    /// it brightens and the headroom that brightening is for.
    static let required: Set<Property> = ["Version", "GainMapMax", "AlternateHeadroom"]
        .reduce(into: []) { $0.insert(Property(namespace: gainMapNamespace, name: $1)) }

    /// The packet's properties and their values (a channel list joined by
    /// commas), or a reason it is refused.
    static func read(_ packet: Data) -> Result<[Property: String], Refusal> {
        guard !packet.isEmpty else { return .failure(Refusal("XMP packet is empty")) }
        guard packet.count <= limit else { return .failure(Refusal("XMP packet is longer than a segment")) }
        guard packet.range(of: Data("<!".utf8)) == nil else {
            return .failure(Refusal("XMP packet holds a markup declaration"))
        }
        let parser = XMLParser(data: packet)
        parser.shouldProcessNamespaces = true
        parser.shouldReportNamespacePrefixes = true
        parser.shouldResolveExternalEntities = false
        let reader = Reader()
        parser.delegate = reader
        let parsed = parser.parse()
        if let refusal = reader.refusal { return .failure(refusal) }
        guard parsed, reader.stack.isEmpty, reader.sawRDF else {
            return .failure(Refusal("XMP packet is not well-formed XMP"
                                    + (parser.parserError.map { " (\(($0 as NSError).code))" } ?? "")))
        }
        let missing = required.subtracting(reader.properties.keys)
        guard missing.isEmpty else {
            return .failure(Refusal("XMP packet lacks \(missing.map(\.name).sorted().joined(separator: ", "))"))
        }
        return .success(reader.properties)
    }

    struct Refusal: Error, Equatable {
        var reason: String
        init(_ reason: String) { self.reason = reason }
    }

    /// Whether `text` is a valid value of that form.
    static func isValid(_ text: String, as value: Value) -> Bool {
        switch value {
        case .number:
            return (1...32).contains(text.count) && text.allSatisfy { "0123456789+-.eE".contains($0) }
                && Double(text).map(\.isFinite) == true
        case .boolean:
            return ["0", "1", "True", "False"].contains(text)
        case .code:
            return (1...10).contains(text.count) && text.allSatisfy(\.isASCII) && UInt32(text) != nil
        case .urn:
            return (5...128).contains(text.count) && text.hasPrefix("urn:")
                && text.unicodeScalars.allSatisfy { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || ":._-".unicodeScalars.contains($0)) }
        }
    }

    /// Follows the parse, element by element. Used on one thread, by one
    /// parse, and dropped after it.
    private final class Reader: NSObject, XMLParserDelegate {
        enum Frame {
            case xmpmeta
            case rdf
            case description
            case property(Property, Value, hasList: Bool)
            case list(Property)
            case item(Property)
        }

        var stack: [Frame] = []
        var sawRDF = false
        var properties: [Property: String] = [:]
        var refusal: Refusal?
        /// Prefixes in scope, innermost last.
        private var prefixes: [String: [String]] = [:]
        private var text = ""
        private var items: [String] = []

        private static let namespaces: Set<String> = [metaNamespace, rdfNamespace, gainMapNamespace, pixelDataNamespace]

        private func refuse(_ parser: XMLParser, _ reason: String) {
            if refusal == nil { refusal = Refusal(reason) }
            parser.abortParsing()
        }

        /// An attribute's namespace and local name, from its qualified name.
        private func resolve(_ qualified: String) -> Property? {
            guard let colon = qualified.firstIndex(of: ":") else { return nil }
            let prefix = String(qualified[..<colon])
            guard let uri = prefixes[prefix]?.last else { return nil }
            return Property(namespace: uri, name: String(qualified[qualified.index(after: colon)...]))
        }

        private func record(_ property: Property, _ value: String, _ parser: XMLParser) {
            guard properties[property] == nil else { return refuse(parser, "XMP repeats \(property.name)") }
            properties[property] = value
        }

        func parser(_ parser: XMLParser, didStartMappingPrefix prefix: String, toURI namespaceURI: String) {
            guard Self.namespaces.contains(namespaceURI) else {
                return refuse(parser, "XMP declares another namespace: \(namespaceURI)")
            }
            prefixes[prefix, default: []].append(namespaceURI)
        }

        func parser(_ parser: XMLParser, didEndMappingPrefix prefix: String) {
            _ = prefixes[prefix]?.popLast()
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            guard refusal == nil else { return }
            let element = Property(namespace: namespaceURI ?? "", name: elementName)
            guard text.allSatisfy(\.isWhitespace) else { return refuse(parser, "XMP has text outside a value") }
            text = ""
            func noAttributes() -> Bool {
                if attributeDict.isEmpty { return true }
                refuse(parser, "XMP element \(elementName) has attributes")
                return false
            }
            switch stack.last {
            case nil:
                if element == Property(namespace: metaNamespace, name: "xmpmeta") {
                    for (name, value) in attributeDict {
                        guard resolve(name) == Property(namespace: metaNamespace, name: "xmptk"), value.count <= 64 else {
                            return refuse(parser, "XMP wrapper has attribute \(name)")
                        }
                    }
                    stack.append(.xmpmeta)
                } else if element == Property(namespace: rdfNamespace, name: "RDF"), !sawRDF {
                    guard noAttributes() else { return }
                    sawRDF = true
                    stack.append(.rdf)
                } else {
                    refuse(parser, "XMP starts with \(element)")
                }
            case .xmpmeta:
                guard element == Property(namespace: rdfNamespace, name: "RDF"), !sawRDF else {
                    return refuse(parser, "XMP wrapper holds \(element)")
                }
                guard noAttributes() else { return }
                sawRDF = true
                stack.append(.rdf)
            case .rdf:
                guard element == Property(namespace: rdfNamespace, name: "Description") else {
                    return refuse(parser, "XMP holds \(element) outside a description")
                }
                for (name, value) in attributeDict {
                    guard let property = resolve(name) else { return refuse(parser, "XMP attribute \(name) has no namespace") }
                    if property == Property(namespace: rdfNamespace, name: "about") {
                        guard value.isEmpty else { return refuse(parser, "XMP describes another resource") }
                        continue
                    }
                    guard let form = allowed[property] else { return refuse(parser, "XMP holds \(property)") }
                    guard isValid(value, as: form) else { return refuse(parser, "XMP value of \(property.name) is not a valid value") }
                    record(property, value, parser)
                }
                stack.append(.description)
            case .description:
                guard let form = allowed[element] else { return refuse(parser, "XMP holds \(element)") }
                guard noAttributes() else { return }
                stack.append(.property(element, form, hasList: false))
            case .property(let property, let form, hasList: false):
                guard case .number(channels: true) = form, element == Property(namespace: rdfNamespace, name: "Seq") else {
                    return refuse(parser, "XMP value of \(property.name) holds \(element)")
                }
                guard noAttributes() else { return }
                stack[stack.count - 1] = .property(property, form, hasList: true)
                items = []
                stack.append(.list(property))
            case .list(let property):
                guard element == Property(namespace: rdfNamespace, name: "li") else {
                    return refuse(parser, "XMP list of \(property.name) holds \(element)")
                }
                guard items.count < 3 else { return refuse(parser, "XMP list of \(property.name) has more than three items") }
                guard noAttributes() else { return }
                stack.append(.item(property))
            case .property, .item:
                refuse(parser, "XMP nests \(element) in a value")
            }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?) {
            guard refusal == nil, let frame = stack.popLast() else { return }
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            text = ""
            switch frame {
            case .property(let property, let form, hasList: false):
                guard isValid(value, as: form) else { return refuse(parser, "XMP value of \(property.name) is not a valid value") }
                record(property, value, parser)
            case .property(let property, _, hasList: true):
                guard value.isEmpty else { return refuse(parser, "XMP has text beside the list of \(property.name)") }
            case .list(let property):
                guard !items.isEmpty, value.isEmpty else {
                    return refuse(parser, "XMP list of \(property.name) is empty or holds text")
                }
                record(property, items.joined(separator: ","), parser)
            case .item(let property):
                guard isValid(value, as: .number(channels: true)) else {
                    return refuse(parser, "XMP value of \(property.name) is not a valid value")
                }
                items.append(value)
            case .xmpmeta, .rdf, .description:
                guard value.isEmpty else { return refuse(parser, "XMP has text outside a value") }
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            text += string
        }

        func parser(_ parser: XMLParser, foundProcessingInstructionWithTarget target: String, data: String?) {
            // The packet wrapper (`<?xpacket begin…?>`, `<?xpacket end…?>`), outside the XMP only.
            guard target == "xpacket", stack.isEmpty else { return refuse(parser, "XMP holds a processing instruction") }
        }

        func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
            refuse(parser, "XMP holds a CDATA section")
        }

        func parser(_ parser: XMLParser, foundComment comment: String) {
            refuse(parser, "XMP holds a comment")
        }

        func parser(_ parser: XMLParser, foundInternalEntityDeclarationWithName name: String, value: String?) {
            refuse(parser, "XMP declares an entity")
        }

        func parser(_ parser: XMLParser, foundExternalEntityDeclarationWithName name: String, publicID: String?,
                    systemID: String?) {
            refuse(parser, "XMP declares an entity")
        }

        func parser(_ parser: XMLParser, resolveExternalEntityName name: String, systemID: String?) -> Data? {
            refuse(parser, "XMP refers to an external entity")
            return nil
        }
    }
}
