import Darwin
import Foundation

/// Volumes that share their free space, or a single volume.
public struct Disk: Identifiable, Hashable, Sendable {
    public let id: String
    public let names: [String]
    public let capacity: Int64
    public let available: Int64
    public let isInternal: Bool

    public var used: Int64 { max(0, capacity - available) }
}

struct MountedVolume: Hashable {
    let path: String
    let name: String
    let device: String
    let fileSystem: String
    let capacity: Int64
    let available: Int64
    let isInternal: Bool

    /// APFS volumes of a container are slices of one synthesized disk: `/dev/disk3s1` and `/dev/disk3s7`.
    var spaceIdentifier: String {
        guard fileSystem == "apfs",
              let match = device.firstMatch(of: /disk[0-9]+/)
        else { return device }
        return String(match.output)
    }
}

public enum Volumes {
    public static func disks() -> [Disk] { group(mountedVolumes()) }

    static func group(_ volumes: [MountedVolume]) -> [Disk] {
        Dictionary(grouping: volumes, by: \.spaceIdentifier).map { id, members in
            let ordered = members.sorted { ($0.path == "/" ? "" : $0.path) < ($1.path == "/" ? "" : $1.path) }
            return (ordered[0].path == "/", Disk(
                id: id, names: ordered.map(\.name), capacity: members.map(\.capacity).max() ?? 0,
                available: members.map(\.available).max() ?? 0, isInternal: members.contains(where: \.isInternal)))
        }
        .sorted { ($0.0 ? 0 : 1, $0.1.names[0]) < ($1.0 ? 0 : 1, $1.1.names[0]) }
        .map(\.1)
    }

    private static func mountedVolumes() -> [MountedVolume] {
        let keys: Set<URLResourceKey> = [
            .volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeIsLocalKey,
            .volumeAvailableCapacityForImportantUsageKey, .volumeIsReadOnlyKey, .volumeIsInternalKey,
        ]
        let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: Array(keys), options: .skipHiddenVolumes) ?? []
        return urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: keys), values.volumeIsLocal == true,
                  let capacity = values.volumeTotalCapacity, capacity > 0, let mount = mount(of: url.path)
            else { return nil }
            // The system volume is read-only by design; other read-only volumes are disk images.
            guard url.path == "/" || values.volumeIsReadOnly != true else { return nil }
            let available = max(
                Int64(values.volumeAvailableCapacity ?? 0), values.volumeAvailableCapacityForImportantUsage ?? 0)
            return MountedVolume(
                path: url.path, name: values.volumeName ?? url.lastPathComponent, device: mount.device,
                fileSystem: mount.fileSystem, capacity: Int64(capacity), available: available,
                isInternal: values.volumeIsInternal ?? false)
        }
    }

    static func mount(of path: String) -> (device: String, fileSystem: String)? {
        var info = statfs()
        guard statfs(path, &info) == 0 else { return nil }
        func text<T>(_ value: T) -> String {
            withUnsafeBytes(of: value) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        }
        return (text(info.f_mntfromname), text(info.f_fstypename))
    }

    /// Free bytes on the volumes of the given paths, each container counted once.
    static func freeSpace(for paths: [String]) -> Int64 {
        var free: [String: Int64] = [:]
        for path in paths {
            var info = statfs()
            guard statfs(path, &info) == 0, let mount = mount(of: path) else { continue }
            let volume = MountedVolume(
                path: path, name: "", device: mount.device, fileSystem: mount.fileSystem, capacity: 0,
                available: 0, isInternal: false)
            free[volume.spaceIdentifier] = Int64(info.f_bavail) * Int64(info.f_bsize)
        }
        return free.values.reduce(0, +)
    }
}

public enum FullDiskAccess {
    /// The database of privacy settings is readable only with Full Disk Access; opening it has no side effect.
    public static func isGranted(home: String = NSHomeDirectory()) -> Bool {
        let descriptor = open("\(home)/Library/Application Support/com.apple.TCC/TCC.db", O_RDONLY)
        guard descriptor >= 0 else { return false }
        close(descriptor)
        return true
    }
}
