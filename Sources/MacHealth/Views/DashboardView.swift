import SwiftUI

struct DashboardView: View {
    @ObservedObject var model: HealthModel

    var body: some View {
        ScrollView {
            DashboardContent(model: model).padding(12)
        }
        // .hidden still shows the bar when a mouse is attached; .never does not.
        .scrollIndicators(.never)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            FooterView(model: model)
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
        }
        .frame(width: Layout.popoverSize.width, height: Layout.popoverSize.height)
    }
}

struct DashboardContent: View {
    @ObservedObject var model: HealthModel

    var body: some View {
        VStack(spacing: 10) {
            VerdictHeader(issues: model.issues.filter(\.listedAtTop), hasData: model.lastUpdated != nil)
            AskPanel(model: model)
            CPUCard(model: model)
            MemoryCard(model: model)
            if !model.state.temperatures.isEmpty { TemperatureCard(model: model) }
            if model.state.hasBattery { BatteryCard(model: model) }
            StorageCard(model: model)
            SecurityCard(model: model)
            UpkeepCard(model: model)
            NetworkCard(model: model)
        }
    }
}

struct VerdictHeader: View {
    let issues: [Issue]
    let hasData: Bool

    private var level: Level { issues.map(\.level).max() ?? .good }
    private var urgentCount: Int { issues.filter { $0.level >= .warn }.count }
    private var suggestionCount: Int { issues.count - urgentCount }

    private var title: String {
        guard hasData else { return "Checking…" }
        switch level {
        case .bad: return "Needs attention"
        case .warn: return "Worth a look"
        default: return "Healthy"
        }
    }

    private var subtitle: String {
        guard hasData else { return "" }
        func plural(_ count: Int, _ word: String) -> String { "\(count) \(word)\(count == 1 ? "" : "s")" }
        if urgentCount > 0 {
            let extra = suggestionCount > 0 ? ", plus \(plural(suggestionCount, "suggestion"))" : ""
            return plural(urgentCount, "thing") + " to check" + extra + "."
        }
        if suggestionCount > 0 { return "Nothing urgent. \(plural(suggestionCount, "suggestion"))." }
        return "Nothing needs attention."
    }

    private var symbol: String {
        switch level {
        case .bad: return "xmark.octagon.fill"
        case .warn: return "exclamationmark.circle.fill"
        default: return "checkmark.circle.fill"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 30))
                    .foregroundStyle(hasData ? (level >= .warn ? level.color : .green) : .secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.title2.weight(.semibold))
                    if !subtitle.isEmpty {
                        Text(subtitle).font(.callout).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            if !issues.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(issues) { issue in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Circle()
                                .fill(issue.level.color)
                                .frame(width: 7, height: 7)
                                .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 2 }
                                .accessibilityLabel(issue.level.label)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(issue.title).font(.callout.weight(.medium))
                                Text(issue.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if let link = issue.settings {
                                Spacer(minLength: 0)
                                SettingsButton(link: link)
                            }
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel(in: RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous))
    }
}

struct BatteryCard: View {
    @ObservedObject var model: HealthModel

