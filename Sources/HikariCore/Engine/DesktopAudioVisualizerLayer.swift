import AppKit
import QuartzCore

/// Minimalist GPU-friendly audio visualizer rendered inside DesktopWallpaperWindow.
@MainActor
final class DesktopAudioVisualizerLayer: CALayer {
    private var barLayers: [CALayer] = []
    private let waveLayer = CAShapeLayer()
    private let glowLayer = CAGradientLayer()
    private var settings = AudioVisualizerSettings()
    private var dominantHex: String?
    private let barCount = 48

    override init() {
        super.init()
        setupLayers()
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupLayers()
    }

    private func setupLayers() {
        for _ in 0..<barCount {
            let bar = CALayer()
            bar.cornerRadius = 2.0
            bar.opacity = 0
            addSublayer(bar)
            barLayers.append(bar)
        }

        waveLayer.fillColor = NSColor.clear.cgColor
        waveLayer.lineWidth = 2.5
        waveLayer.lineCap = .round
        waveLayer.opacity = 0
        addSublayer(waveLayer)

        glowLayer.type = .radial
        glowLayer.startPoint = CGPoint(x: 0.5, y: 0.5)
        glowLayer.endPoint = CGPoint(x: 1.0, y: 1.0)
        glowLayer.opacity = 0
        addSublayer(glowLayer)
    }

    func configure(settings: AudioVisualizerSettings, dominantHex: String?) {
        self.settings = settings
        self.dominantHex = dominantHex
        self.isHidden = !settings.enabled

        let baseColor: NSColor
        if settings.useAdaptiveColor, let hex = dominantHex {
            let c = NSColor.fromHex(hex, default: NSColor.fromHex(settings.accentHex))
            baseColor = c.blended(withFraction: 0.45, of: .white) ?? c
        } else {
            baseColor = NSColor.fromHex(settings.accentHex, default: .systemBlue)
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for bar in barLayers {
            bar.backgroundColor = baseColor.cgColor
            bar.opacity = (settings.enabled && settings.style == .bars) ? Float(settings.opacity) : 0
        }
        waveLayer.strokeColor = baseColor.cgColor
        waveLayer.opacity = (settings.enabled && settings.style == .wave) ? Float(settings.opacity) : 0
        glowLayer.colors = [
            baseColor.withAlphaComponent(0.55).cgColor,
            baseColor.withAlphaComponent(0.0).cgColor
        ]
        glowLayer.opacity = (settings.enabled && settings.style == .pulseGlow) ? 0.1 : 0
        CATransaction.commit()
        layoutVisuals()
    }

    override func layoutSublayers() {
        super.layoutSublayers()
        layoutVisuals()
    }

    private func layoutVisuals() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glowLayer.frame = bounds
        waveLayer.frame = bounds
        let horizontalInset = bounds.width * 0.12
        let usableWidth = max(100, bounds.width - horizontalInset * 2)
        let spacing: CGFloat = 4
        let barWidth = max(2, (usableWidth - spacing * CGFloat(barCount - 1)) / CGFloat(barCount))
        for (i, bar) in barLayers.enumerated() {
            let x = horizontalInset + CGFloat(i) * (barWidth + spacing)
            bar.frame = CGRect(x: x, y: 18, width: barWidth, height: max(3, bar.bounds.height))
        }
        CATransaction.commit()
    }

    func update(bands: [Float], energy: Float) {
        guard settings.enabled else { return }
        let sens = Float(settings.sensitivity)

        CATransaction.begin()
        CATransaction.setAnimationDuration(0.08)

        switch settings.style {
        case .bars:
            let horizontalInset = bounds.width * 0.12
            let usableWidth = max(100, bounds.width - horizontalInset * 2)
            let spacing: CGFloat = 4
            let barWidth = max(2, (usableWidth - spacing * CGFloat(barCount - 1)) / CGFloat(barCount))
            for (i, bar) in barLayers.enumerated() {
                let b = i < bands.count ? bands[i] : energy
                let h = CGFloat(min(max(b * sens * 140.0, 3.0), 180.0))
                let x = horizontalInset + CGFloat(i) * (barWidth + spacing)
                bar.frame = CGRect(x: x, y: 18, width: barWidth, height: h)
            }
        case .wave:
            let path = CGMutablePath()
            let count = max(2, bands.count)
            let baseY: CGFloat = 70
            for i in 0..<count {
                let t = CGFloat(i) / CGFloat(count - 1)
                let x = bounds.width * (0.08 + t * 0.84)
                let amp = CGFloat(min(bands[i] * sens * 110.0, 140.0))
                let y = baseY + amp * (i % 2 == 0 ? 1 : -0.55)
                if i == 0 {
                    path.move(to: CGPoint(x: x, y: y))
                } else {
                    let prevT = CGFloat(i - 1) / CGFloat(count - 1)
                    let prevX = bounds.width * (0.08 + prevT * 0.84)
                    let midX = (prevX + x) * 0.5
                    path.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: midX, y: baseY), control2: CGPoint(x: midX, y: y))
                }
            }
            waveLayer.path = path
        case .pulseGlow:
            glowLayer.opacity = Float(min(max(Double(energy * sens) * settings.opacity * 0.9, 0.02), 0.7))
        }

        CATransaction.commit()
    }
}
