import Foundation
import IOKit

/// CPU from host statistics, GPU from the IOAccelerator's PerformanceStatistics, RAM from VM statistics
/// and macOS's memory pressure level. No admin rights needed.
final class SystemStats {
    private var lastTicks: (user: UInt64, sys: UInt64, idle: UInt64, nice: UInt64)?

    func cpuPercent() -> Double? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }
        let t = (UInt64(info.cpu_ticks.0), UInt64(info.cpu_ticks.1), UInt64(info.cpu_ticks.2), UInt64(info.cpu_ticks.3))
        // cpu_ticks order: USER, SYSTEM, IDLE, NICE
        let now = (user: t.0, sys: t.1, idle: t.2, nice: t.3)
        defer { lastTicks = now }
        guard let prev = lastTicks else { return nil }
        let busy = Double((now.user - prev.user) + (now.sys - prev.sys) + (now.nice - prev.nice))
        let total = busy + Double(now.idle - prev.idle)
        return total > 0 ? busy / total * 100 : nil
    }

    /// "Memory Used" as Activity Monitor shows it: app memory + wired + compressed, as a percent of installed RAM.
    func ramPercent() -> Double? {
        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }
        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)
        let total = Double(ProcessInfo.processInfo.physicalMemory)
        guard total > 0, pageSize > 0 else { return nil }
        let app = Double(vm.internal_page_count) - Double(vm.purgeable_count)
        let used = (max(app, 0) + Double(vm.wire_count) + Double(vm.compressor_page_count)) * Double(pageSize)
        return min(100, used / total * 100)
    }

    /// macOS's own memory pressure: 1 normal, 2 warning, 4 critical.
    func ramPressure() -> MemoryPressure? {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else { return nil }
        switch level {
        case 4: return .critical
        case 2: return .high
        default: return .ok
        }
    }

    func gpuPercent() -> Double? {
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iter) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iter) }
        var best: Double?
        var service = IOIteratorNext(iter)
        while service != 0 {
            if let props = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any],
               let u = (props["Device Utilization %"] as? NSNumber)?.doubleValue {
                best = max(best ?? 0, u)
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iter)
        }
        return best
    }
}

enum MemoryPressure: Int, Equatable {
    case ok = 1, high = 2, critical = 4
    var word: String { self == .ok ? "OK" : self == .high ? "High" : "Critical" }
    /// How full the meter looks: a third, two thirds, or full.
    var fill: Double { self == .ok ? 33 : self == .high ? 66 : 100 }
}
