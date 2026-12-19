import AppKit
import Foundation
import IOKit.ps

struct PowerStateSnapshot: Equatable {
    var isOnBattery: Bool = false
    var batteryLevelPercent: Int? = nil
    var isLowPowerMode: Bool = false
    var isThermalThrottled: Bool = false
    var isScreenAsleep: Bool = false
    var isSessionInactive: Bool = false
    var excludedAppActiveName: String? = nil
    var occludedScreenIDs: Set<String> = []

    var isOccludedByFullscreen: Bool {
        let count = NSScreen.screens.count
        return count > 0 && occludedScreenIDs.count >= count
    }
}

/// Zero-polling power & lifecycle monitor using IOKit runloop callbacks, NSWorkspace, and ThermalState.
@MainActor
final class PowerMonitorService {
    var onStateChanged: ((PowerStateSnapshot) -> Void)?
    var onScreensWake: (() -> Void)?
    var onSpaceChanged: (() -> Void)?
    var onThemeChanged: (() -> Void)?
    var onScreenParametersChanged: (() -> Void)?

    private(set) var snapshot = PowerStateSnapshot()
    private var occlusionCheckEnabled: Bool = false
    private var excludedBundleIDs: Set<String> = []
    private var occlusionTimer: Timer?
    private var screenDebounceWorkItem: DispatchWorkItem?
    private var powerRunLoopSource: CFRunLoopSource?

    private var ncTokens: [NSObjectProtocol] = []
    private var wncTokens: [NSObjectProtocol] = []
    private var dncTokens: [NSObjectProtocol] = []

    init() {
        let power = Self.queryPowerInfo()
        snapshot.isOnBattery = power.isOnBattery
        snapshot.batteryLevelPercent = power.levelPercent
        snapshot.isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        snapshot.isThermalThrottled = Self.queryIsThermalThrottled()
        setupObservers()
        setupPowerSourceCallback()
    }

