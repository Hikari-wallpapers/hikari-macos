import AppKit
import SwiftUI

extension NSColor {
    static func fromHex(_ hex: String, default fallback: NSColor = .white) -> NSColor {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        guard Scanner(string: cleaned).scanHexInt64(&int) else { return fallback }
        let r, g, b, a: CGFloat
        switch cleaned.count {
        case 6:
            r = CGFloat((int >> 16) & 0xFF) / 255.0
            g = CGFloat((int >> 8) & 0xFF) / 255.0
            b = CGFloat(int & 0xFF) / 255.0
            a = 1.0
        case 8:
            r = CGFloat((int >> 24) & 0xFF) / 255.0
            g = CGFloat((int >> 16) & 0xFF) / 255.0
            b = CGFloat((int >> 8) & 0xFF) / 255.0
            a = CGFloat(int & 0xFF) / 255.0
        default:
            return fallback
        }
        return NSColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    var hexString: String {
        guard let srgb = usingColorSpace(.sRGB) else { return "#FFFFFF" }
        let r = Int((srgb.redComponent * 255.0).rounded())
        let g = Int((srgb.greenComponent * 255.0).rounded())
        let b = Int((srgb.blueComponent * 255.0).rounded())
        return String(format: "#%02X%02X%02X", max(0, min(255, r)), max(0, min(255, g)), max(0, min(255, b)))
    }

    var relativeLuminance: Double {
        guard let srgb = usingColorSpace(.sRGB) else { return 0.5 }
        return 0.2126 * Double(srgb.redComponent) + 0.7152 * Double(srgb.greenComponent) + 0.0722 * Double(srgb.blueComponent)
    }

    var simdRGB: SIMD3<Float> {
        guard let srgb = usingColorSpace(.sRGB) else { return SIMD3<Float>(0.5, 0.5, 0.5) }
        return SIMD3<Float>(Float(srgb.redComponent), Float(srgb.greenComponent), Float(srgb.blueComponent))
    }
}

extension Color {
    static func fromHex(_ hex: String, default fallback: Color = .accentColor) -> Color {
        Color(nsColor: NSColor.fromHex(hex, default: NSColor(fallback)))
    }
}