    var body: some View {
        let level = model.level(for: .battery)
        Card(title: "Battery", symbol: "battery.75percent",
             summary: model.state.battery?.maximumCapacityPercent.map { "\($0)% health" }, level: level) {
            if let battery = model.state.battery {
                Meter(fraction: Double(battery.chargePercent) / 100)
                Row(label: "Charge", value: "\(battery.chargePercent)% · \(chargeStatus(battery))")
                if let minutes = battery.minutesRemaining, !battery.fullyCharged {
                    Row(label: battery.isCharging ? "Until full" : "Time remaining", value: Fmt.duration(minutes: minutes))
                }
                if let capacity = battery.maximumCapacityPercent {
                    Row(label: "Maximum capacity", value: "\(capacity)%", issue: model.issue("batteryCapacity"))
                }
                if let measured = battery.measuredCapacityMah, let design = battery.designCapacityMah,
                   let percent = battery.measuredHealthPercent {
                    Row(label: "Measured", value: "\(Fmt.number(measured)) of \(Fmt.number(design)) mAh (\(Int(percent.rounded()))%)")
                }
                Row(label: "Charge cycles",
                    value: Fmt.number(battery.cycleCount) + (battery.designCycleCount.map { " of \(Fmt.number($0)) rated" } ?? ""),
                    issue: model.issue("batteryCycles"))
                if let condition = battery.condition {
                    Row(label: "Condition", value: condition, issue: model.issue("batteryCondition"))
                }
            } else {
                Text("Reading…").font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private func chargeStatus(_ battery: BatteryInfo) -> String {
        if battery.isCharging { return "Charging" }
        if battery.onACPower { return battery.fullyCharged ? "Fully charged" : "Plugged in, not charging" }
        return "On battery"
    }
}

struct StorageCard: View {
    @ObservedObject var model: HealthModel

    var body: some View {
        let level = model.level(for: .storage)
        Card(title: "Storage", symbol: "internaldrive",
             summary: model.state.storage.map { "\(Fmt.disk($0.freeBytes)) free" }, level: level) {
            if let storage = model.state.storage {
                Meter(fraction: storage.usedFraction, color: level.meterColor)
                Row(label: "Used", value: "\(Fmt.disk(storage.usedBytes)) of \(Fmt.disk(storage.totalBytes))",
                    issue: model.issue("diskSpace"))
                Row(label: "Drive self-check", value: driveHealth(storage.smartStatus), issue: model.issue("drive"))

                if let folders = model.largestFolders {
                    RankedList(caption: "Largest folders", items: folders.map { ($0.name, Fmt.disk($0.bytes)) })
                }
                HStack(spacing: 8) {
                    Button(model.largestFolders == nil ? "Show Largest Folders" : "Rescan") {
                        model.scanLargestFolders()
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .disabled(model.isScanningFolders)
                    .clickable(!model.isScanningFolders)
                    if model.isScanningFolders {
                        ProgressView().controlSize(.small)
                        Text("Scanning…").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 2)
            } else {
                Text("Reading…").font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private func driveHealth(_ status: String?) -> String {
        switch status {
        case "Verified": return "No problems reported"
        case "Not Supported": return "Not available for this drive"
        case .some(let other): return other
        case nil: return "Unknown"
        }
    }
}

struct MemoryCard: View {
    @ObservedObject var model: HealthModel

    var body: some View {
        let level = model.level(for: .memory)
        Card(title: "Memory", symbol: "memorychip",
             summary: model.state.memory.map { "Pressure: \($0.pressureLabel)" }, level: level) {
            if let memory = model.state.memory {
                Meter(fraction: memory.usedFraction, color: level.meterColor)
                Row(label: "Used", value: "\(Fmt.memory(memory.usedBytes)) of \(Fmt.memory(memory.totalBytes))",
                    issue: model.issue("memory"))
                Row(label: "Swap used", value: Fmt.memory(memory.swapUsedBytes))
                RankedList(caption: "Top apps",
                           items: model.state.topByMemory.map { ($0.name, Fmt.memory($0.memoryBytes)) })
            } else {
                Text("Reading…").font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}

struct CPUCard: View {
    @ObservedObject var model: HealthModel

    var body: some View {
        let level = model.level(for: .cpu)
        let state = model.state
        Card(title: "Processor", symbol: "cpu",
             summary: state.cpuUsage.map { "\(Int(($0 * 100).rounded()))% busy" }, level: level) {
            Meter(fraction: state.cpuUsage ?? 0, color: level.meterColor)
            if state.loadAverages.count >= 2 {
                Row(label: "Load, last 5 min",
                    value: String(format: "%.1f across %d cores", state.loadAverages[1], state.coreCount),
                    issue: model.issue("cpuLoad"))
            }
            RankedList(caption: "Top apps",
                       items: state.topByCPU.filter { $0.cpuPercent >= 0.1 }
                           .map { ($0.name, String(format: "%.0f%%", $0.cpuPercent)) })
        }
    }
}

struct TemperatureCard: View {
    @ObservedObject var model: HealthModel

    var body: some View {
        let temperatures = model.state.temperatures
        Card(title: "Temperature", symbol: "thermometer.medium", level: model.level(for: .temperature)) {
            HStack(spacing: 0) {
                if let celsius = temperatures.chipCelsius {
                    TemperatureGauge(celsius: celsius, scale: .chip, level: model.state.thermalLevel, symbol: "cpu", name: "Chip")
                }
                if let celsius = temperatures.batteryCelsius {
                    TemperatureGauge(celsius: celsius, scale: .battery, level: TemperatureThresholds.battery.level(for: celsius),
                                     symbol: "battery.75percent", name: "Battery")
                }
                if let celsius = temperatures.driveCelsius {
                    TemperatureGauge(celsius: celsius, scale: .drive, level: TemperatureThresholds.drive.level(for: celsius),
                                     symbol: "internaldrive", name: "Drive")
                }
            }
            .padding(.top, 4)
            ForEach(model.issues.filter { $0.area == .temperature }) { issue in
                IssueDetail(issue: issue)
            }
        }
    }
}

struct SecurityCard: View {
    @ObservedObject var model: HealthModel

    var body: some View {
        let security = model.state.security
        Card(title: "Security", symbol: "lock.shield", level: model.level(for: .security)) {
            Row(label: "FileVault encryption", value: onOff(security?.fileVault), issue: model.issue("fileVault"))
            Row(label: "System Integrity Protection", value: onOff(security?.systemIntegrityProtection),
                issue: model.issue("sip"))
            Row(label: "Gatekeeper", value: onOff(security?.gatekeeper), issue: model.issue("gatekeeper"))
            Row(label: "Firewall", value: onOff(security?.firewall), issue: model.issue("firewall"))
        }
    }

    private func onOff(_ value: Bool?) -> String {
        guard let value else { return "Unknown" }
        return value ? "On" : "Off"
    }
}

struct UpkeepCard: View {
    @ObservedObject var model: HealthModel

    var body: some View {
        let upkeep = model.state.upkeep
        Card(title: "Upkeep", symbol: "wrench.and.screwdriver", level: model.level(for: .upkeep)) {
            Row(label: "macOS", value: upkeep?.osVersion ?? "…")
            Row(label: "Software updates", value: updates(upkeep), issue: model.issue("updates"))
            if let checked = upkeep?.lastUpdateCheck {
                Row(label: "Last checked", value: Fmt.ago(checked))
            }
            if let minutes = upkeep?.uptimeMinutes {
                Row(label: "Since last restart", value: Fmt.duration(minutes: minutes), issue: model.issue("uptime"))
            }
            Row(label: "Time Machine", value: backup(upkeep), issue: model.issue("timeMachine"))
        }
    }

    private func updates(_ upkeep: UpkeepInfo?) -> String {
        guard let pending = upkeep?.pendingUpdates else { return "Unknown" }
        return pending.isEmpty ? "Up to date" : "\(pending.count) available"
    }

    private func backup(_ upkeep: UpkeepInfo?) -> String {
        switch upkeep?.timeMachineConfigured {
        case .some(false): return "Not set up"
        case .some(true): return upkeep?.lastBackup.map { "Last backup \(Fmt.ago($0))" } ?? "Set up"
        case nil: return "Unknown"
        }
    }
}

struct NetworkCard: View {
    @ObservedObject var model: HealthModel

    var body: some View {
        let network = model.state.network
        Card(title: "Network", symbol: "wifi", level: model.level(for: .network)) {
            Row(label: "Wi-Fi signal", value: signal(network))
            if let rate = network?.linkRateMbps {
                Row(label: "Link speed", value: "\(Int(rate.rounded())) Mbps")
            }
            Row(label: "Internet round trip", value: latency(network), issue: model.issue("offline"))
        }
    }

    private func signal(_ network: NetworkInfo?) -> String {
        guard let network else { return "Measuring…" }
        if !network.wifiOn { return "Wi-Fi is off" }
        guard network.wifiConnected, let dbm = network.signalDbm, let label = network.signalLabel else { return "Not connected" }
        return "\(label) (\(dbm) dBm)"
    }

    private func latency(_ network: NetworkInfo?) -> String {
        guard let network else { return "Measuring…" }
        if network.isOnline == false { return "No reply" }
        guard let latency = network.latencyMs else { return "Unknown" }
        return "\(Int(latency.rounded())) ms"
    }
}

struct FooterView: View {
    @ObservedObject var model: HealthModel

    var body: some View {
        HStack(spacing: 10) {
            Text(model.lastUpdated.map { "Updated \(Fmt.clock.string(from: $0))" } ?? "Checking…")
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Spacer()
            Toggle("Open at login", isOn: Binding(
                get: { model.launchAtLogin },
                set: { model.setLaunchAtLogin($0) }
            ))
            .toggleStyle(.checkbox)
            .font(.caption)
            .clickable()
            Button {
                model.refreshEverything()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .help("Refresh")
            .accessibilityLabel("Refresh")
            .clickable()
            Button("Quit") { NSApplication.shared.terminate(nil) }
                .clickable()
        }
        .buttonStyle(.borderless)
        .controlSize(.small)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .glassPanel(in: Capsule())
    }
}
