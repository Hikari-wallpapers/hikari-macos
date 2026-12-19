import AppKit
import Metal
import MetalKit
import ScreenSaver
import simd

private struct SaverUniforms {
    var time: Float
    var audioLevel: Float
    var resolution: SIMD2<Float>
    var mouse: SIMD2<Float>
    var padding: SIMD2<Float>
    var primary: SIMD4<Float>
    var secondary: SIMD4<Float>
    var accent: SIMD4<Float>
}

/// Companion macOS Screen Saver rendering ANY of Hikari's 9 procedural Metal shaders,
/// synced with the active wallpaper state in ~/Library/Application Support/Hikari/shared_widget_state.json.
@objc(HikariScreenSaverView)
public final class HikariScreenSaverView: ScreenSaverView, MTKViewDelegate {
    private var mtkView: MTKView?
    private var commandQueue: MTLCommandQueue?
    private var pipeline: MTLRenderPipelineState?
    private var shaderType: String = "aurora"
    private var elapsed: Float = 0
    private var speed: Float = 1.0
    private var primary = SIMD3<Float>(0.04, 0.07, 0.17)
    private var secondary = SIMD3<Float>(0.19, 0.91, 0.51)
    private var accent = SIMD3<Float>(0.36, 0.75, 0.75)
    private var lastTick = Date()

    private static let fragmentMap: [String: String] = [
        "aurora": "auroraFragment",
        "liquidGradient": "liquidFragment",
        "starfield": "starfieldFragment",
        "nebula": "nebulaFragment",
        "rainOnGlass": "rainFragment",
        "oceanCaustics": "causticsFragment",
        "fireflies": "firefliesFragment",
        "cyberGrid": "cyberGridFragment",
        "minimalWaves": "minimalWavesFragment"
    ]

