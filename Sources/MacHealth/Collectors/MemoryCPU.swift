import Foundation

struct MemoryInfo {
    var totalBytes: UInt64
    var appBytes: UInt64
    var wiredBytes: UInt64
    var compressedBytes: UInt64
    var pressureLevel: Int
    var swapUsedBytes: UInt64

    // Same formula as "Memory Used" in Activity Monitor.
    var usedBytes: UInt64 { appBytes + wiredBytes + compressedBytes }
    var usedFraction: Double { totalBytes > 0 ? min(Double(usedBytes) / Double(totalBytes), 1) : 0 }

    var pressureLabel: String {
        switch pressureLevel {
        case 4: return "Critical"
        case 2: return "Elevated"
        default: return "Normal"
        }
    }
}

enum MemoryCollector {
    static func read() -> MemoryInfo? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS, let total = Sysctl.uint64("hw.memsize") else { return nil }

        let page = UInt64(sysconf(_SC_PAGESIZE))
        let internalPages = UInt64(stats.internal_page_count)
        let purgeablePages = UInt64(stats.purgeable_count)
        let appPages = internalPages > purgeablePages ? internalPages - purgeablePages : 0

        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.size
        let swapUsed: UInt64 = sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0 ? swap.xsu_used : 0

        return MemoryInfo(
            totalBytes: total,
            appBytes: appPages * page,
            wiredBytes: UInt64(stats.wire_count) * page,
            compressedBytes: UInt64(stats.compressor_page_count) * page,
            pressureLevel: Int(Sysctl.int32("kern.memorystatus_vm_pressure_level") ?? 1),
            swapUsedBytes: swapUsed
        )
    }
}

final class CPUSampler {
    private var previous: (busy: UInt64, total: UInt64)?

    func sample() -> Double? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        let user = UInt64(info.cpu_ticks.0), system = UInt64(info.cpu_ticks.1)
        let idle = UInt64(info.cpu_ticks.2), nice = UInt64(info.cpu_ticks.3)
        let current = (busy: user + system + nice, total: user + system + nice + idle)
        defer { previous = current }

        guard let last = previous, current.total > last.total else { return nil }
        return Double(current.busy - last.busy) / Double(current.total - last.total)
    }

    static func loadAverages() -> [Double] {
        var loads = [Double](repeating: 0, count: 3)
        return getloadavg(&loads, 3) == 3 ? loads : []
    }
}

struct AppUsage: Identifiable {
    var id: String { name }
    var name: String
    var cpuPercent: Double
    var memoryBytes: UInt64
}

enum ProcessCollector {
    static func usageByApp() -> [AppUsage] {
        guard let output = Shell.run("/bin/ps", ["-axww", "-o", "pcpu=,rss=,comm="], mergeStderr: false) else { return [] }

        var totals: [String: (cpu: Double, kilobytes: UInt64)] = [:]
        for line in output.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard parts.count == 3, let cpu = Double(parts[0]), let rss = UInt64(parts[1]) else { continue }
            let name = appName(forExecutable: String(parts[2]))
            let existing = totals[name] ?? (0, 0)
            totals[name] = (existing.cpu + cpu, existing.kilobytes + rss)
        }
        return totals.map { AppUsage(name: $0.key, cpuPercent: $0.value.cpu, memoryBytes: $0.value.kilobytes * 1024) }
    }

    static func appName(forExecutable path: String) -> String {
        let components = path.split(separator: "/")
        if let bundle = components.first(where: { $0.hasSuffix(".app") }) {
            return String(bundle.dropLast(4))
        }
        let name = String(components.last ?? Substring(path))
        return friendlyNames.first { name.hasPrefix($0.key) }?.value ?? name
    }

    private static let friendlyNames = [
        "com.apple.WebKit.WebContent": "Web pages (WebKit)",
        "com.apple.WebKit.GPU": "Web graphics (WebKit)",
        "com.apple.WebKit.Networking": "Web networking (WebKit)",
        "MacHealth": "Mac Health",
    ]
}
