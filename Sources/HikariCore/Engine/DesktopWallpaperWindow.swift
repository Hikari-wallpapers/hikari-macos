import AppKit
import AVFoundation
import CoreImage
import QuartzCore
import SwiftUI

enum WallpaperContent {
    case video(url: URL, player: AVQueuePlayer)
    case image(url: URL)
    case shader(id: UUID, config: ShaderWallpaperConfig)
    case web(id: UUID, url: URL)

    var cacheKey: String {
        switch self {
        case .video(let url, _): return "video:\(url.path)"
        case .image(let url): return "image:\(url.path)"
        case .shader(let id, _): return "shader:\(id.uuidString)"
        case .web(let id, let url): return "web:\(id.uuidString):\(url.absoluteString)"
        }
    }

    var videoURL: URL? {
        if case .video(let url, _) = self { return url }
        return nil
    }
}

@MainActor
final class DesktopWallpaperWindow: NSWindow {
    private let containerView: NSView
    private let contentRootLayer = CALayer()
    private let dimmingLayer = CALayer()
    private let tintLayer = CALayer()
    private let particlesLayer = DesktopParticlesLayer()
    private let visualizerLayer = DesktopAudioVisualizerLayer()
    private var clockHostView: NSHostingView<DesktopClockOverlayView>?
    private var widgetsHostView: NSHostingView<DesktopWidgetsOverlayView>?

    private var activeMediaLayer: CALayer?
    private var activeShaderView: MetalShaderWallpaperView?
    private var activeWebView: WebWallpaperView?
    private var activeContentKey: String?
    private(set) var currentURL: URL?

    // Race-condition guard for rapid wallpaper switching during transition animations
    private var transitionGeneration: UInt64 = 0
    private var inFlightOutgoingLayers: [CALayer] = []
    private var inFlightReleaseURLs: [UInt64: (URL, (URL) -> Void)] = [:]

    // Smooth parallax state
    private var parallaxEnabled = false
    private var parallaxIntensity: Double = 0.5
    private var parallaxTarget = CGPoint.zero
    private var parallaxCurrent = CGPoint.zero

