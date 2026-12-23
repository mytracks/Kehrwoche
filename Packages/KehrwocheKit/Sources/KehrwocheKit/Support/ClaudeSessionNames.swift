import CryptoKit
import Foundation

/// Names of Claude Code sessions, looked up by the name of their temporary folder.
/// Read from the session lists only, never from conversations.
struct ClaudeSessionNames: Sendable {
    private var names: [String: String] = [:]

    init(home: String) {
        let desktop = home.appending(component: "Library/Application Support/Claude/claude-code-sessions")
        let sessions = Files.subfolders(of: desktop).map { desktop.appending(component: $0) }
            .flatMap { account in Files.subfolders(of: account).map { account.appending(component: $0) } }
            .flatMap(Self.objects)
        for session in sessions {
            add(session["title"], for: session["cliSessionId"])
        }
        // A session gets a new ID when it is continued; its earlier folders remain.
        for session in sessions {
            for id in session["priorCliSessionIds"] as? [Any] ?? [] { add(session["title"], for: id) }
        }
        for session in Self.objects(in: home.appending(component: ".claude/sessions")) {
            add(session["name"], for: session["sessionId"])
        }
    }

    subscript(folder: String) -> String? { names[folder] }

    private mutating func add(_ name: Any?, for id: Any?) {
        guard let id = id as? String, let name = (name as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty, names[id] == nil
        else { return }
        names[id] = name
        let number = Self.folderNumber(of: id)
        names[number] = name
        // Whether small numbers are filled up with zeros is unknown.
        names[String(repeating: "0", count: 12 - number.count) + number] = name
    }

    private static func objects(in folder: String) -> [[String: Any]] {
        Files.names(in: folder).filter { $0.hasSuffix(".json") }.compactMap {
            guard let data = FileManager.default.contents(atPath: folder.appending(component: $0)) else { return nil }
            return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        }
    }

    /// Claude Code names the folder by a number derived from the session ID. Undocumented, see the design of the
    /// OpenSpec change `name-claude-sessions`.
    static func folderNumber(of id: String) -> String {
        let number = SHA256.hash(data: Data(id.utf8)).prefix(8).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        return String(number % 1_000_000_000_000)
    }
}
