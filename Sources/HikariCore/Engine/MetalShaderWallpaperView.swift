import AppKit
import Metal
import MetalKit
import simd

struct ShaderUniforms {
    var time: Float
    var audioLevel: Float
    var resolution: SIMD2<Float>
    var mouse: SIMD2<Float>
    var padding: SIMD2<Float>
    var primary: SIMD4<Float>
    var secondary: SIMD4<Float>
    var accent: SIMD4<Float>
}

/// Procedural hardware-accelerated Metal shader live wallpaper view (9 shaders, 60/120fps, cursor-reactive).
@MainActor
final class MetalShaderWallpaperView: NSView, MTKViewDelegate {
    private var mtkView: MTKView?
    private var commandQueue: MTLCommandQueue?
    private var pipelines: [ShaderPresetType: MTLRenderPipelineState] = [:]
    private var currentConfig: ShaderWallpaperConfig
    private var elapsedTime: Double = 0
    private var lastFrameDate: Date = Date()
    private var isPausedState: Bool = false
    private var audioEnergy: Float = 0.0
    private var mouseNormalized = SIMD2<Float>(0.5, 0.5)

    init(frame frameRect: NSRect, config: ShaderWallpaperConfig) {
        self.currentConfig = config
        super.init(frame: frameRect)
        wantsLayer = true
        setupMetal()
    }

    required init?(coder: NSCoder) {
        self.currentConfig = ShaderWallpaperConfig()
        super.init(coder: coder)
        wantsLayer = true
        setupMetal()
    }

    private var customPipeline: MTLRenderPipelineState?
    private var lastCustomSource: String?

    func updateConfig(_ config: ShaderWallpaperConfig) {
        self.currentConfig = config
        if config.customMetalSource != lastCustomSource {
            lastCustomSource = config.customMetalSource
            customPipeline = nil
            if let src = config.customMetalSource,
               !src.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               let device = mtkView?.device,
               let lib = try? device.makeLibrary(source: src, options: nil),
               let vf = lib.makeFunction(name: "fullscreenVertex"),
               let ff = lib.makeFunction(name: "customFragment") {
                let desc = MTLRenderPipelineDescriptor()
                desc.vertexFunction = vf
                desc.fragmentFunction = ff
                desc.colorAttachments[0].pixelFormat = mtkView?.colorPixelFormat ?? .bgra8Unorm
                customPipeline = try? device.makeRenderPipelineState(descriptor: desc)
            }
        }
        if isPausedState {
            mtkView?.setNeedsDisplay(mtkView?.bounds ?? .zero)
        }
    }

    func setPaused(_ paused: Bool) {
        guard isPausedState != paused else { return }
        isPausedState = paused
        mtkView?.isPaused = paused
        mtkView?.enableSetNeedsDisplay = paused
        lastFrameDate = Date()
    }

    func setPreferredFPS(_ fps: Int) {
        let clamped = max(15, min(120, fps))
        if mtkView?.preferredFramesPerSecond != clamped {
            mtkView?.preferredFramesPerSecond = clamped
        }
    }

