import Cocoa

/// Timings and curves, after the motion scale of transitions.dev.
/// Every change takes effect at once. Motion only shows where things went, so no key ever waits for it.
enum Motion {
    static let quick = 0.15, fast = 0.25, strike = 0.5, slide = 0.4
    /// The way of a spring that sets off softly and does not swing, from 0 to 1.
    static func spring(_ time: Double) -> Double { 1 - (1 + 10 * time) * exp(-10 * time) }
    static let smooth = CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1)
    /// A pen that sets off, hurries and slows down.
    static let hand = CAMediaTimingFunction(controlPoints: 0.4, 0.1, 0.4, 1)

    static func isOn(_ window: NSWindow) -> Bool { window.isVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    static func run(_ duration: Double, _ curve: CAMediaTimingFunction = smooth, _ body: () -> Void) {
        NSAnimationContext.runAnimationGroup { $0.duration = duration; $0.timingFunction = curve; body() }
    }
    static func basic(_ path: String, _ from: Any, _ to: Any, _ duration: Double, _ curve: CAMediaTimingFunction = smooth) -> CABasicAnimation {
        let animation = CABasicAnimation(keyPath: path)
        animation.fromValue = from
        animation.toValue = to
        animation.duration = duration
        animation.timingFunction = curve
        // A frame drawn just before the start shows the start, not the end.
        animation.fillMode = .backwards
        return animation
    }
}

/// Lets rows slide from where they were to where they are, and opens and closes the space between them.
final class Slides: NSView {
    private var keys: [String] = [], tops: [CGFloat] = []
    struct Before { var tops: [String: CGFloat], order: [String], views: [String: NSView] }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Remembers the rows as they are laid out now.
    func settle(_ list: NSTableView, _ keys: [String]) {
        self.keys = keys
        tops = keys.indices.map { list.rect(ofRow: $0).minY }
    }
    /// The rows as they look on screen this moment, in the middle of a slide too. To be taken before the table reloads.
    func before(_ list: NSTableView) -> Before {
        let origin = list.visibleRect.minY
        var before = Before(tops: [:], order: keys, views: [:])
        for (key, top) in zip(keys, tops) { before.tops[key] = top - origin }
        let shown = list.rows(in: list.visibleRect)
        for index in shown.lowerBound..<shown.upperBound where keys.indices.contains(index) {
            guard let view = list.view(atColumn: 0, row: index, makeIfNecessary: false) else { continue }
            before.views[keys[index]] = view
            if let shift = view.layer?.presentation()?.value(forKeyPath: "transform.translation.y") as? CGFloat { before.tops[keys[index]]! += shift }
        }
        return before
    }

    func play(_ list: NSTableView, from before: Before, selected: String?) {
        let origin = list.visibleRect.minY, height = list.visibleRect.height
        let now = Dictionary(zip(keys, tops.map { $0 - origin }), uniquingKeysWith: { first, _ in first })
        func shift(_ key: String) -> CGFloat { before.tops[key]! - now[key]! }
        let mover = mover(before.order.filter { now[$0] != nil }, keys.filter { before.tops[$0] != nil })

        // The first row below a gap that stays is the edge that uncovers new rows and covers leaving ones.
        func edge(_ order: [String]) -> [String: String] {
            var found: [String: String] = [:], next: String?
            for key in order.reversed() {
                if before.tops[key] != nil && now[key] != nil && key != mover { next = key } else { found[key] = next }
            }
            return found
        }
        let shown = list.rows(in: list.visibleRect), opening = edge(keys), closing = edge(before.order)
        for index in shown.lowerBound..<shown.upperBound where keys.indices.contains(index) {
            guard let view = list.view(atColumn: 0, row: index, makeIfNecessary: true), let layer = view.layer else { continue }
            let key = keys[index]
            list.rowView(atRow: index, makeIfNecessary: false)?.layer?.zPosition = key == mover ? 1 : 0
            if before.tops[key] == nil {
                layer.add(Motion.basic("opacity", 0, 1, Motion.fast), forKey: "opacity")
                if let next = opening[key] { wipe(layer, view.bounds.width, from: before.tops[next]! - now[key]!, to: now[next]! - now[key]!) }
            } else if abs(shift(key)) > 0.5 {
                // Rows that come from far outside the window start at its edge.
                let from = min(max(shift(key), -height), height)
                layer.add(Motion.basic("transform.translation.y", from, 0, Motion.fast), forKey: "slide")
                // A moved row covers the lines it passes. The selected one has the highlight behind it instead.
                if key == mover, key != selected, let paper = window?.backgroundColor {
                    effectiveAppearance.performAsCurrentDrawingAppearance {
                        layer.add(Motion.basic("backgroundColor", paper.cgColor, paper.cgColor, Motion.fast), forKey: "cover")
                    }
                }
            }
        }
        for (key, view) in before.views where now[key] == nil {
            view.frame = NSRect(x: 0, y: before.tops[key]!, width: bounds.width, height: view.frame.height)
            view.setAccessibilityElement(false)
            addSubview(view)
            guard let layer = view.layer else { view.removeFromSuperview(); continue }
            CATransaction.begin()
            CATransaction.setCompletionBlock { view.removeFromSuperview() }
            layer.opacity = 0
            layer.add(Motion.basic("opacity", 1, 0, Motion.quick), forKey: "opacity")
            if let next = closing[key] { wipe(layer, bounds.width, from: before.tops[next]! - before.tops[key]!, to: now[next]! - before.tops[key]!) }
            CATransaction.commit()
        }
    }

