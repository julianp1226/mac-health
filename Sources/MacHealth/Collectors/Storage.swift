import Foundation

struct StorageInfo {
    var totalBytes: Int64
    var freeBytes: Int64
    var smartStatus: String?

    var usedBytes: Int64 { max(totalBytes - freeBytes, 0) }
    var usedFraction: Double { totalBytes > 0 ? Double(usedBytes) / Double(totalBytes) : 0 }
    var freeFraction: Double { totalBytes > 0 ? Double(freeBytes) / Double(totalBytes) : 0 }
}

struct FolderSize: Identifiable {
    var id: String { path }
    var path: String
    var name: String
    var bytes: Int64
}

enum StorageCollector {
    static func space() -> StorageInfo? {
        let root = URL(fileURLWithPath: "/")
        guard let values = try? root.resourceValues(forKeys: [
            .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey,
        ]), let total = values.volumeTotalCapacity else { return nil }

        let free = values.volumeAvailableCapacityForImportantUsage ?? Int64(values.volumeAvailableCapacity ?? 0)
        return StorageInfo(totalBytes: Int64(total), freeBytes: free, smartStatus: nil)
    }

    static func smartStatus() -> String? {
        guard let output = Shell.run("/usr/sbin/diskutil", ["info", "-plist", "/"], mergeStderr: false),
              let data = output.data(using: .utf8),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        return plist["SMARTStatus"] as? String
    }

    static func largestFolders(limit: Int = 8) -> [FolderSize] {
        let fileManager = FileManager.default
        let home = fileManager.homeDirectoryForCurrentUser

        func subfolders(of url: URL) -> [URL] {
            let children = (try? fileManager.contentsOfDirectory(
                at: url, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey])) ?? []
            return children.filter { child in
                let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                return values?.isDirectory == true && values?.isSymbolicLink != true
            }
        }

        var candidates: [(url: URL, name: String)] = []
        for folder in subfolders(of: home) {
            if folder.lastPathComponent == "Library" {
                candidates += subfolders(of: folder).map { ($0, "Library/" + $0.lastPathComponent) }
            } else {
                candidates.append((folder, folder.lastPathComponent))
            }
        }
        candidates.append((URL(fileURLWithPath: "/Applications"), "Applications"))

        let lock = NSLock()
        var results: [FolderSize] = []
        DispatchQueue.concurrentPerform(iterations: candidates.count) { index in
            let candidate = candidates[index]
            guard let output = Shell.run("/usr/bin/du", ["-skx", candidate.url.path], timeout: 180, mergeStderr: false),
                  let lastLine = output.split(separator: "\n").last,
                  let kilobytes = Int64(lastLine.split(whereSeparator: { $0 == "\t" || $0 == " " }).first ?? "")
            else { return }
            lock.lock()
            results.append(FolderSize(path: candidate.url.path, name: candidate.name, bytes: kilobytes * 1024))
            lock.unlock()
        }
        return Array(results.sorted { $0.bytes > $1.bytes }.prefix(limit))
    }
}
