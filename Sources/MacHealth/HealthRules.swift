import Foundation

enum Level: Int, Comparable {
    case good, note, warn, bad
    static func < (lhs: Level, rhs: Level) -> Bool { lhs.rawValue < rhs.rawValue }
}

enum Area {
    case battery, storage, memory, cpu, temperature, security, upkeep, network
}

struct SettingsLink {
    var label: String
    var url: String

    static let network = SettingsLink(label: "Open Network Settings",
                                      url: "x-apple.systempreferences:com.apple.Network-Settings.extension?Firewall")
    static let privacy = SettingsLink(label: "Open Privacy & Security",
                                      url: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension")
    static let softwareUpdate = SettingsLink(label: "Open Software Update",
                                             url: "x-apple.systempreferences:com.apple.Software-Update-Settings.extension")
    static let timeMachine = SettingsLink(label: "Open Time Machine Settings",
                                          url: "x-apple.systempreferences:com.apple.Time-Machine-Settings.extension")
    static let storage = SettingsLink(label: "Open Storage Settings",
                                      url: "x-apple.systempreferences:com.apple.settings.Storage")
}

struct Issue: Identifiable {
    let id = UUID()
    var key: String
    var area: Area
    var level: Level
    var title: String
    var detail: String
    var settings: SettingsLink?
    var listedAtTop = true
}

struct HealthState {
    var hasBattery = true
    var battery: BatteryInfo?
    var storage: StorageInfo?
    var memory: MemoryInfo?
    var cpuUsage: Double?
    var loadAverages: [Double] = []
    var coreCount = ProcessInfo.processInfo.activeProcessorCount
    var thermal: ProcessInfo.ThermalState = .nominal
    var apps: [AppUsage] = []
    var security: SecurityInfo?
    var upkeep: UpkeepInfo?
    var network: NetworkInfo?
    var temperatures = Temperatures()

    var topByCPU: [AppUsage] { Array(apps.sorted { $0.cpuPercent > $1.cpuPercent }.prefix(4)) }
    var topByMemory: [AppUsage] { Array(apps.sorted { $0.memoryBytes > $1.memoryBytes }.prefix(4)) }

    var thermalLevel: Level {
        switch thermal {
        case .critical: return .bad
        case .serious: return .warn
        default: return .good
        }
    }

