import Foundation
import CoreWLAN

struct SecurityInfo {
    var fileVault: Bool?
    var firewall: Bool?
    var systemIntegrityProtection: Bool?
    var gatekeeper: Bool?
}

enum SecurityCollector {
    static func read() -> SecurityInfo {
        var info = SecurityInfo()
        if let text = Shell.run("/usr/bin/fdesetup", ["status"]) {
            if text.contains("FileVault is On") { info.fileVault = true }
            else if text.contains("FileVault is Off") { info.fileVault = false }
        }
        if let text = Shell.run("/usr/libexec/ApplicationFirewall/socketfilterfw", ["--getglobalstate"]) {
            if text.contains("State = 0") || text.contains("disabled") { info.firewall = false }
            else if text.contains("enabled") || text.contains("State =") { info.firewall = true }
        }
        if let text = Shell.run("/usr/bin/csrutil", ["status"]) {
            if text.contains("status: enabled") { info.systemIntegrityProtection = true }
            else if text.contains("status: disabled") { info.systemIntegrityProtection = false }
        }
        if let text = Shell.run("/usr/sbin/spctl", ["--status"]) {
            if text.contains("assessments enabled") { info.gatekeeper = true }
            else if text.contains("assessments disabled") { info.gatekeeper = false }
        }
        return info
    }
}

struct UpkeepInfo {
    var osVersion: String
    var bootDate: Date?
    var pendingUpdates: [String]?
    var lastUpdateCheck: Date?
    var timeMachineConfigured: Bool?
    var lastBackup: Date?

    var uptimeMinutes: Int? {
        bootDate.map { Int(Date().timeIntervalSince($0) / 60) }
    }
}

enum UpkeepCollector {
    static func read() -> UpkeepInfo {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        var info = UpkeepInfo(osVersion: "\(version.majorVersion).\(version.minorVersion)"
            + (version.patchVersion > 0 ? ".\(version.patchVersion)" : ""))

        var boot = timeval()
        var size = MemoryLayout<timeval>.size
        if sysctlbyname("kern.boottime", &boot, &size, nil, 0) == 0, boot.tv_sec > 0 {
            info.bootDate = Date(timeIntervalSince1970: TimeInterval(boot.tv_sec))
        }

        if let prefs = NSDictionary(contentsOfFile: "/Library/Preferences/com.apple.SoftwareUpdate.plist") {
            if let updates = prefs["RecommendedUpdates"] as? [[String: Any]] {
                info.pendingUpdates = updates.map { update in
                    let name = update["Display Name"] as? String ?? "Update"
                    let version = update["Display Version"] as? String ?? ""
                    return version.isEmpty || name.contains(version) ? name : "\(name) \(version)"
                }
            }
            info.lastUpdateCheck = prefs["LastSuccessfulDate"] as? Date
        }

        if let text = Shell.run("/usr/bin/tmutil", ["destinationinfo"]) {
            if text.contains("No destinations configured") {
                info.timeMachineConfigured = false
            } else if text.contains("Name") {
                info.timeMachineConfigured = true
                if let prefs = NSDictionary(contentsOfFile: "/Library/Preferences/com.apple.TimeMachine.plist"),
                   let destinations = prefs["Destinations"] as? [[String: Any]] {
                    info.lastBackup = destinations
                        .compactMap { ($0["SnapshotDates"] as? [Date])?.max() }
                        .max()
                }
            }
        }
        return info
    }
}

struct NetworkInfo {
    var wifiOn: Bool
    var wifiConnected: Bool
    var signalDbm: Int?
    var linkRateMbps: Double?
    var latencyMs: Double?
    var packetLossPercent: Double?

    var signalLabel: String? {
        guard let dbm = signalDbm else { return nil }
        switch dbm {
        case (-55)...: return "Excellent"
        case (-67)...: return "Good"
        case (-75)...: return "Fair"
        default: return "Weak"
        }
    }

    var isOnline: Bool? {
        guard let loss = packetLossPercent else { return nil }
        return loss < 100
    }
}

enum NetworkCollector {
    static func read() -> NetworkInfo {
        var info = NetworkInfo(wifiOn: false, wifiConnected: false)
        if let interface = CWWiFiClient.shared().interface() {
            info.wifiOn = interface.powerOn()
            let signal = interface.rssiValue()
            let rate = interface.transmitRate()
            if info.wifiOn, signal != 0 {
                info.wifiConnected = true
                info.signalDbm = signal
                info.linkRateMbps = rate > 0 ? rate : nil
            }
        }

        if let text = Shell.run("/sbin/ping", ["-c", "3", "-q", "-t", "4", "1.1.1.1"], timeout: 8) {
            for line in text.split(separator: "\n") {
                if line.contains("packet loss"),
                   let field = line.split(separator: ",").first(where: { $0.contains("packet loss") }),
                   let percent = field.split(separator: "%").first {
                    info.packetLossPercent = Double(percent.trimmingCharacters(in: .whitespaces))
                }
                if line.contains("min/avg/max"), let values = line.split(separator: "=").last {
                    let fields = values.trimmingCharacters(in: .whitespaces).split(separator: "/")
                    if fields.count >= 2 { info.latencyMs = Double(fields[1]) }
                }
            }
        }
        return info
    }
}
