import Foundation
import IOKit

struct BatteryInfo {
    var chargePercent: Int
    var isCharging: Bool
    var onACPower: Bool
    var fullyCharged: Bool
    var cycleCount: Int
    var designCycleCount: Int?
    var measuredCapacityMah: Int?
    var designCapacityMah: Int?
    var minutesRemaining: Int?

    var maximumCapacityPercent: Int?
    var condition: String?

    var measuredHealthPercent: Double? {
        guard let measured = measuredCapacityMah, let design = designCapacityMah, design > 0 else { return nil }
        return Double(measured) / Double(design) * 100
    }
}

struct BatteryHealthRating {
    var maximumCapacityPercent: Int?
    var condition: String?
}

enum BatteryCollector {
    static func live() -> BatteryInfo? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }

        var unmanaged: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &unmanaged, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let props = unmanaged?.takeRetainedValue() as? [String: Any] else { return nil }

        func int(_ key: String, in dict: [String: Any]) -> Int? { (dict[key] as? NSNumber)?.intValue }
        func bool(_ key: String) -> Bool { (props[key] as? NSNumber)?.boolValue ?? false }

        let detail = props["BatteryData"] as? [String: Any] ?? [:]
        var remaining = int("TimeRemaining", in: props)
        if let value = remaining, value <= 0 || value >= 65535 { remaining = nil }

        return BatteryInfo(
            chargePercent: int("CurrentCapacity", in: props) ?? 0,
            isCharging: bool("IsCharging"),
            onACPower: bool("ExternalConnected"),
            fullyCharged: bool("FullyCharged"),
            cycleCount: int("CycleCount", in: props) ?? 0,
            designCycleCount: int("DesignCycleCount9C", in: props),
            measuredCapacityMah: int("AppleRawMaxCapacity", in: detail) ?? int("AppleRawMaxCapacity", in: props),
            designCapacityMah: int("DesignCapacity", in: detail) ?? int("DesignCapacity", in: props),
            minutesRemaining: remaining
        )
    }

    static func healthRating() -> BatteryHealthRating? {
        guard let output = Shell.run("/usr/sbin/system_profiler", ["SPPowerDataType", "-json"], timeout: 20, mergeStderr: false),
              let data = output.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entries = root["SPPowerDataType"] as? [[String: Any]] else { return nil }

        for entry in entries {
            guard let health = entry["sppower_battery_health_info"] as? [String: Any] else { continue }
            var rating = BatteryHealthRating()
            if let text = health["sppower_battery_health_maximum_capacity"] as? String {
                rating.maximumCapacityPercent = Int(text.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces))
            }
            if let condition = health["sppower_battery_health"] as? String {
                // system_profiler reports "Good" where System Settings shows "Normal".
                rating.condition = condition == "Good" ? "Normal" : condition
            }
            return rating
        }
        return nil
    }
}
