// Prints a scan of this Mac as a table. Read-only: this tool contains no way to remove anything.
import Foundation
import KehrwocheKit

let settings = ScanSettings()
let environment = ScanEnvironment.live()
let start = Date()
var findings: [Finding.ID: Finding] = [:]

print("Project folders: \(SearchRoots.automatic(environment).joined(separator: ", "))")
for await event in ScanEngine(environment: environment).scan(settings: settings) {
    switch event {
    case .finding(let finding): findings[finding.id] = finding
    case .withdrawn(let id): findings[id] = nil
    case .issue(let issue): print("Not analyzed: \(issue.source.rawValue): \(issue.problem)")
    case .progress, .finished: break
    }
}

func size(_ bytes: Int64) -> String { bytes.formatted(.byteCount(style: .file)) }

for category in FindingCategory.allCases {
    let members = findings.values.filter { $0.category == category }.sorted { $0.size.bytes > $1.size.bytes }
    guard !members.isEmpty else { continue }
    print("\n\(category.rawValue): \(size(SizeTotal(members).bytes))")
    for finding in members {
        let mark = finding.blocker != nil ? "-" : finding.isPreselected(settings: settings, now: start) ? "x" : " "
        let used = finding.lastUsed?.formatted(.iso8601.year().month().day()) ?? "?"
        let blocker = finding.blocker.map { " BLOCKED \($0)" } ?? ""
        print("[\(mark)] \(size(finding.size.bytes))\t\(finding.risk)\t\(used)\t\(finding.kind.rawValue)\t\(finding.title)\(blocker)")
    }
}
let suggested = findings.values.filter { $0.isPreselected(settings: settings, now: start) }
print("\nFound \(size(SizeTotal(findings.values).bytes)), suggested \(size(SizeTotal(suggested).bytes))")
print("Duration: \(Date().timeIntervalSince(start).formatted(.number.precision(.fractionLength(1)))) s")
