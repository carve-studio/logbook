import Cocoa

/// The attraction of the menu bar icon to a window that is dragged near it. All points are the middle of the window's top edge.
/// The window hangs on a spring, so the icon reels it in even while the pointer rests.
struct Magnet {
    /// Where the window starts to lean, where the icon grabs it, and how far it has to be pulled to come off again.
    static let reach: CGFloat = 240, grab: CGFloat = 110, release: CGFloat = 170
    private static let stiffness: CGFloat = 520, damping: CGFloat = 34

    var held: Bool
    /// How much of the bridge between icon and window is there, from 0 to 1.
    private(set) var bond: CGFloat = 0
    private var off = CGVector.zero, speed = CGVector.zero
    init(held: Bool) { self.held = held }

    /// Where the window is after `time` when the pointer wants it at `free`. `still` leaves out the spring.
    mutating func drag(_ free: NSPoint, dock: NSPoint, time: CGFloat, still: Bool = false) -> NSPoint {
        let away = CGVector(dx: free.x - dock.x, dy: free.y - dock.y), far = hypot(away.dx, away.dy)
        let holds = far < (held ? Self.release : Self.grab)
        if holds != held {
            // The window stays where it is and only the place it hangs on changes.
            let side: CGFloat = holds ? 1 : -1
            off.dx += side * away.dx
            off.dy += side * away.dy
            held = holds
        }
        let near = max(0, min(1, (Self.reach - far) / (Self.reach - Self.grab)))
        // A held window strains a little toward the pointer, a free one leans toward the icon.
        let share = held ? 0.07 : -0.35 * near * near
        step(to: CGVector(dx: away.dx * share, dy: away.dy * share), bond: held ? 1 : near, time, still)
        let base = held ? dock : free
        return NSPoint(x: base.x + off.dx, y: base.y + off.dy)
    }
    /// The same after the pointer let go: a held window goes home, a free one stays at `point`, and the bridge closes. Nil when all is at rest.
    mutating func settle(_ point: NSPoint, dock: NSPoint, time: CGFloat, still: Bool = false) -> NSPoint? {
        if !held { off = .zero; speed = .zero }
        let home = hypot(off.dx, off.dy) < 0.5 && hypot(speed.dx, speed.dy) < 10
        if home && bond < 0.02 { return nil }
        // The bridge holds until the window has almost arrived.
        step(to: .zero, bond: hypot(off.dx, off.dy) < 5 || !held ? 0 : 1, time, still)
        return held ? NSPoint(x: dock.x + off.dx, y: dock.y + off.dy) : point
    }
    private mutating func step(to goal: CGVector, bond goalBond: CGFloat, _ time: CGFloat, _ still: Bool) {
        if still { off = goal; speed = .zero; bond = 0; return }
        let time = min(time, 0.05), steps = max(1, (time * 480).rounded(.up)), part = time / steps
        for _ in 0..<Int(steps) {
            speed.dx += ((goal.dx - off.dx) * Self.stiffness - speed.dx * Self.damping) * part
            speed.dy += ((goal.dy - off.dy) * Self.stiffness - speed.dy * Self.damping) * part
            off.dx += speed.dx * part
            off.dy += speed.dy * part
        }
        bond += (goalBond - bond) * (1 - exp(-16 * time))
    }
}

/// The window of Logbook. A drag on any place that has no use for it moves the window.
final class Panel: NSPanel {
    var pointer: () -> NSPoint = { NSEvent.mouseLocation }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        guard event.type == .leftMouseDown, let app = delegate as? App, app.grabs(event.locationInWindow) else { return super.sendEvent(event) }
        app.arrive()
        let from = pointer(), start = frame
        var moves = false
        while true {
            // The spring needs a beat of its own once the window moves.
            let next = nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: moves ? Date(timeIntervalSinceNow: 1 / 120) : .distantFuture, inMode: .eventTracking, dequeue: true)
            let to = pointer()
            if let next, next.type == .leftMouseUp {
                if moves { return app.letGoOfWindow() }
                // It was a click after all. The release goes first in line, because a view may wait for it.
                NSApp.postEvent(next, atStart: true)
                return super.sendEvent(event)
            }
            if !moves {
                guard hypot(to.x - from.x, to.y - from.y) > 4 else { continue }
                moves = true
                if !isKeyWindow { makeKeyAndOrderFront(nil) }
            }
            app.dragWindow(to: start.offsetBy(dx: to.x - from.x, dy: to.y - from.y), pointer: to)
        }
    }
}