    func stop() {
        occlusionTimer?.invalidate()
        occlusionTimer = nil
        screenDebounceWorkItem?.cancel()

        for token in ncTokens { NotificationCenter.default.removeObserver(token) }
        for token in wncTokens { NSWorkspace.shared.notificationCenter.removeObserver(token) }
        for token in dncTokens { DistributedNotificationCenter.default().removeObserver(token) }
        ncTokens.removeAll()
        wncTokens.removeAll()
        dncTokens.removeAll()

        if let source = powerRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
            powerRunLoopSource = nil
        }
    }

    func setExcludedAppBundleIDs(_ ids: [String]) {
        let next = Set(ids)
        guard next != excludedBundleIDs else { return }
        excludedBundleIDs = next
        evaluateExcludedAppNow()
    }

    func setOcclusionCheckEnabled(_ enabled: Bool) {
        guard occlusionCheckEnabled != enabled else { return }
        occlusionCheckEnabled = enabled
        updateOcclusionTimer()
        if !enabled && !snapshot.occludedScreenIDs.isEmpty {
            snapshot.occludedScreenIDs.removeAll()
            notifyChanged()
        } else if enabled {
            evaluateOcclusionNow()
        }
    }

    func evaluateOcclusionNow() {
        guard occlusionCheckEnabled, !snapshot.isScreenAsleep, !snapshot.isSessionInactive else { return }
        let occluded = Self.queryOccludedScreenIDs()
        if snapshot.occludedScreenIDs != occluded {
            snapshot.occludedScreenIDs = occluded
            notifyChanged()
        }
    }

    func evaluateExcludedAppNow() {
        guard !excludedBundleIDs.isEmpty else {
            if snapshot.excludedAppActiveName != nil {
                snapshot.excludedAppActiveName = nil
                notifyChanged()
            }
            return
        }
        let front = NSWorkspace.shared.frontmostApplication
        let activeName: String?
        if let front, let bid = front.bundleIdentifier, excludedBundleIDs.contains(bid) {
            activeName = front.localizedName ?? bid
        } else {
            activeName = nil
        }
        if snapshot.excludedAppActiveName != activeName {
            snapshot.excludedAppActiveName = activeName
            notifyChanged()
        }
    }

    // MARK: - Private Setup

    private func setupObservers() {
        let nc = NotificationCenter.default
        let wnc = NSWorkspace.shared.notificationCenter
        let dnc = DistributedNotificationCenter.default()

        ncTokens.append(nc.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.scheduleScreenParametersChange()
            }
        })

        ncTokens.append(nc.addObserver(
            forName: Notification.Name.NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
                if self.snapshot.isLowPowerMode != lowPower {
                    self.snapshot.isLowPowerMode = lowPower
                    self.notifyChanged()
                }
            }
        })

        ncTokens.append(nc.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let throttled = Self.queryIsThermalThrottled()
                if self.snapshot.isThermalThrottled != throttled {
                    self.snapshot.isThermalThrottled = throttled
                    self.notifyChanged()
                }
            }
        })

        dncTokens.append(dnc.addObserver(
            forName: NSNotification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.onThemeChanged?() }
        })

        wncTokens.append(wnc.addObserver(
            forName: NSWorkspace.screensDidSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.snapshot.isScreenAsleep = true
                self.updateOcclusionTimer()
                self.notifyChanged()
            }
        })

        wncTokens.append(wnc.addObserver(
            forName: NSWorkspace.screensDidWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.snapshot.isScreenAsleep = false
                self.updateOcclusionTimer()
                self.onScreensWake?()
                self.notifyChanged()
            }
        })

        wncTokens.append(wnc.addObserver(
            forName: NSWorkspace.sessionDidResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.snapshot.isSessionInactive = true
                self.updateOcclusionTimer()
                self.notifyChanged()
            }
        })

        wncTokens.append(wnc.addObserver(
            forName: NSWorkspace.sessionDidBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.snapshot.isSessionInactive = false
                self.updateOcclusionTimer()
                self.onScreensWake?()
                self.notifyChanged()
            }
        })

        wncTokens.append(wnc.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.onSpaceChanged?()
                self.evaluateOcclusionNow()
            }
        })

        wncTokens.append(wnc.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.evaluateExcludedAppNow()
                self?.evaluateOcclusionNow()
            }
        })
    }

    private func setupPowerSourceCallback() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOPowerSourceCallbackType = { ctx in
            guard let ctx else { return }
            let monitor = Unmanaged<PowerMonitorService>.fromOpaque(ctx).takeUnretainedValue()
            Task { @MainActor in
                let power = PowerMonitorService.queryPowerInfo()
                if monitor.snapshot.isOnBattery != power.isOnBattery || monitor.snapshot.batteryLevelPercent != power.levelPercent {
                    monitor.snapshot.isOnBattery = power.isOnBattery
                    monitor.snapshot.batteryLevelPercent = power.levelPercent
                    monitor.notifyChanged()
                }
            }
        }
        if let source = IOPSNotificationCreateRunLoopSource(callback, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            self.powerRunLoopSource = source
        }
    }

    private func scheduleScreenParametersChange() {
        screenDebounceWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.onScreenParametersChanged?()
        }
        screenDebounceWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    private func updateOcclusionTimer() {
        occlusionTimer?.invalidate()
        occlusionTimer = nil

        guard occlusionCheckEnabled, !snapshot.isScreenAsleep, !snapshot.isSessionInactive else {
            return
        }

        occlusionTimer = Timer.scheduledTimer(withTimeInterval: 4.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.evaluateOcclusionNow()
            }
        }
    }

    private func notifyChanged() {
        onStateChanged?(snapshot)
    }

    private static func queryPowerInfo() -> (isOnBattery: Bool, levelPercent: Int?) {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else {
            return (false, nil)
        }
        let type = IOPSGetProvidingPowerSourceType(snapshot)?.takeRetainedValue() as String?
        let onBattery = (type == kIOPSBatteryPowerValue)
        var pct: Int? = nil
        if let list = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] {
            for ps in list {
                if let desc = IOPSGetPowerSourceDescription(snapshot, ps)?.takeUnretainedValue() as? [String: Any],
                   let cur = desc[kIOPSCurrentCapacityKey] as? Int,
                   let maxCap = desc[kIOPSMaxCapacityKey] as? Int, maxCap > 0 {
                    pct = Int((Double(cur) / Double(maxCap) * 100.0).rounded())
                    break
                }
            }
        }
        return (onBattery, pct)
    }

    private static func queryIsThermalThrottled() -> Bool {
        let state = ProcessInfo.processInfo.thermalState
        return state == .serious || state == .critical
    }

    /// Returns the set of display IDs individually covered by a fullscreen/maximized window.
    private static func queryOccludedScreenIDs() -> Set<String> {
        let myPID = ProcessInfo.processInfo.processIdentifier
        let screens = NSScreen.screens
        guard !screens.isEmpty,
              let infoList = CGWindowListCopyWindowInfo(
                [.optionOnScreenOnly, .excludeDesktopElements],
                kCGNullWindowID
              ) as? [[String: Any]] else {
            return []
        }

        // CoreGraphics window bounds use a top-left global coordinate origin anchored at primary screen maxY.
        let primaryMaxY = screens.first?.frame.maxY ?? 0
        var occluded = Set<String>()

        for screen in screens {
            let cgScreenRect = CGRect(
                x: screen.frame.origin.x,
                y: primaryMaxY - screen.frame.maxY,
                width: screen.frame.width,
                height: screen.frame.height
            )
            let screenArea = max(1, cgScreenRect.width * cgScreenRect.height)

            let isCovered = infoList.contains { info in
                guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                      let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t, ownerPID != myPID,
                      let alpha = info[kCGWindowAlpha as String] as? Double, alpha > 0.9,
                      let boundsDict = info[kCGWindowBounds as String] as? [String: CGFloat],
                      let x = boundsDict["X"],
                      let y = boundsDict["Y"],
                      let width = boundsDict["Width"],
                      let height = boundsDict["Height"] else {
                    return false
                }
                if let ownerName = info[kCGWindowOwnerName as String] as? String {
                    if ownerName == "Window Server" || ownerName == "Dock"
                        || ownerName == "Control Center" || ownerName == "NotificationCenter"
                        || ownerName == "Wallpaper" {
                        return false
                    }
                    if ownerName == "Finder",
                       let name = info[kCGWindowName as String] as? String, name.isEmpty {
                        return false
                    }
                }
                let winRect = CGRect(x: x, y: y, width: width, height: height)
                let inter = winRect.intersection(cgScreenRect)
                guard !inter.isNull else { return false }
                let coverage = (inter.width * inter.height) / screenArea
                return coverage >= 0.94
            }

            if isCovered {
                occluded.insert(screen.hikariDisplayID)
            }
        }
        return occluded
    }
}