    private var currentDominantHex: String?
    private var currentIsDark: Bool = true
    private var currentClockSettings = ClockOverlaySettings()
    private var isContentPaused: Bool = false

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(screen: NSScreen) {
        self.containerView = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))

        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        self.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
        self.collectionBehavior = [
            .canJoinAllSpaces,
            .stationary,
            .ignoresCycle,
            .fullScreenNone
        ]
        self.ignoresMouseEvents = true
        self.isOpaque = true
        self.backgroundColor = .black
        self.hasShadow = false
        self.isReleasedWhenClosed = false
        self.animationBehavior = .none

        containerView.wantsLayer = true
        containerView.layerUsesCoreImageFilters = false
        containerView.layer?.backgroundColor = NSColor.black.cgColor
        containerView.autoresizingMask = [.width, .height]

        contentRootLayer.frame = containerView.bounds
        contentRootLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        contentRootLayer.zPosition = 10
        containerView.layer?.addSublayer(contentRootLayer)

        tintLayer.frame = containerView.bounds
        tintLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        tintLayer.opacity = 0.0
        tintLayer.zPosition = 90
        containerView.layer?.addSublayer(tintLayer)

        dimmingLayer.backgroundColor = NSColor.black.cgColor
        dimmingLayer.opacity = 0.0
        dimmingLayer.zPosition = 100
        dimmingLayer.frame = containerView.bounds
        dimmingLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        containerView.layer?.addSublayer(dimmingLayer)

        visualizerLayer.frame = containerView.bounds
        visualizerLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        visualizerLayer.zPosition = 110
        visualizerLayer.isHidden = true
        containerView.layer?.addSublayer(visualizerLayer)

        particlesLayer.frame = containerView.bounds
        particlesLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        particlesLayer.zPosition = 105
        containerView.layer?.addSublayer(particlesLayer)

        self.contentView = containerView
        self.setFrame(screen.frame, display: true)
    }

    func updateScreenFrame(_ frame: NSRect) {
        guard self.frame != frame else { return }
        setFrame(frame, display: true)
        containerView.frame = NSRect(origin: .zero, size: frame.size)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        contentRootLayer.frame = containerView.bounds
        activeMediaLayer?.frame = contentRootLayer.bounds
        activeShaderView?.frame = containerView.bounds
        activeWebView?.frame = containerView.bounds
        tintLayer.frame = containerView.bounds
        dimmingLayer.frame = containerView.bounds
        particlesLayer.frame = containerView.bounds
        visualizerLayer.frame = containerView.bounds
        clockHostView?.frame = containerView.bounds
        widgetsHostView?.frame = containerView.bounds
        CATransaction.commit()
    }

    func ensureVisibleAtDesktopLevel() {
        self.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
        self.orderFrontRegardless()
    }

    func attachContent(
        _ content: WallpaperContent,
        scalingMode: VideoScalingMode,
        effects: VisualEffectsSettings,
        transitionStyle: TransitionStyle,
        transitionDuration: Double,
        dominantHex: String?,
        isDarkTone: Bool?,
        paused: Bool,
        onPreviousURLReleased: @escaping (URL) -> Void
    ) {
        currentDominantHex = dominantHex
        currentIsDark = isDarkTone ?? true
        isContentPaused = paused

        let key = content.cacheKey
        if activeContentKey == key {
            if case .shader(_, let cfg) = content {
                activeShaderView?.updateConfig(cfg)
            }
            applyVisualParameters(scalingMode: scalingMode, effects: effects)
            setPaused(paused)
            return
        }

        // Immediately flush any earlier in-flight outgoing layers so rapid clicking never leaks decoders or layers
        transitionGeneration &+= 1
        let gen = transitionGeneration
        flushInFlightOutgoing()

        let previousURL = currentURL
        let previousLayer = activeMediaLayer
        let previousShader = activeShaderView
        let previousWeb = activeWebView

        activeContentKey = key
        currentURL = content.videoURL
        activeShaderView = nil
        activeWebView = nil

        let newLayer: CALayer
        switch content {
        case .video(_, let player):
            let pl = AVPlayerLayer(player: player)
            pl.frame = contentRootLayer.bounds
            pl.videoGravity = scalingMode.videoGravity
            pl.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            pl.drawsAsynchronously = true
            newLayer = pl

        case .image(let url):
            let imgLayer = CALayer()
            imgLayer.frame = contentRootLayer.bounds
            imgLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            imgLayer.contents = NSImage(contentsOf: url)
            imgLayer.contentsGravity = Self.contentsGravity(for: scalingMode)
            Self.applyKenBurnsAnimation(to: imgLayer, paused: paused)
            newLayer = imgLayer

        case .shader(_, let config):
            let sv = MetalShaderWallpaperView(frame: containerView.bounds, config: config)
            sv.autoresizingMask = [.width, .height]
            sv.setPaused(paused)
            sv.wantsLayer = true
            containerView.addSubview(sv, positioned: .below, relativeTo: clockHostView)
            activeShaderView = sv
            newLayer = sv.layer ?? CALayer()

        case .web(_, let url):
            let wv = WebWallpaperView(frame: containerView.bounds)
            wv.autoresizingMask = [.width, .height]
            wv.load(url: url)
            wv.setPaused(paused)
            wv.wantsLayer = true
            containerView.addSubview(wv, positioned: .below, relativeTo: clockHostView)
            activeWebView = wv
            newLayer = wv.layer ?? CALayer()
        }

        activeMediaLayer = newLayer
        let isViewBacked = (activeShaderView != nil || activeWebView != nil)
        if !isViewBacked {
            newLayer.zPosition = 20
            contentRootLayer.addSublayer(newLayer)
        }
        applyVisualParameters(scalingMode: scalingMode, effects: effects)

        let effectiveStyle: TransitionStyle = (previousLayer == nil) ? .none : transitionStyle
        let duration = max(0.15, min(2.5, transitionDuration))

        if let prevLayer = previousLayer, effectiveStyle != .none {
            inFlightOutgoingLayers.append(prevLayer)
            if let previousURL {
                inFlightReleaseURLs[gen] = (previousURL, onPreviousURLReleased)
            }
            let cleanup = { [weak self] in
                guard let self else { return }
                previousShader?.removeFromSuperview()
                previousWeb?.teardown()
                previousWeb?.removeFromSuperview()
                if self.transitionGeneration == gen {
                    if let av = prevLayer as? AVPlayerLayer { av.player = nil }
                    prevLayer.removeFromSuperlayer()
                    self.inFlightOutgoingLayers.removeAll { $0 === prevLayer }
                    if let entry = self.inFlightReleaseURLs.removeValue(forKey: gen) {
                        entry.1(entry.0)
                    }
                }
            }
            performTransition(
                style: effectiveStyle,
                duration: duration,
                incoming: newLayer,
                outgoing: prevLayer,
                completion: cleanup
            )
        } else {
            previousShader?.removeFromSuperview()
            previousWeb?.teardown()
            previousWeb?.removeFromSuperview()
            if let av = previousLayer as? AVPlayerLayer { av.player = nil }
            previousLayer?.removeFromSuperlayer()
            if let previousURL {
                onPreviousURLReleased(previousURL)
            }
        }
    }

    func applyVisualParameters(scalingMode: VideoScalingMode, effects: VisualEffectsSettings) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.18)
        dimmingLayer.opacity = Float(max(0.0, min(0.85, effects.dimmingOpacity)))
        tintLayer.backgroundColor = NSColor.fromHex(effects.tintHex, default: .clear).cgColor
        tintLayer.opacity = Float(max(0.0, min(0.6, effects.tintOpacity)))
        CATransaction.commit()

        guard let layer = activeMediaLayer else { return }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let playerLayer = layer as? AVPlayerLayer {
            if playerLayer.videoGravity != scalingMode.videoGravity {
                playerLayer.videoGravity = scalingMode.videoGravity
            }
        } else if activeShaderView == nil && activeWebView == nil {
            layer.contentsGravity = Self.contentsGravity(for: scalingMode)
        }
        CATransaction.commit()

        let needsCI = effects.needsCoreImageFilters
        if containerView.layerUsesCoreImageFilters != needsCI {
            containerView.layerUsesCoreImageFilters = needsCI
        }

        guard needsCI else {
            if layer.filters != nil { layer.filters = nil }
            return
        }

        layer.filters = Self.buildCoreImageFilters(from: effects)
    }

    func applyClockOverlay(_ settings: ClockOverlaySettings) {
        currentClockSettings = settings
        guard settings.enabled else {
            clockHostView?.removeFromSuperview()
            clockHostView = nil
            return
        }

        let overlayView = DesktopClockOverlayView(
            settings: settings,
            isDarkWallpaper: currentIsDark,
            isPaused: isContentPaused
        )
        if let host = clockHostView {
            host.rootView = overlayView
        } else {
            let host = NSHostingView(rootView: overlayView)
            host.frame = containerView.bounds
            host.autoresizingMask = [.width, .height]
            host.wantsLayer = true
            host.layer?.zPosition = 200
            containerView.addSubview(host)
            clockHostView = host
        }
    }

    func applyParticlesOverlay(_ settings: ParticlesOverlaySettings) {
        particlesLayer.configure(settings: settings, paused: isContentPaused)
    }

    func applyShaderPreferredFPS(_ fps: Int) {
        activeShaderView?.setPreferredFPS(fps)
    }

    func applyDesktopWidgets(
        settings: DesktopWidgetsSettings,
        weather: WeatherSnapshot?,
        track: NowPlayingTrack?,
        cpuPercent: Double,
        memoryMB: Double
    ) {
        guard settings.hasAnyEnabled else {
            widgetsHostView?.removeFromSuperview()
            widgetsHostView = nil
            return
        }
        let view = DesktopWidgetsOverlayView(
            settings: settings,
            weather: weather,
            track: track,
            cpuPercent: cpuPercent,
            memoryMB: memoryMB,
            isDark: currentIsDark
        )
        if let host = widgetsHostView {
            host.rootView = view
        } else {
            let host = NSHostingView(rootView: view)
            host.frame = containerView.bounds
            host.autoresizingMask = [.width, .height]
            host.wantsLayer = true
            host.layer?.zPosition = 195
            containerView.addSubview(host)
            widgetsHostView = host
        }
    }

    func applyAudioVisualizer(_ settings: AudioVisualizerSettings) {
        visualizerLayer.configure(settings: settings, dominantHex: currentDominantHex)
    }

    func updateAudioVisualizer(bands: [Float], energy: Float) {
        visualizerLayer.update(bands: bands, energy: energy)
        activeShaderView?.setAudioEnergy(energy)
    }

    func configureParallax(enabled: Bool, intensity: Double) {
        parallaxEnabled = enabled
        parallaxIntensity = max(0, min(1, intensity))
        if !enabled {
            parallaxTarget = .zero
            parallaxCurrent = .zero
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.25)
            contentRootLayer.setAffineTransform(.identity)
            CATransaction.commit()
        }
    }

    func updateParallaxNormalized(_ normalized: CGPoint) {
        activeShaderView?.setMouseNormalized(normalized)
        guard parallaxEnabled, !isContentPaused else { return }
        let maxShift = CGFloat(6.0 + parallaxIntensity * 14.0)
        let scale = CGFloat(1.02 + parallaxIntensity * 0.04)
        parallaxTarget = CGPoint(x: normalized.x * maxShift, y: normalized.y * maxShift)
        parallaxCurrent = CGPoint(
            x: parallaxCurrent.x + (parallaxTarget.x - parallaxCurrent.x) * 0.25,
            y: parallaxCurrent.y + (parallaxTarget.y - parallaxCurrent.y) * 0.25
        )
        var t = CGAffineTransform.identity
        let cx = contentRootLayer.bounds.midX
        let cy = contentRootLayer.bounds.midY
        t = t.translatedBy(x: cx + parallaxCurrent.x, y: cy + parallaxCurrent.y)
        t = t.scaledBy(x: scale, y: scale)
        t = t.translatedBy(x: -cx, y: -cy)

        CATransaction.begin()
        CATransaction.setAnimationDuration(0.08)
        contentRootLayer.setAffineTransform(t)
        CATransaction.commit()
    }

    func setPaused(_ paused: Bool) {
        isContentPaused = paused
        activeShaderView?.setPaused(paused)
        activeWebView?.setPaused(paused)
        particlesLayer.setPaused(paused)
        if activeShaderView == nil && activeWebView == nil, let layer = activeMediaLayer, !(layer is AVPlayerLayer) {
            if paused {
                layer.speed = 0
            } else {
                layer.speed = 1
            }
        }
    }

    func detach(onReleased: (URL) -> Void) {
        transitionGeneration &+= 1
        flushInFlightOutgoing()

        let oldURL = currentURL
        currentURL = nil
        activeContentKey = nil

        activeShaderView?.removeFromSuperview()
        activeShaderView = nil
        activeWebView?.teardown()
        activeWebView?.removeFromSuperview()
        activeWebView = nil

        if let av = activeMediaLayer as? AVPlayerLayer {
            av.player = nil
        }
        activeMediaLayer?.removeFromSuperlayer()
        activeMediaLayer = nil

        if let oldURL {
            onReleased(oldURL)
        }
    }

    // MARK: - Transition Engine

    private func flushInFlightOutgoing() {
        for layer in inFlightOutgoingLayers {
            layer.removeAllAnimations()
            if let av = layer as? AVPlayerLayer {
                av.player = nil
            }
            layer.removeFromSuperlayer()
        }
        inFlightOutgoingLayers.removeAll()
        for (_, pair) in inFlightReleaseURLs {
            pair.1(pair.0)
        }
        inFlightReleaseURLs.removeAll()
    }

    private func performTransition(
        style: TransitionStyle,
        duration: Double,
        incoming: CALayer,
        outgoing: CALayer,
        completion: @escaping () -> Void
    ) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(duration)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
        CATransaction.setCompletionBlock(completion)

        switch style {
        case .none:
            completion()

        case .crossfade:
            incoming.opacity = 0
            let fadeIn = CABasicAnimation(keyPath: "opacity")
            fadeIn.fromValue = 0
            fadeIn.toValue = 1
            fadeIn.duration = duration
            incoming.add(fadeIn, forKey: "hikari.transition.fadeIn")
            incoming.opacity = 1

        case .dipToBlack:
            let outAnim = CABasicAnimation(keyPath: "opacity")
            outAnim.fromValue = 1
            outAnim.toValue = 0
            outAnim.duration = duration * 0.5
            outgoing.add(outAnim, forKey: "hikari.transition.dipOut")
            outgoing.opacity = 0

            incoming.opacity = 0
            let inAnim = CABasicAnimation(keyPath: "opacity")
            inAnim.fromValue = 0
            inAnim.toValue = 1
            inAnim.beginTime = CACurrentMediaTime() + duration * 0.45
            inAnim.duration = duration * 0.55
            inAnim.fillMode = .backwards
            incoming.add(inAnim, forKey: "hikari.transition.dipIn")
            incoming.opacity = 1

        case .zoomBlur:
            let scaleIn = CABasicAnimation(keyPath: "transform.scale")
            scaleIn.fromValue = 1.08
            scaleIn.toValue = 1.0
            scaleIn.duration = duration
            incoming.add(scaleIn, forKey: "hikari.transition.zoomIn")

            let fadeIn = CABasicAnimation(keyPath: "opacity")
            fadeIn.fromValue = 0
            fadeIn.toValue = 1
            fadeIn.duration = duration
            incoming.add(fadeIn, forKey: "hikari.transition.fadeIn")
            incoming.opacity = 1

            let scaleOut = CABasicAnimation(keyPath: "transform.scale")
            scaleOut.fromValue = 1.0
            scaleOut.toValue = 0.96
            scaleOut.duration = duration
            outgoing.add(scaleOut, forKey: "hikari.transition.zoomOut")

        case .slide:
            let w = contentRootLayer.bounds.width
            let slideIn = CABasicAnimation(keyPath: "transform.translation.x")
            slideIn.fromValue = w * 0.35
            slideIn.toValue = 0
            slideIn.duration = duration
            incoming.add(slideIn, forKey: "hikari.transition.slideIn")

            let fadeIn = CABasicAnimation(keyPath: "opacity")
            fadeIn.fromValue = 0.2
            fadeIn.toValue = 1
            fadeIn.duration = duration
            incoming.add(fadeIn, forKey: "hikari.transition.fadeIn")
            incoming.opacity = 1

            let slideOut = CABasicAnimation(keyPath: "transform.translation.x")
            slideOut.fromValue = 0
            slideOut.toValue = -w * 0.25
            slideOut.duration = duration
            outgoing.add(slideOut, forKey: "hikari.transition.slideOut")

        case .wipe:
            let mask = CALayer()
            mask.backgroundColor = NSColor.white.cgColor
            mask.frame = CGRect(x: 0, y: 0, width: 0, height: incoming.bounds.height)
            incoming.mask = mask
            let wipe = CABasicAnimation(keyPath: "bounds.size.width")
            wipe.fromValue = 0
            wipe.toValue = incoming.bounds.width
            wipe.duration = duration
            wipe.fillMode = .forwards
            mask.frame = incoming.bounds
            mask.add(wipe, forKey: "hikari.transition.wipe")
            DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.05) { [weak incoming] in
                incoming?.mask = nil
            }
        }

        CATransaction.commit()
    }

    // MARK: - Helpers

    nonisolated static func buildCoreImageFilters(from effects: VisualEffectsSettings) -> [CIFilter]? {
        var filters: [CIFilter] = []

        if effects.blurRadius > 0.1, let blur = CIFilter(name: "CIGaussianBlur") {
            blur.setDefaults()
            blur.setValue(effects.blurRadius, forKey: kCIInputRadiusKey)
            filters.append(blur)
        }

        let needsColorAdjust = abs(effects.saturation - 1.0) > 0.01
            || abs(effects.brightness) > 0.01
            || abs(effects.contrast - 1.0) > 0.01
        if needsColorAdjust, let color = CIFilter(name: "CIColorControls") {
            color.setDefaults()
            color.setValue(effects.saturation, forKey: kCIInputSaturationKey)
            color.setValue(effects.brightness, forKey: kCIInputBrightnessKey)
            color.setValue(effects.contrast, forKey: kCIInputContrastKey)
            filters.append(color)
        }

        if abs(effects.hue) > 0.02, let hue = CIFilter(name: "CIHueAdjust") {
            hue.setDefaults()
            hue.setValue(effects.hue, forKey: kCIInputAngleKey)
            filters.append(hue)
        }

        if abs(effects.temperature - 6500.0) > 50.0, let temp = CIFilter(name: "CITemperatureAndTint") {
            temp.setDefaults()
            temp.setValue(CIVector(x: 6500, y: 0), forKey: "inputNeutral")
            temp.setValue(CIVector(x: effects.temperature, y: 0), forKey: "inputTargetNeutral")
            filters.append(temp)
        }

        if effects.vignette > 0.02, let vig = CIFilter(name: "CIVignette") {
            vig.setDefaults()
            vig.setValue(effects.vignette, forKey: kCIInputIntensityKey)
            vig.setValue(1.8, forKey: kCIInputRadiusKey)
            filters.append(vig)
        }

        if let lutPath = effects.lutFilePath, !lutPath.isEmpty,
           let lutFilter = CubeLUTParser.makeFilter(fromFilePath: lutPath) {
            filters.append(lutFilter)
        }

        return filters.isEmpty ? nil : filters
    }

    private static func contentsGravity(for mode: VideoScalingMode) -> CALayerContentsGravity {
        switch mode {
        case .fill: return .resizeAspectFill
        case .fit: return .resizeAspect
        case .stretch: return .resize
        }
    }

    private static func applyKenBurnsAnimation(to layer: CALayer, paused: Bool) {
        let scale = CABasicAnimation(keyPath: "transform.scale")
        scale.fromValue = 1.0
        scale.toValue = 1.12
        scale.duration = 28.0
        scale.autoreverses = true
        scale.repeatCount = .infinity
        scale.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(scale, forKey: "hikari.kenBurns.scale")

        let drift = CABasicAnimation(keyPath: "transform.translation")
        drift.fromValue = CGSize(width: -18, height: -10)
        drift.toValue = CGSize(width: 18, height: 10)
        drift.duration = 36.0
        drift.autoreverses = true
        drift.repeatCount = .infinity
        drift.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(drift, forKey: "hikari.kenBurns.drift")

        layer.speed = paused ? 0 : 1
    }
}
