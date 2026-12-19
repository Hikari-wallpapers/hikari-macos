import AppKit
import QuartzCore

/// Hardware-accelerated atmospheric particles overlay (Snow, Rain, Fireflies, Bokeh).
/// Uses zero GPU resources when disabled (`.none`) or paused.
@MainActor
final class DesktopParticlesLayer: CAEmitterLayer {
    private var currentSettings = ParticlesOverlaySettings()

    override init() {
        super.init()
        isHidden = true
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        isHidden = true
    }

    func configure(settings: ParticlesOverlaySettings, paused: Bool) {
        currentSettings = settings
        guard settings.style != .none else {
            emitterCells = nil
            isHidden = true
            return
        }

        isHidden = false
        speed = paused ? 0.0 : Float(max(0.3, min(2.0, settings.speed)))
        emitterShape = .rectangle
        emitterMode = .volume
        renderMode = .unordered
        layoutEmitter()

        let cell = CAEmitterCell()
        let density = max(0.1, min(1.0, settings.intensity))

        switch settings.style {
        case .none:
            emitterCells = nil
            return

        case .snow:
            emitterPosition = CGPoint(x: bounds.midX, y: bounds.maxY + 20)
            emitterSize = CGSize(width: bounds.width + 80, height: 10)
            cell.contents = Self.circleSprite(size: 10, color: .white)
            cell.birthRate = Float(18 * density)
            cell.lifetime = 14.0
            cell.velocity = 42
            cell.velocityRange = 22
            cell.emissionLongitude = -.pi * 0.5
            cell.emissionRange = 0.25
            cell.xAcceleration = 6
            cell.scale = 0.35
            cell.scaleRange = 0.28
            cell.alphaSpeed = -0.05
            cell.color = NSColor.white.withAlphaComponent(0.8).cgColor

        case .rain:
            emitterPosition = CGPoint(x: bounds.midX, y: bounds.maxY + 30)
            emitterSize = CGSize(width: bounds.width + 120, height: 10)
            cell.contents = Self.streakSprite(width: 2, height: 18, color: NSColor(calibratedRed: 0.72, green: 0.88, blue: 1.0, alpha: 0.75))
            cell.birthRate = Float(75 * density)
            cell.lifetime = 2.4
            cell.velocity = 540
            cell.velocityRange = 140
            cell.emissionLongitude = -.pi * 0.52
            cell.emissionRange = 0.04
            cell.scale = 0.9
            cell.scaleRange = 0.35
            cell.color = NSColor.white.withAlphaComponent(0.55).cgColor

        case .fireflies:
            emitterPosition = CGPoint(x: bounds.midX, y: bounds.midY)
            emitterSize = bounds.size
            cell.contents = Self.glowSprite(size: 18, color: NSColor(calibratedRed: 1.0, green: 0.88, blue: 0.45, alpha: 1.0))
            cell.birthRate = Float(6 * density)
            cell.lifetime = 8.0
            cell.velocity = 14
            cell.velocityRange = 10
            cell.emissionRange = .pi * 2
            cell.scale = 0.45
            cell.scaleRange = 0.25
            cell.alphaRange = 0.6
            cell.alphaSpeed = -0.08

        case .bokeh:
            emitterPosition = CGPoint(x: bounds.midX, y: bounds.midY)
            emitterSize = bounds.size
            cell.contents = Self.glowSprite(size: 42, color: NSColor.white.withAlphaComponent(0.42))
            cell.birthRate = Float(3.5 * density)
            cell.lifetime = 12.0
            cell.velocity = 8
            cell.velocityRange = 6
            cell.emissionRange = .pi * 2
            cell.scale = 0.65
            cell.scaleRange = 0.45
            cell.alphaSpeed = -0.04
        }

        emitterCells = [cell]
    }

    func setPaused(_ paused: Bool) {
        guard currentSettings.style != .none else { return }
        speed = paused ? 0.0 : Float(max(0.3, min(2.0, currentSettings.speed)))
    }

    override func layoutSublayers() {
        super.layoutSublayers()
        layoutEmitter()
    }

    private func layoutEmitter() {
        switch currentSettings.style {
        case .snow, .rain:
            emitterPosition = CGPoint(x: bounds.midX, y: bounds.maxY + 20)
            emitterSize = CGSize(width: bounds.width + 100, height: 10)
        default:
            emitterPosition = CGPoint(x: bounds.midX, y: bounds.midY)
            emitterSize = bounds.size
        }
    }

    private static func circleSprite(size: CGFloat, color: NSColor) -> CGImage? {
        let img = NSImage(size: CGSize(width: size, height: size))
        img.lockFocus()
        color.setFill()
        NSBezierPath(ovalIn: NSRect(x: 0, y: 0, width: size, height: size)).fill()
        img.unlockFocus()
        return img.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    private static func streakSprite(width: CGFloat, height: CGFloat, color: NSColor) -> CGImage? {
        let img = NSImage(size: CGSize(width: width, height: height))
        img.lockFocus()
        color.setFill()
        NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: width, height: height), xRadius: width * 0.5, yRadius: width * 0.5).fill()
        img.unlockFocus()
        return img.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    private static func glowSprite(size: CGFloat, color: NSColor) -> CGImage? {
        let img = NSImage(size: CGSize(width: size, height: size))
        img.lockFocus()
        if let grad = NSGradient(starting: color, ending: color.withAlphaComponent(0.0)) {
            grad.draw(in: NSRect(x: 0, y: 0, width: size, height: size), relativeCenterPosition: .zero)
        }
        img.unlockFocus()
        return img.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }
}
