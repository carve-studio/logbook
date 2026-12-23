import Cocoa
import IOSurface
import Metal
import simd

/// The liquid bridge between the menu bar icon and the window. A drop reaches down from the menu bar, the window bulges toward it, and both run together.
/// Both parts lie in clear windows of their own that no click reaches. The drop stays at the menu bar, behind the window. The bulge moves along with the window,
/// so it never comes off when a picture is late. They overlap in the middle.
final class Bridge {
    /// In points from the top left of the picture. The order is the one of the shader.
    struct Shape {
        var window = SIMD4<Float>.zero, color = SIMD4<Float>.zero, anchor = SIMD2<Float>.zero, scale: Float = 2, bond: Float = 0, part = SIMD2<Float>(0, 1)
    }
    static let size = NSSize(width: 560, height: 260)

    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct Shape { float4 window; float4 color; float2 anchor; float scale; float bond; float2 part; };

    vertex float4 cover(uint id [[vertex_id]]) { return float4(id == 1 ? 3 : -1, id == 2 ? 3 : -1, 0, 1); }

    static float box(float2 p, float4 b, float r) {
        float2 q = abs(p - b.xy - b.zw / 2) - b.zw / 2 + r;
        return length(max(q, 0)) + min(max(q.x, q.y), 0.0) - r;
    }
    static float strand(float2 p, float2 a, float2 b) {
        float2 ab = b - a;
        return length(p - a - ab * saturate(dot(p - a, ab) / max(dot(ab, ab), 0.001)));
    }
    static float melt(float a, float b, float k) { float h = max(k - abs(a - b), 0.0) / k; return min(a, b) - h * h * k / 4; }

