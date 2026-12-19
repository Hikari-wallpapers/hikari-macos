import AppKit
import Metal
import MetalKit
import ScreenSaver
import simd

private struct SaverUniforms {
    var time: Float
    var primary: SIMD4<Float>
    var secondary: SIMD4<Float>
    var accent: SIMD4<Float>
}

/// Companion macOS Screen Saver that syncs its palette & speed with Hikari's active wallpaper state
/// from ~/Library/Application Support/Hikari/shared_widget_state.json (falling back to Aurora).
@objc(HikariScreenSaverView)
public final class HikariScreenSaverView: ScreenSaverView, MTKViewDelegate {
    private var mtkView: MTKView?
    private var commandQueue: MTLCommandQueue?
    private var pipeline: MTLRenderPipelineState?
    private var elapsed: Float = 0
    private var speed: Float = 1.0
    private var primary = SIMD3<Float>(0.04, 0.07, 0.17)
    private var secondary = SIMD3<Float>(0.19, 0.91, 0.51)
    private var accent = SIMD3<Float>(0.36, 0.75, 0.75)
    private var lastTick = Date()

    public override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        self.animationTimeInterval = 1.0 / 60.0
        loadSharedPalette()
        setupMetal()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        self.animationTimeInterval = 1.0 / 60.0
        loadSharedPalette()
        setupMetal()
    }

    private func loadSharedPalette() {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
        let stateURL = base.appendingPathComponent("Hikari/shared_widget_state.json")
        guard let data = try? Data(contentsOf: stateURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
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

        let src = """
        #include <metal_stdlib>
        using namespace metal;
        struct Uniforms { float time; float4 primary; float4 secondary; float4 accent; };
        struct VOut { float4 pos [[position]]; float2 uv; };
        vertex VOut vtx(uint id [[vertex_id]]) {
            const float2 p[4] = { {-1,-1},{1,-1},{-1,1},{1,1} };
            VOut o; o.pos = float4(p[id], 0, 1); o.uv = p[id]*0.5+0.5; return o;
        }
        float h21(float2 p){ p=fract(p*float2(123.34,456.21)); p+=dot(p,p+45.32); return fract(p.x*p.y); }
        float ns(float2 p){ float2 i=floor(p), f=fract(p); f=f*f*(3.0-2.0*f);
            return mix(mix(h21(i),h21(i+float2(1,0)),f.x), mix(h21(i+float2(0,1)),h21(i+float2(1,1)),f.x), f.y); }
        fragment float4 frg(VOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
            float2 uv = in.uv;
            float t = u.time;
            float w1 = sin(uv.x*3.2 + t*0.45 + ns(uv*2.0+t*0.1)*2.4)*0.15;
            float w2 = cos(uv.x*2.4 - t*0.35 + ns(uv*2.5-t*0.12)*2.0)*0.18;
            float r1 = exp(-pow((uv.y - 0.54 - w1)*5.0, 2.0));
            float r2 = exp(-pow((uv.y - 0.44 - w2)*4.2, 2.0));
            float3 col = mix(u.primary.rgb*0.7, u.primary.rgb*1.2, uv.y);
            col += u.secondary.rgb*r1*0.85 + u.accent.rgb*r2*0.65;
            float stars = smoothstep(0.996, 1.0, h21(floor(uv*1000.0))) * smoothstep(0.3, 0.9, uv.y);
            col += float3(stars * 0.7);
            return float4(clamp(col,0.0,1.0), 1.0);
        }
        """

        if let lib = try? device.makeLibrary(source: src, options: nil),
           let vf = lib.makeFunction(name: "vtx"),
           let ff = lib.makeFunction(name: "frg") {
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
}
