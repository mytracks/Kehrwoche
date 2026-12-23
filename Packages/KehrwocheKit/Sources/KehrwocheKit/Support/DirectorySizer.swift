import Darwin
import Foundation
import Synchronization

public struct Measurement: Hashable, Sendable {
    public var bytes: Int64 = 0
    public var newestModification: Date?
    public var unreadableItems = 0

    mutating func add(_ other: Measurement) {
        bytes += other.bytes
        unreadableItems += other.unreadableItems
        if let date = other.newestModification { newestModification = max(newestModification ?? date, date) }
    }
}

/// Measures occupied disk space. Does not follow links and stays on the volume.
public enum DirectorySizer {
    public static func measure(_ paths: [String]) async throws -> Measurement {
        let isCancelled = Atomic(false)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                // Blocks for a long time and must not occupy a thread of the cooperative pool.
                DispatchQueue.global(qos: .userInitiated).async {
                    var total = Measurement()
                    for path in paths {
                        guard let measurement = measure(path, isCancelled: { isCancelled.load(ordering: .relaxed) })
                        else {
                            continuation.resume(throwing: CancellationError())
                            return
                        }
                        total.add(measurement)
                    }
                    continuation.resume(returning: total)
                }
            }
        } onCancel: {
            isCancelled.store(true, ordering: .relaxed)
        }
    }

    /// Returns `nil` if cancelled.
    static func measure(_ path: String, isCancelled: () -> Bool) -> Measurement? {
        var result = Measurement()
        var newest = 0
        var seenLinks: Set<UInt64> = []
        var steps = 0
        let completed = FileTree.walk(path) { entry in
            steps += 1
            if steps % 2048 == 0, isCancelled() { return .stop }
            guard let status = entry.status else {
                result.unreadableItems += 1
                return .proceed
            }
            let isDirectory = status.st_mode & S_IFMT == S_IFDIR
            if !isDirectory && status.st_nlink > 1 && !seenLinks.insert(status.st_ino).inserted { return .proceed }
            result.bytes += Int64(status.st_blocks) * 512
            newest = max(newest, status.st_mtimespec.tv_sec)
            return .proceed
        }
        guard completed, !isCancelled() else { return nil }
        if newest > 0 { result.newestModification = Date(timeIntervalSince1970: TimeInterval(newest)) }
        return result
    }
}

enum FileTree {
    enum Step { case proceed, skip, stop }

    struct Entry {
        let pointer: UnsafeMutablePointer<FTSENT>
        /// `nil` if the item could not be read.
        let status: stat?

        var depth: Int { Int(pointer.pointee.fts_level) }
        var isDirectory: Bool { Int32(pointer.pointee.fts_info) == FTS_D }
        var path: String { String(cString: pointer.pointee.fts_path) }
        var name: String { path.lastComponent }
    }

    /// Visits every item once, folders before their contents. Returns `false` if stopped.
    static func walk(_ root: String, visit: (Entry) -> Step) -> Bool {
        guard let copy = strdup(root) else { return true }
        defer { free(copy) }
        var arguments: [UnsafeMutablePointer<CChar>?] = [copy, nil]
        guard let stream = fts_open(&arguments, FTS_PHYSICAL | FTS_XDEV | FTS_NOCHDIR, nil) else { return true }
        defer { fts_close(stream) }
        while let pointer = fts_read(stream) {
            let status: stat?
            switch Int32(pointer.pointee.fts_info) {
            case FTS_DP: continue
            case FTS_DNR, FTS_ERR, FTS_NS: status = nil
            default: status = pointer.pointee.fts_statp?.pointee
            }
            switch visit(Entry(pointer: pointer, status: status)) {
            case .proceed: break
            case .skip: fts_set(stream, pointer, FTS_SKIP)
            case .stop: return false
            }
        }
        return true
    }
}
