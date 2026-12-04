import Foundation

/// The guide's inline Markdown: code spans, bold, emphasis and links between topics.
/// Nothing else is in the guide, and nothing else is read (a `[text](address)` whose
/// address is not a topic is an error, so no link leaves the book).
indirect enum Inline: Equatable {
    case text(String)
    case code(String)
    case strong([Inline])
    case emphasis([Inline])
    /// A link to a topic, by its anchor (`#publishing-again`).
    case link([Inline], anchor: String)

    /// The text without markup, for titles, descriptions and the like.
    var plain: String {
        switch self {
        case .text(let text), .code(let text): text
        case .strong(let inner), .emphasis(let inner), .link(let inner, _): inner.plain
        }
    }
}

extension [Inline] {
    var plain: String { map(\.plain).joined() }
}

enum InlineParser {
    static func parse(_ source: String, line: Int) throws -> [Inline] {
        try parse(Array(source), line: line)
    }

    private static func parse(_ chars: [Character], line: Int) throws -> [Inline] {
        var result: [Inline] = []
        var literal = ""
        func flush() {
            if !literal.isEmpty { result.append(.text(literal)); literal = "" }
        }
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "`", let end = chars[(i + 1)...].firstIndex(of: "`") {
                flush()
                result.append(.code(String(chars[(i + 1)..<end])))
                i = end + 1
            } else if c == "[", let (inner, anchor, next) = link(in: chars, at: i) {
                guard anchor.hasPrefix("#"), anchor.count > 1 else {
                    throw HelpBookError("link to “\(anchor)” leaves the book; only links to topics (#anchor) are kept, "
                                        + "so mark the text <!-- book: not-in-book --> or remove the link", line: line)
                }
                flush()
                result.append(.link(try parse(inner, line: line), anchor: String(anchor.dropFirst())))
                i = next
            } else if c == "*", i + 1 < chars.count, chars[i + 1] == "*",
                      let end = closing(["*", "*"], in: chars, from: i + 2) {
                flush()
                result.append(.strong(try parse(Array(chars[(i + 2)..<end]), line: line)))
                i = end + 2
            } else if c == "*", i + 1 < chars.count, chars[i + 1] != " ", chars[i + 1] != "*",
                      let end = closing(["*"], in: chars, from: i + 1), chars[end - 1] != " " {
                flush()
                result.append(.emphasis(try parse(Array(chars[(i + 1)..<end]), line: line)))
                i = end + 1
            } else {
                literal.append(c)
                i += 1
            }
        }
        flush()
        return result
    }

    /// `[text](address)` at `start`: the text's characters, the address, and the index after it.
    private static func link(in chars: [Character], at start: Int) -> ([Character], String, Int)? {
        var depth = 0
        var i = start
        while i < chars.count {
            if chars[i] == "[" { depth += 1 }
            if chars[i] == "]" {
                depth -= 1
                if depth == 0 { break }
            }
            i += 1
        }
        guard i < chars.count, i + 1 < chars.count, chars[i + 1] == "(",
              let close = chars[(i + 2)...].firstIndex(of: ")") else { return nil }
        return (Array(chars[(start + 1)..<i]), String(chars[(i + 2)..<close]), close + 1)
    }

    /// The index of the next `marker` run that is not part of a longer run of `*`.
    private static func closing(_ marker: [Character], in chars: [Character], from: Int) -> Int? {
        var i = from
        while i + marker.count <= chars.count {
            if chars[i] == "`", let end = chars[(i + 1)...].firstIndex(of: "`") {
                i = end + 1
                continue
            }
            if Array(chars[i..<(i + marker.count)]) == marker, i > from {
                return i
            }
            i += 1
        }
        return nil
    }
}
