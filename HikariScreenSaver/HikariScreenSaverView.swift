import AppKit
import Metal
import MetalKit
import ScreenSaver

/// Companion macOS Screen Saver rendering Hikari's procedural aurora shader via Metal.
@objc(HikariScreenSaverView)
public final class HikariScreenSaverView: ScreenSaverView, MTKViewDelegate {
    private var mtkView: MTKView?
    private var commandQueue: MTLCommandQueue?
    private var pipeline: MTLRenderPipelineState?
    private var elapsed: Float = 0
    private var lastTick = Date()

    public override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        self.animationTimeInterval = 1.0 / 60.0
        setupMetal()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        self.animationTimeInterval = 1.0 / 60.0
        setupMetal()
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
        struct VOut { float4 pos [[position]]; float2 uv; };
        vertex VOut vtx(uint id [[vertex_id]]) {
            const float2 p[4] = { {-1,-1},{1,-1},{-1,1},{1,1} };
            VOut o; o.pos = float4(p[id], 0, 1); o.uv = p[id]*0.5+0.5; return o;
        }
        float h21(float2 p){ p=fract(p*float2(123.34,456.21)); p+=dot(p,p+45.32); return fract(p.x*p.y); }
        float ns(float2 p){ float2 i=floor(p), f=fract(p); f=f*f*(3.0-2.0*f);
            return mix(mix(h21(i),h21(i+float2(1,0)),f.x), mix(h21(i+float2(0,1)),h21(i+float2(1,1)),f.x), f.y); }
        fragment float4 frg(VOut in [[stage_in]], constant float &t [[buffer(0)]]) {
            float2 uv = in.uv;
            float w1 = sin(uv.x*3.2 + t*0.45 + ns(uv*2.0+t*0.1)*2.4)*0.15;
            float w2 = cos(uv.x*2.4 - t*0.35 + ns(uv*2.5-t*0.12)*2.0)*0.18;
            float r1 = exp(-pow((uv.y - 0.54 - w1)*5.0, 2.0));
            float r2 = exp(-pow((uv.y - 0.44 - w2)*4.2, 2.0));
            float3 col = mix(float3(0.03,0.05,0.14), float3(0.05,0.09,0.22), uv.y);
            col += float3(0.18,0.91,0.52)*r1*0.8 + float3(0.36,0.75,0.85)*r2*0.65;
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
        elapsed += Float(min(now.timeIntervalSince(lastTick), 0.1))
        lastTick = now

        guard let pipeline,
              let queue = commandQueue,
              let rpd = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let cmd = queue.makeCommandBuffer(),
              let enc = cmd.makeRenderCommandEncoder(descriptor: rpd) else { return }
        var t = elapsed
        enc.setRenderPipelineState(pipeline)
        enc.setFragmentBytes(&t, length: MemoryLayout<Float>.size, index: 0)
        enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        enc.endEncoding()
        cmd.present(drawable)
        cmd.commit()
    }
}
