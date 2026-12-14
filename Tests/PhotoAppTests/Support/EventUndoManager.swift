import Foundation

/// An undo manager that groups the way AppKit's event loop does, without
/// the event loop: a group is opened by the first registration of an event
/// and closed when the event ends (`ScratchLibrary.inEvent`), so an event
/// that registers nothing leaves no step behind, exactly as with
/// `groupsByEvent` in the app.
///
/// `groupsByEvent` itself can't be used here: it closes its group when the
/// main run loop next goes idle, which in a test run is a matter of timing.
/// Opening a group around every simulated event instead would leave empty
/// steps (`UndoManager` keeps them), which the app never has.
///
/// It matches AppKit only for registrations made synchronously within one
/// event. A registration made later, after an `await` (History's revert, a
/// measuring paste), opens a group that stays open until the next `inEvent`,
/// `undo` or `redo`, so two such registrations from one action are one step
/// here, while the app, which closes each automatic group at the end of its
/// own run-loop pass, has two. Don't use this to assert "one undo step" for
/// an action that registers after an await.
final class EventUndoManager: UndoManager {
    /// Registrations since this manager was made, undo and redo's own
    /// included.
    private(set) var registrations = 0
    /// The open group is the current event's, opened by its first registration.
    private var eventGroupIsOpen = false

    override init() {
        super.init()
        groupsByEvent = false
    }

    override func __registerUndoWithTarget(_ target: Any, handler undoHandler: @escaping @MainActor (Any) -> Void) {
        openEventGroupIfNeeded()
        registrations += 1
        super.__registerUndoWithTarget(target, handler: undoHandler)
    }

    override func registerUndo(withTarget target: Any, selector: Selector, object anObject: Any?) {
        openEventGroupIfNeeded()
        registrations += 1
        super.registerUndo(withTarget: target, selector: selector, object: anObject)
    }

    /// Ends the current event: its group, if it registered anything, becomes
    /// one undo step.
    func endEvent() {
        guard eventGroupIsOpen else { return }
        eventGroupIsOpen = false
        endUndoGrouping()
    }

    override func undo() {
        endEvent()
        super.undo()
    }

    override func redo() {
        endEvent()
        super.redo()
    }

    /// Undo and redo open their own group; a registration made while they
    /// run goes into it, as in the app.
    private func openEventGroupIfNeeded() {
        guard groupingLevel == 0 else { return }
        beginUndoGrouping()
        eventGroupIsOpen = true
    }
}
