import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct CustomShaderEditorSheet: View {
    @ObservedObject var manager: WallpaperManager
    @Environment(\.dismiss) private var dismiss

    @State private var name: String = "My Metal Shader"
    @State private var source: String = CustomShaderEditorSheet.starterTemplate
    @State private var primaryColor: Color = Color.fromHex("#0B132B")
    @State private var secondaryColor: Color = Color.fromHex("#31E981")
    @State private var accentColor: Color = Color.fromHex("#7C9CFF")
    @State private var speed: Double = 1.0
    @State private var compileError: String? = nil

    static let starterTemplate = """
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

    fragment float4 customFragment(VertexOut in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
        float2 uv = in.uv;
        float wave = 0.5 + 0.5 * sin(uv.x * 6.0 + u.time * 0.8 + sin(uv.y * 4.0 - u.time * 0.5));
        float glow = exp(-length(uv - u.mouse) * 3.0);
        float3 col = mix(u.primary.rgb, u.secondary.rgb, wave);
        col += u.accent.rgb * glow * 0.5;
        return float4(clamp(col, 0.0, 1.0), 1.0);
    }
    """

    private var previewConfig: ShaderWallpaperConfig {
        ShaderWallpaperConfig(
            shaderType: .aurora,
            speed: speed,
            primaryHex: NSColor(primaryColor).hexString,
            secondaryHex: NSColor(secondaryColor).hexString,
            accentHex: NSColor(accentColor).hexString,
            customMetalSource: compileError == nil ? source : nil
        )
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t("Редактор .metal шейдера", "Custom .metal Shader Editor"))
                        .font(.headline)
                    Text(L10n.t("Импортируйте файл .metal или напишите customFragment с живым превью", "Import a .metal file or write customFragment with live preview"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(L10n.t("Импорт .metal…", "Import .metal…")) {
                    importMetalFile()
                }
                .controlSize(.small)
                Button(L10n.t("Закрыть", "Close")) { dismiss() }
            }

            LiveShaderMiniPreview(config: previewConfig)
                .frame(height: 150)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.white.opacity(0.18), lineWidth: 1))

            HStack(spacing: 12) {
                TextField(L10n.t("Название", "Name"), text: $name)
                    .textFieldStyle(.roundedBorder)
                ColorPicker("", selection: $primaryColor).labelsHidden()
                ColorPicker("", selection: $secondaryColor).labelsHidden()
                ColorPicker("", selection: $accentColor).labelsHidden()
                Slider(value: $speed, in: 0.2...2.5, step: 0.05).frame(width: 90)
                Text(String(format: "%.1f×", speed)).font(.caption).monospacedDigit()
            }

            TextEditor(text: $source)
                .font(.system(.caption, design: .monospaced))
                .frame(height: 210)
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.25), lineWidth: 1))
                .onChange(of: source) { _, newValue in
                    compileError = MetalShaderWallpaperView.validateCustomMetalSource(newValue)
                }

            if let compileError {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    Text(compileError)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.red)
                        .lineLimit(3)
                    Spacer()
                }
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    Text(L10n.t("Шейдер скомпилирован успешно", "Shader compiled successfully"))
                        .font(.caption)
                        .foregroundStyle(.green)
                    Spacer()
                }
            }

            HStack {
                Button(L10n.t("Экспорт в MP4…", "Export MP4…")) {
                    manager.exportShaderAsVideo(name: name, config: previewConfig)
                }
                .controlSize(.small)
                .disabled(compileError != nil)
                Spacer()
                Button(L10n.t("Отмена", "Cancel")) { dismiss() }
                Button(L10n.t("Сохранить в галерею", "Save to Gallery")) {
                    manager.addCustomMetalShader(name: name, config: previewConfig)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(compileError != nil)
            }
        }
        .padding(18)
        .frame(width: 620)
        .onAppear {
            compileError = MetalShaderWallpaperView.validateCustomMetalSource(source)
        }
    }

    private func importMetalFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "metal") ?? .plainText, .plainText]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url,
           let text = try? String(contentsOf: url, encoding: .utf8) {
            source = text
            name = url.deletingPathExtension().lastPathComponent
        }
    }
}
