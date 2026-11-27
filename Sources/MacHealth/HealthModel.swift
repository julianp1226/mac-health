import Foundation
import Combine
import ServiceManagement

final class Collector {
    private let cpu = CPUSampler()
    private let sensors = TemperatureSensors()
    private var rating: BatteryHealthRating?
    private var smartStatus: String?
    private var security: SecurityInfo?
    private var upkeep: UpkeepInfo?
    private var slowReadAt: Date?
    private let slowReadingLifetime: TimeInterval = 600

    func collect(forceSlow: Bool = false) -> HealthState {
        var state = HealthState()

        let slowIsStale = slowReadAt.map { Date().timeIntervalSince($0) > slowReadingLifetime } ?? true
        if forceSlow || slowIsStale {
            rating = BatteryCollector.healthRating()
            smartStatus = StorageCollector.smartStatus()
            security = SecurityCollector.read()
            upkeep = UpkeepCollector.read()
            slowReadAt = Date()
        }

        if var battery = BatteryCollector.live() {
            battery.maximumCapacityPercent = rating?.maximumCapacityPercent
            battery.condition = rating?.condition
            state.battery = battery
        } else {
            state.hasBattery = false
        }

        if var storage = StorageCollector.space() {
            storage.smartStatus = smartStatus
            state.storage = storage
        }

        state.memory = MemoryCollector.read()
        state.cpuUsage = cpu.sample()
        state.loadAverages = CPUSampler.loadAverages()
        state.thermal = ProcessInfo.processInfo.thermalState
        state.temperatures = sensors.read()
        state.apps = ProcessCollector.usageByApp()
        state.security = security
        state.upkeep = upkeep
        return state
    }
}

final class HealthModel: ObservableObject {
    @Published private(set) var state = HealthState()
    @Published private(set) var issues: [Issue] = []
    @Published private(set) var history: [Snapshot] = []
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var largestFolders: [FolderSize]?
    @Published private(set) var isScanningFolders = false
    @Published private(set) var launchAtLogin = false

    private let collector = Collector()
    private let store = HistoryStore()
    private let queue = DispatchQueue(label: "machealth.collect", qos: .utility)
    private let networkQueue = DispatchQueue(label: "machealth.network", qos: .utility)
    private var refreshInFlight = false
    private var networkInFlight = false
    private var backgroundTimer: Timer?
    private var liveTimer: Timer?
    private var networkTimer: Timer?

    var overallLevel: Level { issues.map(\.level).max() ?? .good }

    func issue(_ key: String) -> Issue? {
        issues.first { $0.key == key }
    }

    func level(for area: Area) -> Level {
        issues.filter { $0.area == area }.map(\.level).max() ?? .good
    }

    func start() {
        history = store.snapshots
        launchAtLogin = SMAppService.mainApp.status == .enabled
        refresh(forceSlow: true)
        refreshNetwork()
        // CPU usage needs two samples to compare.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.refresh() }
        backgroundTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    func setVisible(_ visible: Bool) {
        liveTimer?.invalidate()
        networkTimer?.invalidate()
        liveTimer = nil
        networkTimer = nil
        guard visible else { return }

        refresh()
        refreshNetwork()
        let live = Timer(timeInterval: 3, repeats: true) { [weak self] _ in self?.refresh() }
        let network = Timer(timeInterval: 30, repeats: true) { [weak self] _ in self?.refreshNetwork() }
        // .common keeps the timers firing while the popover scrolls.
        RunLoop.main.add(live, forMode: .common)
        RunLoop.main.add(network, forMode: .common)
        liveTimer = live
        networkTimer = network
    }

    func refreshEverything() {
        refresh(forceSlow: true)
        refreshNetwork()
    }

    private func refresh(forceSlow: Bool = false) {
        guard !refreshInFlight else { return }
        refreshInFlight = true
        queue.async { [weak self] in
            guard let self else { return }
            let collected = self.collector.collect(forceSlow: forceSlow)
            DispatchQueue.main.async {
                var next = collected
                next.network = self.state.network
                self.state = next
                self.issues = HealthRules.evaluate(next)
                self.lastUpdated = Date()
                self.recordHistory(next)
                self.refreshInFlight = false
            }
        }
    }

    private func refreshNetwork() {
        guard !networkInFlight else { return }
        networkInFlight = true
        networkQueue.async { [weak self] in
            let network = NetworkCollector.read()
            DispatchQueue.main.async {
                guard let self else { return }
                self.state.network = network
                self.issues = HealthRules.evaluate(self.state)
                self.networkInFlight = false
            }
        }
    }

    private func recordHistory(_ state: HealthState) {
        guard let storage = state.storage else { return }
        let snapshot = Snapshot(
            day: Fmt.dayKey.string(from: Date()),
            batteryMeasuredMah: state.battery?.measuredCapacityMah,
            batteryDesignMah: state.battery?.designCapacityMah,
            cycleCount: state.battery?.cycleCount,
            diskUsedBytes: storage.usedBytes,
            diskTotalBytes: storage.totalBytes
        )
        if let today = store.snapshots.last, today.day == snapshot.day,
           today.batteryMeasuredMah == snapshot.batteryMeasuredMah,
           today.cycleCount == snapshot.cycleCount,
           abs(today.diskUsedBytes - snapshot.diskUsedBytes) < 500_000_000 {
            return
        }
        store.record(snapshot)
        history = store.snapshots
    }

    func scanLargestFolders() {
        guard !isScanningFolders else { return }
        isScanningFolders = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let folders = StorageCollector.largestFolders()
            DispatchQueue.main.async {
                self?.largestFolders = folders
                self?.isScanningFolders = false
            }
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Mac Health: could not change launch at login: \(error.localizedDescription)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}