    public override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        self.animationTimeInterval = 1.0 / 60.0
        loadSharedState()
        setupMetal()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        self.animationTimeInterval = 1.0 / 60.0
        loadSharedState()
        setupMetal()
    }

    private func loadSharedState() {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
        let stateURL = base.appendingPathComponent("Hikari/shared_widget_state.json")
        guard let data = try? Data(contentsOf: stateURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        if let st = json["shaderType"] as? String, Self.fragmentMap[st] != nil { shaderType = st }
        if let p = json["primaryHex"] as? String { primary = Self.rgb(from: p, fallback: primary) }
        if let s = json["secondaryHex"] as? String { secondary = Self.rgb(from: s, fallback: secondary) }
        if let a = json["accentHex"] as? String { accent = Self.rgb(from: a, fallback: accent) }
        if let sp = json["shaderSpeed"] as? Double { speed = Float(max(0.2, min(2.5, sp))) }
    }

    private static func rgb(from hex: String, fallback: SIMD3<Float>) -> SIMD3<Float> {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        guard cleaned.count == 6, Scanner(string: cleaned).scanHexInt64(&value) else { return fallback }
        return SIMD3<Float>(
            Float((value >> 16) & 0xFF) / 255.0,
            Float((value >> 8) & 0xFF) / 255.0,
            Float(value & 0xFF) / 255.0
        )
    }

    private func setupMetal() {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let mtk = MTKView(frame: bounds, device: device)
        mtk.autoresizingMask = [.width, .height]
        mtk.colorPixelFormat = .bgra8Unorm
        mtk.preferredFramesPerSecond = 60
        mtk.delegate = self

        let fragName = Self.fragmentMap[shaderType] ?? "auroraFragment"
        if let lib = try? device.makeLibrary(source: Self.shaderSource, options: nil),
           let vf = lib.makeFunction(name: "fullscreenVertex"),
           let ff = lib.makeFunction(name: fragName) {
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = vf
            desc.fragmentFunction = ff
            desc.colorAttachments[0].pixelFormat = mtk.colorPixelFormat
            pipeline = try? device.makeRenderPipelineState(descriptor: desc)
        }
        commandQueue = device.makeCommandQueue()
        addSubview(mtk)
        mtkView = mtk
    }

    public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    public func draw(in view: MTKView) {
        let now = Date()
        elapsed += Float(min(now.timeIntervalSince(lastTick), 0.1)) * speed
        lastTick = now

        guard let pipeline,
              let queue = commandQueue,
              let rpd = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let cmd = queue.makeCommandBuffer(),
              let enc = cmd.makeRenderCommandEncoder(descriptor: rpd) else { return }
        var u = SaverUniforms(
            time: elapsed,
            audioLevel: 0.12,
            resolution: SIMD2<Float>(Float(max(1, view.drawableSize.width)), Float(max(1, view.drawableSize.height))),
            mouse: SIMD2<Float>(0.5, 0.5),
            padding: .zero,
            primary: SIMD4<Float>(primary.x, primary.y, primary.z, 1),
            secondary: SIMD4<Float>(secondary.x, secondary.y, secondary.z, 1),
            accent: SIMD4<Float>(accent.x, accent.y, accent.z, 1)
        )
        enc.setRenderPipelineState(pipeline)
        enc.setFragmentBytes(&u, length: MemoryLayout<SaverUniforms>.stride, index: 0)
        enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        enc.endEncoding()
        cmd.present(drawable)
        cmd.commit()
    }

    private static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;
    struct Uniforms { float time; float audioLevel; float2 resolution; float2 mouse; float2 padding; float4 primary; float4 secondary; float4 accent; };
    struct VertexOut { float4 position [[position]]; float2 uv; };
    vertex VertexOut fullscreenVertex(uint vid [[vertex_id]]) {
        const float2 pos[4] = { {-1, -1}, {1, -1}, {-1, 1}, {1, 1} };
        VertexOut out; out.position = float4(pos[vid], 0.0, 1.0); out.uv = pos[vid] * 0.5 + 0.5; return out;
    }
    float hash21(float2 p) { p = fract(p * float2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
    float noise(float2 p) {
        float2 i = floor(p); float2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
        return mix(mix(hash21(i), hash21(i + float2(1.0, 0.0)), f.x), mix(hash21(i + float2(0.0, 1.0)), hash21(i + float2(1.0, 1.0)), f.x), f.y);
    }
    float fbm(float2 p) { float v = 0.0; float a = 0.5; for (int i = 0; i < 5; i++) { v += a * noise(p); p *= 2.03; a *= 0.5; } return v; }
    fragment float4 auroraFragment(VertexOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
        float2 uv = in.uv; float aspect = u.resolution.x / max(1.0, u.resolution.y); float2 p = float2((uv.x - 0.5) * aspect, uv.y); float t = u.time * 0.35;
        float w1 = sin(p.x * 2.4 + t * 1.3 + fbm(p * 1.5 + t * 0.25) * 3.0) * 0.14;
        float w2 = cos(p.x * 1.9 - t * 0.9 + fbm(p * 2.1 - t * 0.3) * 2.4) * 0.18;
        float3 col = mix(u.primary.rgb * 0.65, u.primary.rgb * 1.15, uv.y);
        col += u.secondary.rgb * exp(-pow((p.y - 0.52 - w1) * 5.2, 2.0)) * 0.85;
        col += u.accent.rgb * exp(-pow((p.y - 0.44 - w2) * 4.5, 2.0)) * 0.65;
        return float4(clamp(col, 0.0, 1.0), 1.0);
    }
    fragment float4 liquidFragment(VertexOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
        float2 uv = in.uv; float t = u.time * 0.28;
        float2 q = float2(fbm(uv * 2.5 + t * 0.4), fbm(uv * 2.5 + float2(5.2, 1.3) - t * 0.35));
        float f = fbm(uv * 2.0 + 2.5 * q);
        float3 col = mix(u.primary.rgb, u.secondary.rgb, smoothstep(0.15, 0.75, f));
        return float4(clamp(mix(col, u.accent.rgb, smoothstep(0.35, 0.95, length(q))), 0.0, 1.0), 1.0);
    }
    fragment float4 starfieldFragment(VertexOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
        float2 uv = (in.uv - 0.5) * float2(u.resolution.x / max(1.0, u.resolution.y), 1.0); float3 col = u.primary.rgb; float t = u.time * 0.18;
        for (int l = 0; l < 3; l++) {
            float2 p = uv * (14.0 + float(l) * 18.0) + float2(t * (0.4 + float(l) * 0.35), t * 0.15);
            float2 id = floor(p); float2 f = fract(p) - 0.5; float rnd = hash21(id + float(l) * 31.7);
            if (rnd > 0.86) { col += mix(u.secondary.rgb, u.accent.rgb, fract(rnd * 13.7)) * smoothstep(0.12, 0.01, length(f)) * (0.65 + 0.35 * sin(u.time * 2.2 + rnd * 20.0)); }
        }
        return float4(clamp(col, 0.0, 1.0), 1.0);
    }
    fragment float4 nebulaFragment(VertexOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
        float2 uv = (in.uv - 0.5) * float2(u.resolution.x / max(1.0, u.resolution.y), 1.0); float t = u.time * 0.22;
        float n1 = fbm(uv * 2.2 + float2(t * 0.2, -t * 0.15)); float n2 = fbm(uv * 3.4 - float2(t * 0.18, t * 0.22) + n1 * 1.4);
        return float4(clamp(u.primary.rgb + u.secondary.rgb * smoothstep(0.32, 0.88, n1) * 0.8 + u.accent.rgb * smoothstep(0.45, 0.92, n2) * 0.65, 0.0, 1.0), 1.0);
    }
    fragment float4 rainFragment(VertexOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
        float2 uv = in.uv; float aspect = u.resolution.x / max(1.0, u.resolution.y); float2 p = float2(uv.x * aspect, uv.y);
        float3 col = mix(u.primary.rgb * 0.8, u.secondary.rgb * 0.5, uv.y * 0.9);
        for (int i = 0; i < 3; i++) {
            float scale = 12.0 + float(i) * 10.0; float2 gp = float2(p.x * scale, (p.y + u.time * (0.65 + float(i) * 0.35) * 0.4) * scale * 0.45);
            float2 id = floor(gp); float2 f = fract(gp) - 0.5; float rnd = hash21(id + float(i) * 19.3);
            if (rnd > 0.72) { float dx = (rnd - 0.5) * 0.5; col += u.accent.rgb * (exp(-pow((f.x - dx) * 14.0, 2.0)) * 0.25 + exp(-length(float2((f.x - dx) * 9.0, (f.y + 0.25) * 6.0))) * 0.55); }
        }
        return float4(clamp(col, 0.0, 1.0), 1.0);
    }
    fragment float4 causticsFragment(VertexOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
        float2 p = in.uv * float2(u.resolution.x / max(1.0, u.resolution.y), 1.0) * 4.0; float t = u.time * 0.4; float c = 0.0;
        for (int i = 0; i < 3; i++) { float fi = float(i + 1); float2 q = p * fi * 0.7 + float2(sin(t * 0.6 + fi), cos(t * 0.5 - fi)); c += pow(1.0 - clamp(abs(sin(q.x + sin(q.y + t * 0.7)) * cos(q.y + cos(q.x - t * 0.6))), 0.0, 1.0), 4.0) / fi; }
        return float4(clamp(mix(u.primary.rgb, u.secondary.rgb, clamp(c * 0.7, 0.0, 1.0)) + u.accent.rgb * pow(clamp(c, 0.0, 1.2), 2.2) * 0.55, 0.0, 1.0), 1.0);
    }
    fragment float4 firefliesFragment(VertexOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
        float aspect = u.resolution.x / max(1.0, u.resolution.y); float2 p = float2(in.uv.x * aspect, in.uv.y);
        float3 col = mix(u.primary.rgb, u.secondary.rgb * 0.35, in.uv.y); float t = u.time * 0.45;
        for (int i = 0; i < 24; i++) {
            float fi = float(i); float rx = hash21(float2(fi, 1.3)); float ry = hash21(float2(fi, 7.9));
            float2 pos = float2(fmod(rx * aspect + sin(t * (0.5 + rx) + fi) * 0.22, aspect), clamp(ry + cos(t * (0.4 + ry) + fi * 1.7) * 0.15, 0.05, 0.95));
            float d = length(p - pos); float pulse = 0.45 + 0.55 * sin(u.time * (1.2 + rx * 2.5) + fi * 3.1);
            col += mix(u.secondary.rgb, u.accent.rgb, 0.7) * exp(-d * d * 420.0) * pulse;
        }
        return float4(clamp(col, 0.0, 1.0), 1.0);
    }
    fragment float4 cyberGridFragment(VertexOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
        float2 uv = in.uv; float h = 0.56; float3 col = mix(u.primary.rgb, u.secondary.rgb * 0.35, smoothstep(h, 1.0, uv.y));
        if (uv.y < h) { float z = 1.0 / max(0.02, h - uv.y); float line = smoothstep(0.06, 0.01, min(abs(fract((uv.x - 0.5) * z * 1.4) - 0.5), abs(fract(z * 0.45 + u.time * 0.65) - 0.5))); col = mix(u.primary.rgb * 0.5, u.accent.rgb, line * clamp(1.0 - z * 0.03, 0.0, 1.0) * 0.85); }
        return float4(clamp(col, 0.0, 1.0), 1.0);
    }
    fragment float4 minimalWavesFragment(VertexOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
        float2 uv = in.uv; float3 col = mix(u.primary.rgb, u.secondary.rgb * 0.55, uv.y); float t = u.time * 0.4;
        for (int i = 0; i < 4; i++) { float fi = float(i); float y = 0.22 + fi * 0.17 + sin(uv.x * (3.0 + fi * 0.8) + t * (0.7 + fi * 0.2)) * (0.045 + 0.015 * fi); col = mix(col, mix(u.primary.rgb * (0.85 + fi * 0.12), u.secondary.rgb, fi * 0.22), smoothstep(y + 0.008, y - 0.008, uv.y) * 0.72) + u.accent.rgb * exp(-pow((uv.y - y) * 90.0, 2.0)) * 0.45; }
        return float4(clamp(col, 0.0, 1.0), 1.0);
    }
    """
}
