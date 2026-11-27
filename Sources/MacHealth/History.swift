import Foundation

struct Snapshot: Codable, Identifiable {
    var day: String
    var batteryMeasuredMah: Int?
    var batteryDesignMah: Int?
    var cycleCount: Int?
    var diskUsedBytes: Int64
    var diskTotalBytes: Int64

    var id: String { day }

    var batteryHealthPercent: Double? {
        guard let measured = batteryMeasuredMah, let design = batteryDesignMah, design > 0 else { return nil }
        return Double(measured) / Double(design) * 100
    }
}

final class HistoryStore {
    private let fileURL: URL
    private(set) var snapshots: [Snapshot] = []
    private let maximumDays = 730

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MacHealth", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        fileURL = support.appendingPathComponent("history.json")
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([Snapshot].self, from: data) {
            snapshots = saved
        }
    }

    func record(_ snapshot: Snapshot) {
        if let index = snapshots.firstIndex(where: { $0.day == snapshot.day }) {
            snapshots[index] = snapshot
        } else {
            snapshots.append(snapshot)
            snapshots.sort { $0.day < $1.day }
        }
        if snapshots.count > maximumDays { snapshots.removeFirst(snapshots.count - maximumDays) }
        if let data = try? JSONEncoder().encode(snapshots) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
