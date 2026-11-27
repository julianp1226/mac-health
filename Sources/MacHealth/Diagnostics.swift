import Foundation
import FoundationModels

enum Diagnostics {
    static func ask(_ question: String, showPrompt: Bool) -> Never {
        let collector = Collector()
        _ = collector.collect(forceSlow: true)
        Thread.sleep(forTimeInterval: 1)
        var state = collector.collect()
        state.network = NetworkCollector.read()
        let prompt = InsightPrompt.prompt(question: question, state: state, issues: HealthRules.evaluate(state),
                                          history: HistoryStore().snapshots)
        if showPrompt { print(prompt + "\n---") }

        Task {
            do {
                let started = Date()
                let session = LanguageModelSession(instructions: InsightPrompt.instructions)
                let response = try await session.respond(to: prompt)
                print(InsightPrompt.removingBracketedAsides(response.content))
                print(String(format: "(%.1f seconds)", Date().timeIntervalSince(started)))
            } catch {
                print("error: \(error)")
            }
            exit(0)
        }
        dispatchMain()
    }

    static func dump() {
        let collector = Collector()
        _ = collector.collect(forceSlow: true)
        Thread.sleep(forTimeInterval: 1)
        var state = collector.collect()
        state.network = NetworkCollector.read()

        func line(_ label: String, _ value: Any?) {
            print("\(label): \(value.map { "\($0)" } ?? "nil")")
        }

        print("== Battery")
        if let battery = state.battery {
            line("charge %", battery.chargePercent)
            line("charging", battery.isCharging)
            line("on AC", battery.onACPower)
            line("minutes remaining", battery.minutesRemaining)
            line("cycle count", battery.cycleCount)
            line("rated cycles", battery.designCycleCount)
            line("measured mAh", battery.measuredCapacityMah)
            line("design mAh", battery.designCapacityMah)
            line("maximum capacity %", battery.maximumCapacityPercent)
            line("condition", battery.condition)
            line("temperature °C", state.temperatures.batteryCelsius)
        } else {
            print("no battery")
        }

        print("== Storage")
        line("total bytes", state.storage?.totalBytes)
        line("free bytes", state.storage?.freeBytes)
        line("SMART", state.storage?.smartStatus)
        line("drive temperature °C", state.temperatures.driveCelsius)

        print("== Memory")
        line("total bytes", state.memory?.totalBytes)
        line("used bytes", state.memory?.usedBytes)
        line("app bytes", state.memory?.appBytes)
        line("wired bytes", state.memory?.wiredBytes)
        line("compressed bytes", state.memory?.compressedBytes)
        line("pressure level", state.memory?.pressureLevel)
        line("swap used bytes", state.memory?.swapUsedBytes)
        for app in state.topByMemory { print("  \(app.name): \(Fmt.memory(app.memoryBytes))") }

        print("== CPU")
        line("usage", state.cpuUsage)
        line("load averages", state.loadAverages)
        line("cores", state.coreCount)
        line("thermal", state.thermalLabel)
        line("chip temperature °C", state.temperatures.chipCelsius)
        for app in state.topByCPU { print("  \(app.name): \(app.cpuPercent)%") }

        print("== Security")
        line("FileVault", state.security?.fileVault)
        line("firewall", state.security?.firewall)
        line("SIP", state.security?.systemIntegrityProtection)
        line("Gatekeeper", state.security?.gatekeeper)

        print("== Upkeep")
        line("macOS", state.upkeep?.osVersion)
        line("boot date", state.upkeep?.bootDate)
        line("pending updates", state.upkeep?.pendingUpdates)
        line("last update check", state.upkeep?.lastUpdateCheck)
        line("Time Machine configured", state.upkeep?.timeMachineConfigured)
        line("last backup", state.upkeep?.lastBackup)

        print("== Network")
        line("Wi-Fi on", state.network?.wifiOn)
        line("Wi-Fi connected", state.network?.wifiConnected)
        line("signal dBm", state.network?.signalDbm)
        line("link Mbps", state.network?.linkRateMbps)
        line("latency ms", state.network?.latencyMs)
        line("packet loss %", state.network?.packetLossPercent)

        print("== Verdict")
        let issues = HealthRules.evaluate(state)
        if issues.isEmpty { print("no issues") }
        for issue in issues { print("[\(issue.level)] \(issue.title) — \(issue.detail)") }
    }
}
