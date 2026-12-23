import Metal
import QuartzCore
import simd

/// A picture of a sheet of paper that is crumpled into a ball, or uncrumpled out of one. For the Mac and the iPhone.
/// The sheet breaks into uneven facets, draws together and rolls up at the end.
final class Crumple: CAMetalLayer {
    static let open = 0.38, close = 0.32

    /// In points from the top left of the layer. The order is the one of the shader.
    private struct Shape { var sheet = SIMD4<Float>.zero, ball = SIMD2<Float>.zero, size = SIMD2<Float>.zero, crumpled: Float = 0, shade: Float = 0 }
    private static let cells = 72
    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct Shape { float4 sheet; float2 ball; float2 size; float crumpled; float shade; };
    struct Dot { float4 at [[position]]; float2 uv; float fold; float roll; float ink; };

    static float3 random(float2 p) {
        float3 q = fract(p.xyx * float3(0.1031, 0.1030, 0.0973));
        q += dot(q, q.yxz + 33.33);
        return fract((q.xxy + q.yzz) * q.zyx) * 2 - 1;
    }
    // Flat facets between random corners on a grid of triangles.
    static float3 facets(float2 p) {
        float2 skewed = p + (p.x + p.y) * 0.366, corner = floor(skewed), in = skewed - corner;
        float2 middle = in.x > in.y ? float2(1, 0) : float2(0, 1);
        float far = min(in.x, in.y), near = 1 - max(in.x, in.y);
        return random(corner) * near + random(corner + middle) * (1 - near - far) + random(corner + 1) * far;
    }
    // Where a point of the flat sheet is, from the middle of the paper.
    static float3 crease(float2 flat, float2 sheet, float fold, float roll) {
        float2 q = flat + 500 + facets(flat / 130 + 40).xy * 30;
        float3 bump = facets(q / 88) + facets(q / 41) * 0.5 + facets(q / 19) * 0.2;
        float3 p = float3(flat * mix(1.0, 0.3, fold) + bump.xy * 20 * fold, bump.z * 34 * fold);
        float2 way = flat / sheet * 2;
        float tilt = min(length(way), 1.4) * 1.57;
        float3 ball = float3(normalize(way + 0.0001) * sin(tilt), cos(tilt)) * (27 + bump.z * 7) + bump * 4;
        return mix(p, ball, roll);
    }
    vertex Dot fold(uint id [[vertex_id]], constant Shape &s [[buffer(0)]]) {
        const float2 corners[6] = { {0, 0}, {1, 0}, {0, 1}, {1, 0}, {1, 1}, {0, 1} };
        uint cell = id / 6;
        Dot out;
        out.uv = (float2(cell % CELLS, cell / CELLS) + corners[id % 6]) / CELLS;
        out.fold = smoothstep(0.0, 0.75, s.crumpled);
        out.roll = smoothstep(0.35, 0.8, s.crumpled);
        out.ink = 1 - smoothstep(0.9, 1.0, s.crumpled);
        float3 p = crease((out.uv - 0.5) * s.sheet.zw, s.sheet.zw, out.fold, out.roll) * (1 - 0.7 * smoothstep(0.8, 1.0, s.crumpled));
        float2 at = mix(s.sheet.xy + s.sheet.zw / 2, s.ball, smoothstep(0.15, 0.95, s.crumpled)) + p.xy + float2(0, 7) * s.shade * out.fold;
        out.at = float4(at.x / s.size.x * 2 - 1, 1 - at.y / s.size.y * 2, s.shade > 0 ? 0.99 : 0.5 - p.z / 2000, 1);
        return out;
    }
    fragment float4 paper(Dot in [[stage_in]], constant Shape &s [[buffer(0)]], texture2d<float> picture [[texture(0)]]) {
        constexpr sampler soft(filter::linear, mip_filter::linear);
        float4 color = picture.sample(soft, in.uv);
        if (color.a < 0.01) discard_fragment();
        if (s.shade > 0) return float4(0, 0, 0, 0.16) * color.a * in.fold * in.ink;
        // Paper that lies flat keeps its color. The light is taken for each dot, so creases stay sharp between the corners of the mesh.
        float2 flat = (in.uv - 0.5) * s.sheet.zw;
        float3 p = crease(flat, s.sheet.zw, in.fold, in.roll);
        float3 face = normalize(cross(crease(flat + float2(1, 0), s.sheet.zw, in.fold, in.roll) - p, crease(flat + float2(0, 1), s.sheet.zw, in.fold, in.roll) - p));
        if (face.z < 0) face = -face;
        float light = 0.6 + 0.578 * saturate(dot(face, normalize(float3(-0.5, -0.6, 0.75))));
        color.rgb *= mix(float3(1), light * float3(1, 0.985, 0.95), smoothstep(0.0, 0.25, in.fold));
        return min(color, color.a) * in.ink;
    }
    """.replacingOccurrences(of: "CELLS", with: "\(cells)")

    /// What every sheet needs once. The shader takes a moment to compile, so the apps ask for it at their start.
    private struct Press { let device: MTLDevice, queue: MTLCommandQueue, state: MTLRenderPipelineState, depth: MTLDepthStencilState }
    private static let press: Press? = {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(), let library = try? device.makeLibrary(source: shader, options: nil) else { return nil }
        let plan = MTLRenderPipelineDescriptor(), near = MTLDepthStencilDescriptor()
        plan.vertexFunction = library.makeFunction(name: "fold")
        plan.fragmentFunction = library.makeFunction(name: "paper")
        plan.rasterSampleCount = 4
        plan.depthAttachmentPixelFormat = .depth32Float
        let color = plan.colorAttachments[0]!
        color.pixelFormat = .bgra8Unorm
        color.isBlendingEnabled = true
        color.sourceRGBBlendFactor = .one
        color.sourceAlphaBlendFactor = .one
        color.destinationRGBBlendFactor = .oneMinusSourceAlpha
        color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        near.depthCompareFunction = .less
        near.isDepthWriteEnabled = true
        guard let state = try? device.makeRenderPipelineState(descriptor: plan), let depth = device.makeDepthStencilState(descriptor: near) else { return nil }
        return Press(device: device, queue: queue, state: state, depth: depth)
    }()
    static func prepare() { DispatchQueue.global(qos: .utility).async { _ = press } }

    private var shape = Shape(), picture: MTLTexture?, smooth: MTLTexture?, deep: MTLTexture?, timer: Timer?, done: (() -> Void)?

    /// `sheet` is the place of the picture and `ball` the point the paper comes from or goes to, both in points from the top left of the layer.
    /// Nil without Metal. The sheet then opens and closes without a motion.
    init?(_ image: CGImage, sheet: CGRect, ball: CGPoint, size: CGSize, scale: CGFloat) {
        guard let press = Self.press, size.width >= 1, size.height >= 1, let picture = Self.texture(image, press) else { return nil }
        super.init()
        device = press.device
        pixelFormat = .bgra8Unorm
        colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        isOpaque = false
        // The first picture has to stand in the same moment the sheet itself goes.
        presentsWithTransaction = true
        contentsScale = scale
        drawableSize = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        frame = CGRect(origin: .zero, size: size)
        self.picture = picture
        shape.sheet = SIMD4(Float(sheet.minX), Float(sheet.minY), Float(sheet.width), Float(sheet.height))
        shape.ball = SIMD2(Float(ball.x), Float(ball.y))
        shape.size = SIMD2(Float(size.width), Float(size.height))
        func buffer(_ format: MTLPixelFormat) -> MTLTexture? {
            let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: Int(drawableSize.width), height: Int(drawableSize.height), mipmapped: false)
            plan.textureType = .type2DMultisample
            plan.sampleCount = 4
            plan.usage = .renderTarget
            plan.storageMode = .private
            return press.device.makeTexture(descriptor: plan)
        }
        smooth = buffer(.bgra8Unorm)
        deep = buffer(.depth32Float)
    }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { nil }

    private static func texture(_ image: CGImage, _ press: Press) -> MTLTexture? {
        let wide = image.width, high = image.height, plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: wide, height: high, mipmapped: true)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let page = CGContext(data: nil, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: wide * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
              let texture = press.device.makeTexture(descriptor: plan) else { return nil }
        page.draw(image, in: CGRect(x: 0, y: 0, width: wide, height: high))
        guard let data = page.data, let work = press.queue.makeCommandBuffer(), let pen = work.makeBlitCommandEncoder() else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, wide, high), mipmapLevel: 0, withBytes: data, bytesPerRow: wide * 4)
        pen.generateMipmaps(for: texture)
        pen.endEncoding()
        work.commit()
        return texture
    }

    /// Runs once and draws its first picture at once.
    func play(opens: Bool, done: @escaping () -> Void) {
        self.done = done
        let began = CACurrentMediaTime(), length = opens ? Self.open : Self.close
        draw(Self.crumpled(0, opens: opens))
        let timer = Timer(timeInterval: 1 / 120, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            let time = (CACurrentMediaTime() - began) / length
            self.draw(Self.crumpled(min(time, 1), opens: opens))
            if time >= 1 { self.end() }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }
    /// Ends it early as well.
    func end() {
        timer?.invalidate()
        timer = nil
        let done = done
        self.done = nil
        done?()
    }
    /// Paper springs open and settles slowly. It gives in slowly and then collapses.
    static func crumpled(_ time: Double, opens: Bool) -> Double { opens ? 0.95 * pow(1 - time, 1.7) : pow(time, 1.5) }

    func draw(_ crumpled: Double) {
        guard let drawable = nextDrawable(), let work = Self.press?.queue.makeCommandBuffer() else { return }
        encode(crumpled, on: drawable.texture, work)
        if presentsWithTransaction {
            work.commit()
            work.waitUntilScheduled()
            drawable.present()
            // Without other changes on the screen nothing would show the later pictures.
            presentsWithTransaction = false
        } else {
            work.present(drawable)
            work.commit()
        }
    }
    func encode(_ crumpled: Double, on texture: MTLTexture, _ work: MTLCommandBuffer) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = smooth
        pass.colorAttachments[0].resolveTexture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.depthAttachment.texture = deep
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        guard let press = Self.press, let pen = work.makeRenderCommandEncoder(descriptor: pass) else { return }
        pen.setRenderPipelineState(press.state)
        pen.setDepthStencilState(press.depth)
        pen.setFragmentTexture(picture, index: 0)
        shape.crumpled = Float(crumpled)
        // The shadow lies behind the paper.
        for shade in [Float(1), 0] {
            shape.shade = shade
            pen.setVertexBytes(&shape, length: MemoryLayout<Shape>.stride, index: 0)
            pen.setFragmentBytes(&shape, length: MemoryLayout<Shape>.stride, index: 0)
            pen.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: Self.cells * Self.cells * 6)
        }
        pen.endEncoding()
    }
}
