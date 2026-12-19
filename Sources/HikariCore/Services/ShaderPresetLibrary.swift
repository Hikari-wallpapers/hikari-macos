import Foundation

/// Curated aesthetic preset applied to Metal shader wallpapers.
struct ShaderMoodPreset: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let speed: Double
    let primaryHex: String
    let secondaryHex: String
    let accentHex: String

    func applying(to config: ShaderWallpaperConfig) -> ShaderWallpaperConfig {
        var copy = config
        copy.speed = speed
        copy.primaryHex = primaryHex
        copy.secondaryHex = secondaryHex
        copy.accentHex = accentHex
        return copy
    }
}

/// Static validation result for user-authored Metal fragment shaders.
struct ShaderSourceValidationResult: Equatable, Sendable {
    let isValid: Bool
    let errors: [String]
    let warnings: [String]
}

/// Library of curated shader mood presets and lightweight static source validator.
enum ShaderPresetLibrary {
    static let allMoods: [ShaderMoodPreset] = [
        ShaderMoodPreset(
            id: "calm_night",
            name: "Calm Night",
            speed: 0.45,
            primaryHex: "#070B18",
            secondaryHex: "#1E3A5F",
            accentHex: "#64B5F6"
        ),
        ShaderMoodPreset(
            id: "neon_pulse",
            name: "Neon Pulse",
            speed: 1.35,
            primaryHex: "#0D0221",
            secondaryHex: "#FF2E97",
            accentHex: "#00F5D4"
        ),
        ShaderMoodPreset(
            id: "minimal_ambient",
            name: "Minimal Ambient",
            speed: 0.35,
            primaryHex: "#141824",
            secondaryHex: "#3C486B",
            accentHex: "#F0F0F0"
        ),
        ShaderMoodPreset(
            id: "golden_hour",
            name: "Golden Hour",
            speed: 0.65,
            primaryHex: "#1F1228",
            secondaryHex: "#F26419",
            accentHex: "#F6AE2D"
        ),
        ShaderMoodPreset(
            id: "arctic_mint",
            name: "Arctic Mint",
            speed: 0.75,
            primaryHex: "#071A1E",
            secondaryHex: "#14B8A6",
            accentHex: "#99F6E4"
        )
    ]

    static func validateMetalSource(_ source: String) -> ShaderSourceValidationResult {
        var errors: [String] = []
        var warnings: [String] = []

        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return ShaderSourceValidationResult(
                isValid: false,
                errors: ["Shader source is empty."],
                warnings: []
            )
        }

        if !trimmed.contains("fragment ") {
            errors.append("Missing `fragment` entry point.")
        }

        var depth = 0
        for ch in trimmed {
            if ch == "{" { depth += 1 }
            if ch == "}" {
                depth -= 1
                if depth < 0 {
                    errors.append("Unbalanced closing brace `}`.")
                    break
                }
            }
        }
        if depth > 0 {
            errors.append("Unbalanced opening brace `{` (missing \(depth) closing brace(s)).")
        }

        if trimmed.contains("while(") || trimmed.contains("while (") {
            warnings.append("Contains a `while` loop; prefer bounded `for` loops for GPU safety.")
        }
        if trimmed.contains("discard_fragment()") {
            warnings.append("Uses `discard_fragment()`, which can reduce performance on Apple Silicon.")
        }

        return ShaderSourceValidationResult(
            isValid: errors.isEmpty,
            errors: errors,
            warnings: warnings
        )
    }
}
