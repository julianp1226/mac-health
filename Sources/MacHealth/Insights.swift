import Foundation
import FoundationModels

enum InsightPrompt {
    static let instructions = """
    You are the assistant built into Mac Health, a menu bar app that shows the health of the user's Mac. \
    Each message gives you the Mac's current readings, then the user's question. Answer the question from those readings.

    Reply in plain text: two to four short sentences, no lists, no headings, no markdown. \
    Start with the direct answer or overall verdict, then back it with only the few numbers that matter; don't recite every reading. \
    Each reading ends with a verdict sentence. Trust those verdicts and never contradict them. \
    Mention a reading only if it bears on the question. Never use square brackets. Say only what the readings support, and if they don't answer the question, say so plainly. \
    If you are asked what an app or process is and you are not sure, say you are not sure instead of guessing. \
    Do not recommend third-party cleaner or antivirus apps.
    """

    static func prompt(question: String, state: HealthState, issues: [Issue], history: [Snapshot],
                       previous: (question: String, answer: String)? = nil) -> String {
        var text = "Current readings for this Mac:\n" + readings(state, issues: issues, history: history)
        if let previous {
            text += "\n\nThe user asked just before: \(previous.question)\nYou answered: \(previous.answer)"
        }
        return text + "\n\nQuestion: \(question)"
    }

    static func removingBracketedAsides(_ answer: String) -> String {
        answer.replacingOccurrences(of: #"\s*\[[^\]]*\]"#, with: "", options: .regularExpression)
    }

    static func readings(_ state: HealthState, issues: [Issue], history: [Snapshot]) -> String {
        var lines: [String] = []

        if let battery = state.battery {
            var parts = ["\(battery.chargePercent)% charged"]
            parts.append(battery.isCharging ? "charging" : (battery.onACPower ? "plugged in" : "running on battery"))
            if let minutes = battery.minutesRemaining, !battery.fullyCharged {
                parts.append("about \(Fmt.duration(minutes: minutes)) " + (battery.isCharging ? "until full" : "left"))
            }
            if let capacity = battery.maximumCapacityPercent { parts.append("Apple rates maximum capacity at \(capacity)%") }
            if let measured = battery.measuredCapacityMah, let design = battery.designCapacityMah {
                parts.append("measured capacity \(measured) of \(design) mAh when new")
            }
            parts.append("\(battery.cycleCount) charge cycles" + (battery.designCycleCount.map { " of \($0) rated" } ?? ""))
            if let condition = battery.condition { parts.append("condition \(condition)") }
            if let celsius = state.temperatures.batteryCelsius { parts.append("temperature \(Fmt.temperature(celsius))") }
            let worn = (battery.maximumCapacityPercent ?? 100) < 80 || (battery.condition ?? "Normal") != "Normal"
            lines.append("Battery: " + parts.joined(separator: ", ") + ". Verdict: \(worn ? "the battery is worn" : "battery health is good").")
        } else if !state.hasBattery {
            lines.append("Battery: this Mac has none.")
        }

        if let storage = state.storage {
            let check = storage.smartStatus.map { ", drive self-check \($0 == "Verified" ? "passed" : $0)" } ?? ""
            let verdict = storage.freeFraction >= 0.25 ? "plenty of space" : (storage.freeFraction >= 0.10 ? "filling up but fine" : "running low on space")
            lines.append("Storage: \(Int((storage.usedFraction * 100).rounded()))% full, \(Fmt.disk(storage.usedBytes)) used of \(Fmt.disk(storage.totalBytes)), \(Fmt.disk(storage.freeBytes)) free\(check). Verdict: \(verdict).")
        }

        if let memory = state.memory {
            let apps = state.apps.sorted { $0.memoryBytes > $1.memoryBytes }.prefix(6)
                .map { "\($0.name) \(Fmt.memory($0.memoryBytes))" }.joined(separator: ", ")
            lines.append("Memory: \(Int((memory.usedFraction * 100).rounded()))% used, \(Fmt.memory(memory.usedBytes)) of \(Fmt.memory(memory.totalBytes)), pressure \(memory.pressureLabel), swap used \(Fmt.memory(memory.swapUsedBytes)). Apps using the most memory: \(apps). Verdict: \(memory.pressureLevel >= 4 ? "memory is critically short" : (memory.pressureLevel >= 2 ? "memory is under strain" : "there is enough memory and it is not slowing the Mac down")).")
        }

        var cpu: [String] = []
        if let usage = state.cpuUsage { cpu.append("\(Int((usage * 100).rounded()))% busy overall") }
        if state.loadAverages.count >= 2 {
            cpu.append(String(format: "5-minute load %.1f on %d cores", state.loadAverages[1], state.coreCount))
        }
        cpu.append("heat state \(state.thermalLabel)")
        if let celsius = state.temperatures.chipCelsius { cpu.append("chip temperature \(Fmt.temperature(celsius))") }
        let busiest = state.apps.sorted { $0.cpuPercent > $1.cpuPercent }.prefix(6).filter { $0.cpuPercent >= 0.5 }
            .map { String(format: "%@ %.0f%%", $0.name, $0.cpuPercent) }.joined(separator: ", ")
        let usage = state.cpuUsage ?? 0
        let load = usage >= 0.7 ? "processor is heavily loaded" : (usage >= 0.3 ? "processor is moderately busy" : "processor is lightly loaded and not slowing the Mac down")
        lines.append("Processor: " + cpu.joined(separator: ", ") + "."
            + (busiest.isEmpty ? "" : " Busiest apps, as a percent of one core: \(busiest).") + " Verdict: the \(load).")

        if let security = state.security {
            func onOff(_ value: Bool?) -> String { value.map { $0 ? "on" : "off" } ?? "unknown" }
            lines.append("Security: FileVault \(onOff(security.fileVault)), System Integrity Protection \(onOff(security.systemIntegrityProtection)), Gatekeeper \(onOff(security.gatekeeper)), firewall \(onOff(security.firewall)).")
        }

        if let upkeep = state.upkeep {
            var parts = ["macOS \(upkeep.osVersion)"]
            if let pending = upkeep.pendingUpdates {
                parts.append(pending.isEmpty ? "software is up to date" : "updates available: \(pending.joined(separator: ", "))")
            }
            if let minutes = upkeep.uptimeMinutes { parts.append("last restarted \(Fmt.duration(minutes: minutes)) ago") }
            switch upkeep.timeMachineConfigured {
            case .some(false): parts.append("Time Machine backup not set up")
            case .some(true): parts.append(upkeep.lastBackup.map { "last Time Machine backup \(Fmt.ago($0))" } ?? "Time Machine is set up")
            case nil: break
            }
            lines.append("Upkeep: " + parts.joined(separator: ", ") + ".")
        }

        if let network = state.network {
            var parts: [String] = []
            if !network.wifiOn {
                parts.append("Wi-Fi is off")
            } else if let dbm = network.signalDbm, let label = network.signalLabel {
                parts.append("Wi-Fi signal \(label) (\(dbm) dBm)")
            } else {
                parts.append("Wi-Fi not connected")
            }
            if let rate = network.linkRateMbps { parts.append("link speed \(Int(rate.rounded())) Mbps") }
            if network.isOnline == false {
                parts.append("internet test got no reply")
            } else if let latency = network.latencyMs {
                parts.append("internet round trip \(Int(latency.rounded())) ms")
            }
            lines.append("Network: " + parts.joined(separator: ", ") + ".")
        }

        if history.count >= 2, let first = history.first, let last = history.last {
            var parts = ["disk used went from \(Fmt.disk(first.diskUsedBytes)) to \(Fmt.disk(last.diskUsedBytes))"]
            if let before = first.batteryHealthPercent, let after = last.batteryHealthPercent {
                parts.append(String(format: "measured battery capacity went from %.1f%% to %.1f%%", before, after))
            }
            lines.append("Trend from \(first.day) to \(last.day): " + parts.joined(separator: ", ") + ".")
        }

        var slowdowns: [String] = []
        if (state.cpuUsage ?? 0) >= 0.7 { slowdowns.append("the processor is heavily loaded") }
        if (state.memory?.pressureLevel ?? 1) >= 2 { slowdowns.append("memory is under strain") }
        if state.thermal == .serious || state.thermal == .critical { slowdowns.append("the Mac is hot and being throttled") }
        if let storage = state.storage, storage.freeFraction < 0.05 { slowdowns.append("the disk is almost full") }
        lines.append("Performance overall: " + (slowdowns.isEmpty
            ? "nothing in these readings would make the Mac feel slow right now."
            : "likely causes of slowness are that " + slowdowns.joined(separator: ", and ") + "."))
        lines.append("Security and backup settings do not affect speed.")

        if issues.isEmpty {
            lines.append("The app's own checks found nothing that needs attention.")
        } else {
            lines.append("The app's own checks flagged: "
                + issues.map { "\($0.title) (\($0.level >= .warn ? "needs a look" : "suggestion"))" }.joined(separator: "; ") + ".")
        }
        return lines.joined(separator: "\n")
    }
}

@MainActor
final class Insights: ObservableObject {
    @Published var draft = ""
    @Published private(set) var question = ""
    @Published private(set) var answer = ""
    @Published private(set) var isAnswering = false
    @Published private(set) var problem: String?