    fragment float4 liquid(float4 at [[position]], constant Shape &s [[buffer(0)]]) {
        float2 p = at.xy / s.scale;
        float window = box(p, s.window, 14);
        float2 edge = float2(clamp(s.anchor.x, s.window.x + 30, s.window.x + s.window.z - 30), s.window.y);
        float2 way = edge - s.anchor;
        float gap = length(way);
        way /= max(gap, 0.01);
        // Drop and bulge grow toward each other. Without a bond both are gone behind their edges.
        float stretch = s.bond * min(gap * 0.4, 40.0), thick = mix(-3.0, 6.0, s.bond);
        float drop = strand(p, s.anchor, s.anchor + way * max(stretch - thick, 0.0)) - thick;
        float bulge = strand(p, edge, edge - way * max(stretch - thick, 0.0)) - thick;
        // Each one flows out of its own edge and into the other. Away from the middle nothing melts, so the bridge stays a neck.
        float top = melt(drop, p.y - s.anchor.y + 1, 1 + 30 * s.bond), low = melt(bulge, window, 1 + 40 * s.bond);
        float2 from = p - s.anchor;
        float aside = abs(from.x * way.y - from.y * way.x);
        float all = melt(top, low, 1 + (14 + gap * 0.4) * s.bond * (1 - smoothstep(8.0, 60.0, aside)));
        float ink = saturate(0.5 - all * s.scale);
        // The window draws itself. Only its first points are covered, so no seam shows while both move.
        ink *= saturate((window + 5) * s.scale) * (1 - smoothstep(60.0, 70.0, aside));
        float along = dot(from, way) / max(gap, 0.01);
        if (along < s.part.x || along > s.part.y) ink = 0;
        return float4(s.color.rgb, 1) * ink * s.color.a;
    }
    """
    private let device: MTLDevice, queue: MTLCommandQueue, state: MTLRenderPipelineState
    private let drop: Pane, bulge: Pane

    /// Nil on a Mac without Metal. The window is pulled all the same.
    init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(), let library = try? device.makeLibrary(source: Self.shader, options: nil) else { return nil }
        let plan = MTLRenderPipelineDescriptor()
        plan.vertexFunction = library.makeFunction(name: "cover")
        plan.fragmentFunction = library.makeFunction(name: "liquid")
        plan.colorAttachments[0].pixelFormat = .bgra8Unorm
        guard let state = try? device.makeRenderPipelineState(descriptor: plan) else { return nil }
        self.device = device; self.queue = queue; self.state = state
        drop = Pane(device)
        bulge = Pane(device)
        // The first picture takes a third of a second, so it is drawn before anyone drags.
        let plain = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 8, height: 8, mipmapped: false)
        plain.usage = .renderTarget
        plain.storageMode = .private
        if let texture = device.makeTexture(descriptor: plain) { draw(Shape(), on: texture)?.commit() }
    }

    /// Draws the bridge from a point on the lower edge of the menu bar to the window.
    func show(_ root: NSPoint, _ window: NSWindow, _ bond: CGFloat) {
        guard bond > 0.01 else { return hide() }
        let edge = min(max(root.x, window.frame.minX + 30), window.frame.maxX - 30)
        var color = NSColor.white
        window.effectiveAppearance.performAsCurrentDrawingAppearance { color = window.backgroundColor.usingColorSpace(.sRGB) ?? .white }
        for (pane, middle, top, part) in [(bulge, edge, window.frame.maxY + Self.size.height - 10, SIMD2<Float>(0.25, .infinity)), (drop, root.x, root.y, SIMD2<Float>(-.infinity, 0.75))] {
            let panel = pane.panel, frame = NSRect(x: middle - Self.size.width / 2, y: top - Self.size.height, width: Self.size.width, height: Self.size.height)
            panel.setFrameOrigin(frame.origin)
            var shape = Shape()
            shape.window = SIMD4(Float(window.frame.minX - frame.minX), Float(top - window.frame.maxY), Float(window.frame.width), Float(window.frame.height))
            shape.color = SIMD4(Float(color.redComponent), Float(color.greenComponent), Float(color.blueComponent), 1)
            shape.anchor = SIMD2(Float(root.x - frame.minX), Float(top - root.y))
            shape.scale = Float(panel.backingScaleFactor)
            shape.bond = Float(bond)
            shape.part = part
            pane.show(panel.backingScaleFactor) { draw(shape, on: $0) }
            if !panel.isVisible || panel.level != window.level {
                panel.level = window.level
                // A child stays in front of the window when that is raised.
                if pane === bulge { window.addChildWindow(panel, ordered: .above) } else { panel.order(.below, relativeTo: window.windowNumber) }
            }
        }
    }
    func hide() {
        bulge.panel.parent?.removeChildWindow(bulge.panel)
        for pane in [drop, bulge] where pane.panel.isVisible { pane.panel.orderOut(nil) }
    }

    func draw(_ shape: Shape, on texture: MTLTexture) -> MTLCommandBuffer? {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let work = queue.makeCommandBuffer(), let pen = work.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        var shape = shape
        pen.setRenderPipelineState(state)
        pen.setFragmentBytes(&shape, length: MemoryLayout<Shape>.stride, index: 0)
        pen.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        pen.endEncoding()
        return work
    }
}

/// A clear window with a picture from the graphics card. A Metal layer can block for a second when it waits for a free picture, and the drag with it.
/// So the pane has pictures of its own and leaves one out when none is free.
private final class Pane {
    /// It may reach past the top of the screen, where macOS would push it down.
    private final class Glass: NSPanel {
        override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect { frame }
    }
    private let device: MTLDevice, layer = CALayer()
    private var sheets: [(surface: IOSurface, texture: MTLTexture)] = [], drawing: Set<Int> = []
    let panel: NSPanel = Glass(contentRect: NSRect(origin: .zero, size: Bridge.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    init(_ device: MTLDevice) {
        self.device = device
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let view = NSView(frame: NSRect(origin: .zero, size: Bridge.size))
        view.layer = layer
        view.wantsLayer = true
        panel.contentView = view
    }
    func show(_ scale: CGFloat, _ draw: (MTLTexture) -> MTLCommandBuffer?) {
        let wide = Int(Bridge.size.width * scale), high = Int(Bridge.size.height * scale)
        if sheets.first?.texture.width != wide && drawing.isEmpty {
            let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: wide, height: high, mipmapped: false)
            plan.usage = .renderTarget
            sheets = (0..<3).compactMap { _ in
                guard let surface = IOSurface(properties: [.width: wide, .height: high, .bytesPerElement: 4, .pixelFormat: kCVPixelFormatType_32BGRA]),
                      let texture = device.makeTexture(descriptor: plan, iosurface: surface, plane: 0) else { return nil }
                if let space = CGColorSpace(name: CGColorSpace.sRGB)?.copyPropertyList() { IOSurfaceSetValue(surface, kIOSurfaceColorSpace, space) }
                return (surface, texture)
            }
            layer.contentsScale = scale
        }
        guard let free = sheets.indices.first(where: { !drawing.contains($0) && !sheets[$0].surface.isInUse }), let work = draw(sheets[free].texture) else { return }
        drawing.insert(free)
        work.addCompletedHandler { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.drawing.remove(free)
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                self.layer.contents = self.sheets[free].surface
                CATransaction.commit()
            }
        }
        work.commit()
    }
}