    /// Shows a row only down to an edge that moves with the row below it.
    private func wipe(_ layer: CALayer, _ width: CGFloat, from: CGFloat, to: CGFloat) {
        let mask = CALayer(), tall: CGFloat = 4000
        mask.backgroundColor = .black
        mask.anchorPoint = CGPoint(x: 0, y: 1)
        mask.bounds = CGRect(x: 0, y: 0, width: width, height: tall)
        mask.position = CGPoint(x: 0, y: to)
        layer.mask = mask
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak layer] in if layer?.mask === mask { layer?.mask = nil } }
        mask.add(Motion.basic("position.y", from, to, Motion.fast), forKey: "wipe")
        CATransaction.commit()
    }
    /// The one row that changed its place among the others.
    private func mover(_ old: [String], _ new: [String]) -> String? {
        guard old != new else { return nil }
        let place = Dictionary(uniqueKeysWithValues: old.enumerated().map { ($1, $0) })
        return new.enumerated().max { abs($0.offset - place[$0.element]!) < abs($1.offset - place[$1.element]!) }?.element
    }
}

/// The sheet of an open task as it is crumpled or uncrumpled, over the list.
final class Sheets: NSView {
    private var paper: Crumple?
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// The part of the sheet that is in sight, with its place in this view. To be taken before the table reloads when a task closes.
    func picture(_ list: NSTableView, _ sheet: NSRect?) -> (image: CGImage, place: NSRect)? {
        guard let sheet = sheet?.insetBy(dx: -12, dy: 0).intersection(list.visibleRect), sheet.height > 1, let image = list.bitmapImageRepForCachingDisplay(in: sheet) else { return nil }
        list.cacheDisplay(in: sheet, to: image)
        return image.cgImage.map { ($0, sheet.offsetBy(dx: -list.visibleRect.minX, dy: -list.visibleRect.minY)) }
    }
    /// `ball` is where the line of the task stands in the list. With a `head` the sheet opens, and the list only shows down to there until it lies.
    func play(_ picture: (image: CGImage, place: NSRect), ball: NSPoint, over list: NSTableView, below head: CGFloat? = nil) {
        stop()
        guard let paper = Crumple(picture.image, sheet: picture.place, ball: ball, size: bounds.size, scale: window?.backingScaleFactor ?? 2) else { return }
        self.paper = paper
        layer = paper
        wantsLayer = true
        isHidden = false
        // Keys already work on the hidden sheet.
        if let head {
            let mask = CALayer()
            mask.backgroundColor = .black
            mask.frame = CGRect(x: 0, y: 0, width: list.bounds.width, height: head)
            list.layer?.mask = mask
        }
        paper.play(opens: head != nil) { [weak self, weak list] in
            list?.layer?.mask = nil
            self?.isHidden = true
            self?.paper = nil
        }
    }
    func stop() { paper?.end() }
}
