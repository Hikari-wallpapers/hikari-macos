import Darwin
import Foundation

struct ResourceSnapshot: Equatable {
    var cpuPercent: Double = 0.0
    var memoryMB: Double = 0.0
    var thermalStateText: String = "Норма"
}

/// Lightweight on-demand CPU/RAM telemetry using Mach task_info (zero background polling when hidden).
@MainActor
final class ResourceMetricsService: ObservableObject {
    @Published private(set) var snapshot = ResourceSnapshot()
    @Published private(set) var cpuHistory: [Double] = []
    @Published private(set) var memoryHistory: [Double] = []
    private var timer: Timer?

    func startMonitoring() {
        stopMonitoring()
        sample()
        timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.sample()
            }
        }
    }

    func stopMonitoring() {
        timer?.invalidate()
        timer = nil
    }

    func sample() {
        let memMB = Self.queryResidentMemoryMB()
        let cpu = Self.queryCPUPercent()
        let thermal: String
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: thermal = "Норма"
        case .fair: thermal = "Лёгкий нагрев"
        case .serious: thermal = "Серьёзный нагрев"
        case .critical: thermal = "Критический"
        @unknown default: thermal = "Норма"
        }
        snapshot = ResourceSnapshot(cpuPercent: cpu, memoryMB: memMB, thermalStateText: thermal)
        cpuHistory.append(cpu)
        memoryHistory.append(memMB)
        if cpuHistory.count > 30 { cpuHistory.removeFirst(cpuHistory.count - 30) }
        if memoryHistory.count > 30 { memoryHistory.removeFirst(memoryHistory.count - 30) }
    }

    private static func queryResidentMemoryMB() -> Double {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size) / 4
        let kerr: kern_return_t = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: 1) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        guard kerr == KERN_SUCCESS else { return 0 }
        return Double(info.resident_size) / (1024.0 * 1024.0)
    }

    private static func queryCPUPercent() -> Double {
        var threadList: thread_act_array_t?
        var threadCount: mach_msg_type_number_t = 0
        guard task_threads(mach_task_self_, &threadList, &threadCount) == KERN_SUCCESS,
              let threads = threadList else {
            return 0
        }
        defer {
            let size = vm_size_t(Int(threadCount) * MemoryLayout<thread_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: threads), size)
        }

        var totalCPU: Double = 0
        for i in 0..<Int(threadCount) {
            var threadInfo = thread_basic_info()
            var infoCount = mach_msg_type_number_t(THREAD_INFO_MAX)
            let kr = withUnsafeMutablePointer(to: &threadInfo) {
                $0.withMemoryRebound(to: integer_t.self, capacity: 1) {
                    thread_info(threads[i], thread_flavor_t(THREAD_BASIC_INFO), $0, &infoCount)
                }
            }
            if kr == KERN_SUCCESS && (threadInfo.flags & TH_FLAGS_IDLE) == 0 {
                totalCPU += Double(threadInfo.cpu_usage) / Double(TH_USAGE_SCALE) * 100.0
            }
        }
        return totalCPU
    }
}
