import Darwin
import Foundation

struct FileIdentity: Hashable, Sendable {
    let device: Int32
    let inode: UInt64
}

/// Result of `lstat`: symbolic links are never followed.
struct FileStatus: Sendable {
    let identity: FileIdentity
    let owner: uid_t
    let isDirectory: Bool
    let isSymbolicLink: Bool
    let allocatedBytes: Int64
    let modified: Date

    init?(path: String) {
        var info = stat()
        guard lstat(path, &info) == 0 else { return nil }
        identity = FileIdentity(device: info.st_dev, inode: info.st_ino)
        owner = info.st_uid
        isDirectory = info.st_mode & S_IFMT == S_IFDIR
        isSymbolicLink = info.st_mode & S_IFMT == S_IFLNK
        allocatedBytes = Int64(info.st_blocks) * 512
        modified = Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec))
    }
}

enum Files {
    static func exists(_ path: String) -> Bool { FileStatus(path: path) != nil }

    /// True only if the file system says that there is nothing; a denied access does not count as missing.
    static func isMissing(_ path: String) -> Bool {
        var info = stat()
        guard stat(path, &info) != 0 else { return false }
        return errno == ENOENT || errno == ENOTDIR
    }

    static func isDirectory(_ path: String) -> Bool { FileStatus(path: path)?.isDirectory ?? false }

    /// The path without symbolic links, or `nil` if it does not exist.
    static func resolved(_ path: String) -> String? {
        guard let buffer = realpath(path, nil) else { return nil }
        defer { free(buffer) }
        return String(cString: buffer)
    }

    static func names(in folder: String) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: folder))?.sorted() ?? []
    }

    /// Names of the real subfolders; symbolic links are left out.
    static func subfolders(of folder: String) -> [String] {
        names(in: folder).filter { isDirectory(folder.appending(component: $0)) }
    }

    static func propertyList(_ path: String) -> [String: Any]? {
        guard let data = FileManager.default.contents(atPath: path) else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
    }

    /// The `/Volumes/<name>` part of a path on another volume.
    static func volumeRoot(of path: String) -> String? {
        let parts = path.split(separator: "/", maxSplits: 2)
        guard parts.count >= 2, parts[0] == "Volumes" else { return nil }
        return "/Volumes/\(parts[1])"
    }
}

extension String {
    func appending(component: String) -> String {
        hasSuffix("/") ? self + component : "\(self)/\(component)"
    }

    var parentPath: String { (self as NSString).deletingLastPathComponent }
    var lastComponent: String { (self as NSString).lastPathComponent }

    /// Whether this path lies strictly inside `folder`.
    func isInside(_ folder: String) -> Bool {
        folder == "/" ? self != "/" : hasPrefix(folder + "/")
    }
}