    private var task: Task<Void, Never>?
    private var previous: (question: String, answer: String)?

    static var unavailableReason: String? {
        switch SystemLanguageModel.default.availability {
        case .available:
            return nil
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible: return "Questions need Apple Intelligence, which this Mac doesn't support."
            case .appleIntelligenceNotEnabled: return "Turn on Apple Intelligence in System Settings to ask questions here."
            case .modelNotReady: return "The on-device model is still downloading. Try again in a while."
            @unknown default: return "The on-device model isn't available right now."
            }
        @unknown default:
            return "The on-device model isn't available right now."
        }
    }

    func ask(_ text: String, state: HealthState, issues: [Issue], history: [Snapshot]) {
        task?.cancel()
        let prompt = InsightPrompt.prompt(question: text, state: state, issues: issues, history: history, previous: previous)
        question = text
        answer = ""
        problem = nil
        isAnswering = true

        task = Task { [weak self] in
            do {
                let session = LanguageModelSession(instructions: InsightPrompt.instructions)
                for try await partial in session.streamResponse(to: prompt) {
                    guard let self, !Task.isCancelled else { return }
                    self.answer = InsightPrompt.removingBracketedAsides(partial.content)
                }
                guard let self, !Task.isCancelled else { return }
                self.previous = (text, self.answer)
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.problem = "Couldn't get an answer: \(error.localizedDescription)"
            }
            self?.isAnswering = false
        }
    }
}