    var thermalLabel: String {
        switch thermal {
        case .nominal: return "Normal"
        case .fair: return "Warm"
        case .serious: return "Hot, slowing down"
        case .critical: return "Overheating"
        @unknown default: return "Unknown"
        }
    }
}

enum HealthRules {
    static func evaluate(_ state: HealthState) -> [Issue] {
        var issues: [Issue] = []
        func add(_ key: String, _ area: Area, _ level: Level, _ title: String, _ detail: String,
                 settings: SettingsLink? = nil, atTop: Bool = true) {
            issues.append(Issue(key: key, area: area, level: level, title: title, detail: detail, settings: settings,
                                listedAtTop: atTop))
        }

        if let battery = state.battery {
            if let condition = battery.condition, condition != "Normal" {
                add("batteryCondition", .battery, .bad, "Battery needs service", "macOS rates the battery condition as “\(condition)”.")
            }
            if let capacity = battery.maximumCapacityPercent, capacity < 80 {
                add("batteryCapacity", .battery, .warn, "Battery holds \(capacity)% of its original charge",
                    "Below 80% it's considered worn. Expect noticeably shorter battery life.")
            }
            if let rated = battery.designCycleCount, rated > 0, battery.cycleCount >= rated {
                add("batteryCycles", .battery, .warn, "Battery has passed its rated charge cycles",
                    "\(Fmt.number(battery.cycleCount)) cycles used; it's rated for \(Fmt.number(rated)).")
            }
        }

        if let celsius = state.temperatures.batteryCelsius, celsius >= TemperatureThresholds.battery.hotAt {
            add("batteryHeat", .temperature, .warn, "Battery is hot",
                "\(Fmt.temperature(celsius)). Sustained heat wears a battery faster.")
        }

        if let storage = state.storage {
            if let smart = storage.smartStatus, smart != "Verified", smart != "Not Supported" {
                add("drive", .storage, .bad, "The drive is reporting a hardware problem",
                    "Its self-check status is “\(smart)”. Back up now and have it looked at.")
            }
            let gigabyte: Int64 = 1_000_000_000
            let space = "\(Fmt.disk(storage.freeBytes)) free of \(Fmt.disk(storage.totalBytes))."
            if storage.freeFraction < 0.05 || storage.freeBytes < 10 * gigabyte {
                add("diskSpace", .storage, .bad, "Disk is almost full", space + " macOS slows down and updates can fail.", settings: .storage)
            } else if storage.freeFraction < 0.10 || storage.freeBytes < 25 * gigabyte {
                add("diskSpace", .storage, .warn, "Disk is getting full", space, settings: .storage)
            }
        }

        if let memory = state.memory, memory.pressureLevel >= 2 {
            let hog = state.topByMemory.first.map { " \($0.name) is using the most (\(Fmt.memory($0.memoryBytes)))." } ?? ""
            if memory.pressureLevel >= 4 {
                add("memory", .memory, .bad, "Memory is critically low", "Apps may stall or quit." + hog)
            } else {
                add("memory", .memory, .warn, "Memory is under pressure", "Things may feel slow." + hog)
            }
        }

        switch state.thermal {
        case .critical:
            add("heat", .temperature, .bad, "Mac is overheating", "macOS is cutting performance hard to cool down.")
        case .serious:
            add("heat", .temperature, .warn, "Mac is running hot", "macOS is slowing things down to manage heat.")
        default:
            break
        }
        if state.loadAverages.count >= 2, state.loadAverages[1] > Double(state.coreCount) * 2 {
            let hog = state.topByCPU.first.map { " \($0.name) is the busiest app." } ?? ""
            add("cpuLoad", .cpu, .warn, "CPU has been overloaded for several minutes", "More work is queued than the cores can handle." + hog)
        }

        if let security = state.security {
            if security.fileVault == false {
                add("fileVault", .security, .warn, "FileVault disk encryption is off", "If the laptop is lost, its files can be read.", settings: .privacy)
            }
            if security.systemIntegrityProtection == false {
                add("sip", .security, .warn, "System Integrity Protection is off", "System files aren't protected from modification.")
            }
            if security.gatekeeper == false {
                add("gatekeeper", .security, .warn, "Gatekeeper is off", "Apps from unidentified developers can run unchecked.", settings: .privacy)
            }
            if security.firewall == false {
                add("firewall", .security, .note, "Firewall is off", "Incoming connections are not filtered.", settings: .network, atTop: false)
            }
        }

        if let upkeep = state.upkeep {
            if let updates = upkeep.pendingUpdates, !updates.isEmpty {
                add("updates", .upkeep, .note, updates.count == 1 ? "A software update is available" : "\(updates.count) software updates are available",
                    updates.prefix(3).joined(separator: ", "), settings: .softwareUpdate)
            }
            if let minutes = upkeep.uptimeMinutes, minutes > 30 * 1440 {
                add("uptime", .upkeep, .note, "No restart in \(minutes / 1440) days", "An occasional restart clears out built-up clutter.")
            }
            if upkeep.timeMachineConfigured == false {
                add("timeMachine", .upkeep, .note, "No Time Machine backup is set up", "Time Machine has no backup disk.", settings: .timeMachine, atTop: false)
            } else if let last = upkeep.lastBackup, Date().timeIntervalSince(last) > 14 * 86400 {
                add("timeMachine", .upkeep, .warn, "Last Time Machine backup was \(Int(Date().timeIntervalSince(last) / 86400)) days ago",
                    "Connect the backup drive to bring it up to date.", settings: .timeMachine)
            }
        }

        if let network = state.network, network.isOnline == false {
            add("offline", .network, .note, "No internet connection", "The connection test got no reply.")
        }

        return issues.sorted { $0.level > $1.level }
    }
}
