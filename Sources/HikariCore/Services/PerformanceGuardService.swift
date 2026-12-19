import Foundation

/// User-selectable thermal and battery management strategy.
public enum PerformanceGuardPolicy: String, Codable, CaseIterable, Identifiable, Sendable {
    case ultra = "ultra"
    case balanced = "balanced"
    case batterySaver = "battery_saver"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .ultra: return "Ultra"
        case .balanced: return "Balanced"
        case .batterySaver: return "Battery Saver"
        }
    }
}

/// Snapshot of system conditions fed into the Performance Guard evaluator.
public struct PerformanceGuardInput: Sendable, Equatable {
    public var thermalState: ProcessInfo.ThermalState
    public var isLowPowerMode: Bool
    public var isOnBattery: Bool
    public var batteryLevelPercent: Int?
    public var appCPUUsagePercent: Double

    public init(
        thermalState: ProcessInfo.ThermalState = .nominal,
        isLowPowerMode: Bool = false,
        isOnBattery: Bool = false,
        batteryLevelPercent: Int? = nil,
        appCPUUsagePercent: Double = 0
    ) {
        self.thermalState = thermalState
        self.isLowPowerMode = isLowPowerMode
        self.isOnBattery = isOnBattery
        self.batteryLevelPercent = batteryLevelPercent
        self.appCPUUsagePercent = appCPUUsagePercent
    }
}

/// Resulting rendering budget computed from system pressure and policy.
public struct PerformanceBudget: Sendable, Equatable {
    public var maxFPS: Int
    public var resolutionScale: Double
    public var allowParticles: Bool
    public var allowHeavyFilters: Bool
    public var shouldPause: Bool
    public var reason: String

    public init(
        maxFPS: Int,
        resolutionScale: Double,
        allowParticles: Bool,
        allowHeavyFilters: Bool,
        shouldPause: Bool,
        reason: String
    ) {
        self.maxFPS = maxFPS
        self.resolutionScale = resolutionScale
        self.allowParticles = allowParticles
        self.allowHeavyFilters = allowHeavyFilters
        self.shouldPause = shouldPause
        self.reason = reason
    }
}

/// Pure, testable thermal and battery performance guard.
public enum PerformanceGuardService {
    public static func evaluate(
        input: PerformanceGuardInput,
        policy: PerformanceGuardPolicy = .balanced
    ) -> PerformanceBudget {
        if input.thermalState == .critical {
            return PerformanceBudget(
                maxFPS: 0,
                resolutionScale: 0.5,
                allowParticles: false,
                allowHeavyFilters: false,
                shouldPause: true,
                reason: "critical_thermal"
            )
        }

        if let battery = input.batteryLevelPercent, input.isOnBattery, battery <= 10 {
            return PerformanceBudget(
                maxFPS: 0,
                resolutionScale: 0.5,
                allowParticles: false,
                allowHeavyFilters: false,
                shouldPause: true,
                reason: "critical_battery"
            )
        }

        if input.thermalState == .serious {
            return PerformanceBudget(
                maxFPS: 15,
                resolutionScale: 0.65,
                allowParticles: false,
                allowHeavyFilters: false,
                shouldPause: false,
                reason: "serious_thermal"
            )
        }

        if input.isLowPowerMode || (policy == .batterySaver && input.isOnBattery) {
            return PerformanceBudget(
                maxFPS: 24,
                resolutionScale: 0.75,
                allowParticles: false,
                allowHeavyFilters: false,
                shouldPause: false,
                reason: "low_power"
            )
        }

        if input.thermalState == .fair || input.appCPUUsagePercent >= 45 {
            return PerformanceBudget(
                maxFPS: 30,
                resolutionScale: 0.85,
                allowParticles: policy == .ultra,
                allowHeavyFilters: false,
                shouldPause: false,
                reason: "moderate_pressure"
            )
        }

        switch policy {
        case .ultra:
            return PerformanceBudget(
                maxFPS: 120,
                resolutionScale: 1.0,
                allowParticles: true,
                allowHeavyFilters: true,
                shouldPause: false,
                reason: "nominal_ultra"
            )
        case .balanced:
            return PerformanceBudget(
                maxFPS: input.isOnBattery ? 30 : 60,
                resolutionScale: input.isOnBattery ? 0.9 : 1.0,
                allowParticles: !input.isOnBattery,
                allowHeavyFilters: true,
                shouldPause: false,
                reason: input.isOnBattery ? "balanced_battery" : "nominal_balanced"
            )
        case .batterySaver:
            return PerformanceBudget(
                maxFPS: 30,
                resolutionScale: 0.85,
                allowParticles: false,
                allowHeavyFilters: true,
                shouldPause: false,
                reason: "battery_saver_ac"
            )
        }
    }

    public static func currentBudget(
        policy: PerformanceGuardPolicy,
        isOnBattery: Bool = false,
        batteryLevelPercent: Int? = nil,
        appCPUUsagePercent: Double = 0
    ) -> PerformanceBudget {
        let info = ProcessInfo.processInfo
        return evaluate(
            input: PerformanceGuardInput(
                thermalState: info.thermalState,
                isLowPowerMode: info.isLowPowerModeEnabled,
                isOnBattery: isOnBattery,
                batteryLevelPercent: batteryLevelPercent,
                appCPUUsagePercent: appCPUUsagePercent
            ),
            policy: policy
        )
    }
}