    nonisolated static func validateCustomMetalSource(_ source: String) -> String? {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Empty shader source" }
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        do {
            let lib = try device.makeLibrary(source: trimmed, options: nil)
            if lib.makeFunction(name: "fullscreenVertex") == nil {
                return "Missing vertex function: fullscreenVertex"
            }
            if lib.makeFunction(name: "customFragment") == nil {
                return "Missing fragment function: customFragment"
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    func setAudioEnergy(_ energy: Float) {
        audioEnergy = min(max(energy, 0), 1)
    }

    func setMouseNormalized(_ point: CGPoint) {
        mouseNormalized = SIMD2<Float>(
            Float(min(max((point.x + 1.0) * 0.5, 0), 1)),
            Float(min(max((point.y + 1.0) * 0.5, 0), 1))
        )
    }

    override func layout() {
        super.layout()
        mtkView?.frame = bounds
    }

    private func setupMetal() {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let mtk = MTKView(frame: bounds, device: device)
        mtk.autoresizingMask = [.width, .height]
        mtk.colorPixelFormat = .bgra8Unorm
        mtk.framebufferOnly = false
        mtk.preferredFramesPerSecond = 60
        mtk.clearColor = MTLClearColor(red: 0.03, green: 0.04, blue: 0.08, alpha: 1.0)
        mtk.delegate = self

        self.commandQueue = device.makeCommandQueue()
        compilePipelines(device: device, pixelFormat: mtk.colorPixelFormat)
        addSubview(mtk)
        self.mtkView = mtk
    }

    nonisolated private static let shaderMappings: [ShaderPresetType: String] = [
        .aurora: "auroraFragment",
        .liquidGradient: "liquidFragment",
        .starfield: "starfieldFragment",
        .nebula: "nebulaFragment",
        .rainOnGlass: "rainFragment",
        .oceanCaustics: "causticsFragment",
        .fireflies: "firefliesFragment",
        .cyberGrid: "cyberGridFragment",
        .minimalWaves: "minimalWavesFragment"
    ]

    private func compilePipelines(device: MTLDevice, pixelFormat: MTLPixelFormat) {
        guard let library = try? device.makeLibrary(source: Self.shaderSource, options: nil),
              let vertexFunc = library.makeFunction(name: "fullscreenVertex") else {
            return
        }

        for (preset, fragName) in Self.shaderMappings {
            guard let fragFunc = library.makeFunction(name: fragName) else { continue }
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = vertexFunc
            desc.fragmentFunction = fragFunc
            desc.colorAttachments[0].pixelFormat = pixelFormat
            if let state = try? device.makeRenderPipelineState(descriptor: desc) {
                pipelines[preset] = state
            }
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let now = Date()
        if !isPausedState {
            let dt = min(now.timeIntervalSince(lastFrameDate), 0.1)
            elapsedTime += dt * max(0.1, currentConfig.speed)
        }
        lastFrameDate = now

        guard let pipeline = customPipeline ?? pipelines[currentConfig.shaderType] ?? pipelines[.aurora],
              let queue = commandQueue,
              let rpd = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let buffer = queue.makeCommandBuffer(),
              let encoder = buffer.makeRenderCommandEncoder(descriptor: rpd) else {
            return
        }

        let p = NSColor.fromHex(currentConfig.primaryHex, default: .black).simdRGB
        let s = NSColor.fromHex(currentConfig.secondaryHex, default: .cyan).simdRGB
        let a = NSColor.fromHex(currentConfig.accentHex, default: .magenta).simdRGB
        var uniforms = ShaderUniforms(
            time: Float(elapsedTime),
            audioLevel: audioEnergy,
            resolution: SIMD2<Float>(Float(max(1, view.drawableSize.width)), Float(max(1, view.drawableSize.height))),
            mouse: mouseNormalized,
            padding: .zero,
            primary: SIMD4<Float>(p.x, p.y, p.z, 1),
            secondary: SIMD4<Float>(s.x, s.y, s.z, 1),
            accent: SIMD4<Float>(a.x, a.y, a.z, 1)
        )

        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<ShaderUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }

    /// Renders a genuine offscreen Metal shader snapshot (falls back to NSGradient if Metal is unavailable).
    nonisolated static func renderPreviewImage(config: ShaderWallpaperConfig, size: CGSize, time: Float = 4.2) -> NSImage {
        let width = max(64, Int(size.width))
        let height = max(64, Int(size.height))

        if let device = MTLCreateSystemDefaultDevice(),
           let queue = device.makeCommandQueue(),
           let library = try? device.makeLibrary(source: Self.shaderSource, options: nil),
           let vFunc = library.makeFunction(name: "fullscreenVertex"),
           let fragName = Self.shaderMappings[config.shaderType],
           let fFunc = library.makeFunction(name: fragName) {

            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = vFunc
            desc.fragmentFunction = fFunc
            desc.colorAttachments[0].pixelFormat = .bgra8Unorm

            let texDesc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm,
                width: width,
                height: height,
                mipmapped: false
            )
            texDesc.usage = [.renderTarget, .shaderRead]

            if let pipeline = try? device.makeRenderPipelineState(descriptor: desc),
               let texture = device.makeTexture(descriptor: texDesc),
               let buffer = queue.makeCommandBuffer() {
                let rpd = MTLRenderPassDescriptor()
                rpd.colorAttachments[0].texture = texture
                rpd.colorAttachments[0].loadAction = .clear
                rpd.colorAttachments[0].storeAction = .store
                rpd.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)

                if let encoder = buffer.makeRenderCommandEncoder(descriptor: rpd) {
                    let p = NSColor.fromHex(config.primaryHex, default: .black).simdRGB
                    let s = NSColor.fromHex(config.secondaryHex, default: .cyan).simdRGB
                    let a = NSColor.fromHex(config.accentHex, default: .magenta).simdRGB
                    var uniforms = ShaderUniforms(
                        time: time,
                        audioLevel: 0.15,
                        resolution: SIMD2<Float>(Float(width), Float(height)),
                        mouse: SIMD2<Float>(0.5, 0.5),
                        padding: .zero,
                        primary: SIMD4<Float>(p.x, p.y, p.z, 1),
                        secondary: SIMD4<Float>(s.x, s.y, s.z, 1),
                        accent: SIMD4<Float>(a.x, a.y, a.z, 1)
                    )
                    encoder.setRenderPipelineState(pipeline)
                    encoder.setFragmentBytes(&uniforms, length: MemoryLayout<ShaderUniforms>.stride, index: 0)
                    encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
                    encoder.endEncoding()
                }
                buffer.commit()
                buffer.waitUntilCompleted()

                let bytesPerRow = width * 4
                var raw = [UInt8](repeating: 0, count: bytesPerRow * height)
                texture.getBytes(&raw, bytesPerRow: bytesPerRow, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
                if let provider = CGDataProvider(data: Data(raw) as CFData),
                   let cg = CGImage(
                       width: width,
                       height: height,
                       bitsPerComponent: 8,
                       bitsPerPixel: 32,
                       bytesPerRow: bytesPerRow,
                       space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: provider,
                       decode: nil,
                       shouldInterpolate: true,
                       intent: .defaultIntent
                   ) {
                    return NSImage(cgImage: cg, size: size)
                }
            }
        }

        // Fallback gradient
        let image = NSImage(size: size)
        image.lockFocus()
        let p = NSColor.fromHex(config.primaryHex, default: .black)
        let s = NSColor.fromHex(config.secondaryHex, default: .cyan)
        let a = NSColor.fromHex(config.accentHex, default: .magenta)
        let gradient = NSGradient(colors: [p, s, a, p]) ?? NSGradient(starting: p, ending: s)!
        gradient.draw(in: NSRect(origin: .zero, size: size), angle: 45)
        image.unlockFocus()
        return image
    }

    nonisolated static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct Uniforms {
        float time;
        float audioLevel;
        float2 resolution;
        float2 mouse;
        float2 padding;
        float4 primary;
        float4 secondary;
        float4 accent;
    };

    struct VertexOut {
        float4 position [[position]];
        float2 uv;
    };

    vertex VertexOut fullscreenVertex(uint vid [[vertex_id]]) {
        const float2 pos[4] = { {-1, -1}, {1, -1}, {-1, 1}, {1, 1} };
        VertexOut out;
        out.position = float4(pos[vid], 0.0, 1.0);
        out.uv = pos[vid] * 0.5 + 0.5;
        return out;
    }

    float hash21(float2 p) {
        p = fract(p * float2(123.34, 456.21));
        p += dot(p, p + 45.32);
        return fract(p.x * p.y);
    }

    float noise(float2 p) {
        float2 i = floor(p);
        float2 f = fract(p);
        f = f * f * (3.0 - 2.0 * f);
        float a = hash21(i);
        float b = hash21(i + float2(1.0, 0.0));
        float c = hash21(i + float2(0.0, 1.0));
        float d = hash21(i + float2(1.0, 1.0));
        return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
    }

    float fbm(float2 p) {
        float v = 0.0;
        float a = 0.5;
        for (int i = 0; i < 5; i++) {
            v += a * noise(p);
            p *= 2.03;
            a *= 0.5;
        }
        return v;
    }

    fragment float4 auroraFragment(VertexOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
        float2 uv = in.uv;
        float aspect = u.resolution.x / max(1.0, u.resolution.y);
        float2 p = float2((uv.x - 0.5) * aspect, uv.y);
        float2 m = (u.mouse - 0.5) * 0.12;
        p += m;
        float t = u.time * 0.35;
        float wave1 = sin(p.x * 2.4 + t * 1.3 + fbm(p * 1.5 + t * 0.25) * 3.0) * 0.14;
        float wave2 = cos(p.x * 1.9 - t * 0.9 + fbm(p * 2.1 - t * 0.3) * 2.4) * 0.18;
        float ribbon1 = exp(-pow((p.y - 0.52 - wave1) * 5.2, 2.0));
        float ribbon2 = exp(-pow((p.y - 0.44 - wave2) * 4.5, 2.0));
        float glow = 1.0 + u.audioLevel * 0.45;
        float3 col = mix(u.primary.rgb * 0.65, u.primary.rgb * 1.15, uv.y);
        col += u.secondary.rgb * ribbon1 * 0.85 * glow;
        col += u.accent.rgb * ribbon2 * 0.65 * glow;
        float stars = smoothstep(0.996, 1.0, hash21(floor(in.uv * u.resolution * 0.45))) * smoothstep(0.25, 0.9, uv.y);
        col += float3(stars * 0.7);
        return float4(clamp(col, 0.0, 1.0), 1.0);
    }

    fragment float4 liquidFragment(VertexOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
        float2 uv = in.uv + (u.mouse - 0.5) * 0.08;
        float t = u.time * 0.28;
        float2 q = float2(fbm(uv * 2.5 + t * 0.4), fbm(uv * 2.5 + float2(5.2, 1.3) - t * 0.35));
        float2 r = float2(fbm(uv * 2.5 + 3.0 * q + float2(1.7, 9.2) + 0.15 * t),
                          fbm(uv * 2.5 + 3.0 * q + float2(8.3, 2.8) + 0.12 * t));
        float f = fbm(uv * 2.0 + r * 2.2);
        float3 col = mix(u.primary.rgb, u.secondary.rgb, smoothstep(0.15, 0.75, f));
        col = mix(col, u.accent.rgb, smoothstep(0.35, 0.95, length(q)));
        col *= (0.9 + 0.25 * u.audioLevel);
        return float4(clamp(col, 0.0, 1.0), 1.0);
    }

    fragment float4 starfieldFragment(VertexOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
        float2 uv = (in.uv - 0.5) * float2(u.resolution.x / max(1.0, u.resolution.y), 1.0);
        float2 m = (u.mouse - 0.5) * 0.15;
        float3 col = u.primary.rgb * (1.0 - length(uv) * 0.35);
        float t = u.time * 0.18;
        for (int layer = 0; layer < 3; layer++) {
            float scale = 14.0 + float(layer) * 18.0;
            float2 p = uv * scale + m * float(layer + 1) + float2(t * (0.4 + float(layer) * 0.35), t * 0.15);
            float2 id = floor(p);
            float2 f = fract(p) - 0.5;
            float rnd = hash21(id + float(layer) * 31.7);
            if (rnd > 0.86) {
                float2 offset = (float2(hash21(id + 3.1), hash21(id + 7.4)) - 0.5) * 0.6;
                float d = length(f - offset);
                float twinkle = 0.65 + 0.35 * sin(u.time * (1.8 + rnd * 3.0) + rnd * 20.0);
                float star = smoothstep(0.12, 0.01, d) * twinkle;
                float3 scol = mix(u.secondary.rgb, u.accent.rgb, fract(rnd * 13.7));
                col += scol * star * (0.75 + u.audioLevel * 0.35);
            }
        }
        return float4(clamp(col, 0.0, 1.0), 1.0);
    }

    fragment float4 nebulaFragment(VertexOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
        float2 uv = (in.uv - 0.5) * float2(u.resolution.x / max(1.0, u.resolution.y), 1.0) + (u.mouse - 0.5) * 0.1;
        float t = u.time * 0.22;
        float n1 = fbm(uv * 2.2 + float2(t * 0.2, -t * 0.15));
        float n2 = fbm(uv * 3.4 - float2(t * 0.18, t * 0.22) + n1 * 1.4);
        float radial = exp(-length(uv) * 1.35);
        float3 col = u.primary.rgb;
        col += u.secondary.rgb * smoothstep(0.32, 0.88, n1) * (0.55 + radial * 0.45);
        col += u.accent.rgb * smoothstep(0.45, 0.92, n2) * (0.65 + u.audioLevel * 0.35);
        float stars = smoothstep(0.9965, 1.0, hash21(floor(in.uv * u.resolution * 0.5)));
        col += float3(stars * 0.85);
        return float4(clamp(col, 0.0, 1.0), 1.0);
    }

    fragment float4 rainFragment(VertexOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
        float2 uv = in.uv;
        float aspect = u.resolution.x / max(1.0, u.resolution.y);
        float2 p = float2(uv.x * aspect, uv.y);
        float3 col = mix(u.primary.rgb * 0.8, u.secondary.rgb * 0.5, uv.y * 0.9);
        float glow = exp(-length(p - float2(aspect * u.mouse.x, u.mouse.y)) * 2.0) * 0.25;
        col += u.accent.rgb * glow;

        for (int i = 0; i < 3; i++) {
            float scale = 12.0 + float(i) * 10.0;
            float speed = 0.65 + float(i) * 0.35;
            float2 gp = float2(p.x * scale, (p.y + u.time * speed * 0.4) * scale * 0.45);
            float2 id = floor(gp);
            float2 f = fract(gp) - 0.5;
            float rnd = hash21(id + float(i) * 19.3);
            if (rnd > 0.72) {
                float dropX = (rnd - 0.5) * 0.5;
                float trail = exp(-pow((f.x - dropX) * 14.0, 2.0)) * smoothstep(-0.5, 0.45, f.y) * smoothstep(0.5, 0.1, f.y);
                float head = exp(-length(float2((f.x - dropX) * 9.0, (f.y + 0.25) * 6.0)));
                col += u.accent.rgb * (trail * 0.25 + head * 0.55) * (0.7 + 0.3 * u.audioLevel);
            }
        }
        return float4(clamp(col, 0.0, 1.0), 1.0);
    }

    fragment float4 causticsFragment(VertexOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
        float2 uv = in.uv * float2(u.resolution.x / max(1.0, u.resolution.y), 1.0);
        float2 p = uv * 4.0 + (u.mouse - 0.5) * 0.6;
        float t = u.time * 0.4;
        float c = 0.0;
        for (int i = 0; i < 3; i++) {
            float fi = float(i + 1);
            float2 q = p * fi * 0.7 + float2(sin(t * 0.6 + fi), cos(t * 0.5 - fi));
            float w = abs(sin(q.x + sin(q.y + t * 0.7)) * cos(q.y + cos(q.x - t * 0.6)));
            c += pow(1.0 - clamp(w, 0.0, 1.0), 4.0) / fi;
        }
        float3 col = mix(u.primary.rgb, u.secondary.rgb, clamp(c * 0.7, 0.0, 1.0));
        col += u.accent.rgb * pow(clamp(c, 0.0, 1.2), 2.2) * (0.55 + u.audioLevel * 0.35);
        return float4(clamp(col, 0.0, 1.0), 1.0);
    }

    fragment float4 firefliesFragment(VertexOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
        float2 uv = in.uv;
        float aspect = u.resolution.x / max(1.0, u.resolution.y);
        float2 p = float2(uv.x * aspect, uv.y);
        float3 col = mix(u.primary.rgb, u.secondary.rgb * 0.35, smoothstep(0.0, 1.0, uv.y));
        float t = u.time * 0.45;
        for (int i = 0; i < 28; i++) {
            float fi = float(i);
            float rx = hash21(float2(fi, 1.3));
            float ry = hash21(float2(fi, 7.9));
            float2 pos = float2(
                fmod(rx * aspect + sin(t * (0.5 + rx) + fi) * 0.22 + (u.mouse.x - 0.5) * 0.1, aspect),
                clamp(ry + cos(t * (0.4 + ry) + fi * 1.7) * 0.15 + (u.mouse.y - 0.5) * 0.1, 0.05, 0.95)
            );
            float d = length(p - pos);
            float pulse = 0.45 + 0.55 * sin(u.time * (1.2 + rx * 2.5) + fi * 3.1);
            float halo = exp(-d * d * 420.0) * pulse;
            float core = exp(-d * d * 3200.0) * pulse;
            col += mix(u.secondary.rgb, u.accent.rgb, 0.7) * halo * (0.75 + u.audioLevel * 0.4) + float3(core * 0.9);
        }
        return float4(clamp(col, 0.0, 1.0), 1.0);
    }

    fragment float4 cyberGridFragment(VertexOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
        float2 uv = in.uv;
        float horizon = 0.56 + (u.mouse.y - 0.5) * 0.06;
        float3 col = mix(u.primary.rgb, u.secondary.rgb * 0.35, smoothstep(horizon, 1.0, uv.y));

        // Retro synth sun
        float2 sunPos = float2(0.5 + (u.mouse.x - 0.5) * 0.08, horizon + 0.14);
        float sd = length((uv - sunPos) * float2(u.resolution.x / max(1.0, u.resolution.y), 1.0));
        if (sd < 0.18 && uv.y > horizon) {
            float stripes = smoothstep(0.15, 0.3, fract(uv.y * 28.0));
            col = mix(u.secondary.rgb, u.accent.rgb, (uv.y - horizon) * 3.0) * (0.6 + 0.4 * stripes);
        }

        // Perspective grid below horizon
        if (uv.y < horizon) {
            float z = 1.0 / max(0.02, (horizon - uv.y));
            float x = (uv.x - 0.5) * z * 1.4;
            float gx = abs(fract(x) - 0.5);
            float gz = abs(fract(z * 0.45 + u.time * 0.65) - 0.5);
            float line = smoothstep(0.06, 0.01, min(gx, gz));
            float fade = clamp(1.0 - z * 0.03, 0.0, 1.0);
            col = mix(u.primary.rgb * 0.5, u.accent.rgb * (1.0 + u.audioLevel * 0.4), line * fade * 0.85);
            col += u.secondary.rgb * exp(-abs(uv.y - horizon) * 18.0) * 0.65;
        }
        return float4(clamp(col, 0.0, 1.0), 1.0);
    }

    fragment float4 minimalWavesFragment(VertexOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
        float2 uv = in.uv;
        float3 col = mix(u.primary.rgb, u.secondary.rgb * 0.55, uv.y);
        float t = u.time * 0.4;
        for (int i = 0; i < 4; i++) {
            float fi = float(i);
            float base = 0.22 + fi * 0.17;
            float amp = 0.045 + 0.015 * fi + u.audioLevel * 0.02;
            float y = base + sin(uv.x * (3.0 + fi * 0.8) + t * (0.7 + fi * 0.2) + (u.mouse.x - 0.5) * 1.5) * amp;
            float mask = smoothstep(y + 0.008, y - 0.008, uv.y);
            float crest = exp(-pow((uv.y - y) * 90.0, 2.0));
            float3 layerCol = mix(u.primary.rgb * (0.85 + fi * 0.12), u.secondary.rgb, fi * 0.22);
            col = mix(col, layerCol, mask * 0.72);
            col += u.accent.rgb * crest * 0.45;
        }
        return float4(clamp(col, 0.0, 1.0), 1.0);
    }
    """
}
