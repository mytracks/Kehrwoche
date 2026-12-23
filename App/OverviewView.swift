import KehrwocheKit
import SwiftUI

struct OverviewView: View {
    @Environment(AppModel.self) private var model
    @Binding var page: MainView.Page?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                status
                if !model.categories.isEmpty { categories }
                disks
                notes
            }
            .frame(maxWidth: 760, alignment: .leading)
            .padding(28)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Overview")
    }

    // MARK: Status

    @ViewBuilder private var status: some View {
        switch model.scanState {
        case .idle:
            VStack(alignment: .leading, spacing: 12) {
                Text("What can go?").font(.largeTitle.bold())
                Text("Kehrwoche looks for data that Xcode, Claude Code, container engines and other tools leave behind. The analysis changes nothing. You decide what is removed.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Analyze") { model.startScan() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.extraLarge)
                    .padding(.top, 4)
            }
        case .running(let completed, let total):
            VStack(alignment: .leading, spacing: 12) {
                Text("Analyzing …").font(.largeTitle.bold())
                ProgressView(value: Double(completed), total: Double(max(total, 1)))
                    .accessibilityLabel("Analyzing …")
                foundText
            }
        case .finished, .cancelled:
            VStack(alignment: .leading, spacing: 6) {
                let suggested = SizeTotal(model.findings.values.filter(model.isSuggested))
                if model.findings.isEmpty {
                    Text("All tidy").font(.largeTitle.bold())
                    Text("No findings above the minimum size.").foregroundStyle(.secondary)
                } else {
                    Text("Safe to remove: \(suggested.text)")
                        .font(.largeTitle.bold())
                    foundText
                }
                if model.scanState == .cancelled {
                    Label("The analysis was stopped, so the list is incomplete.", systemImage: "info.circle")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var foundText: some View {
        Text("Found in total: \(SizeTotal(model.findings.values).text)")
            .foregroundStyle(.secondary)
            .monospacedDigit()
    }

    // MARK: Categories

    private var categories: some View {
        let totals = model.categories.map { ($0, model.total(in: $0)) }
            .sorted { $0.1.bytes > $1.1.bytes }
        let largest = max(totals.first?.1.bytes ?? 1, 1)
        return VStack(alignment: .leading, spacing: 2) {
            Text("Findings").font(.title2.bold()).padding(.bottom, 6)
            ForEach(totals, id: \.0) { category, total in
                Button { page = .category(category) } label: {
                    CategoryRow(category: category, total: total, share: Double(total.bytes) / Double(largest))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: Disks

    private var disks: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Disks").font(.title2.bold())
            ForEach(model.disks) { disk in DiskRow(disk: disk) }
        }
    }

    // MARK: Notes

    @ViewBuilder private var notes: some View {
        if !model.hasFullDiskAccess || !model.issues.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Notes").font(.title2.bold())
                if !model.hasFullDiskAccess {
                    HStack(alignment: .firstTextBaseline) {
                        Label(
                            "Without Full Disk Access the Trash cannot be analyzed. Everything else works. After you allowed it, open Kehrwoche again.",
                            systemImage: "lock")
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 16)
                        Button("Open System Settings") { model.openPrivacySettings() }
                    }
                }
                ForEach(model.issues.filter { $0.problem != .accessDenied }) { issue in
                    Label(issue.text, systemImage: "info.circle")
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
        }
    }
}

private struct CategoryRow: View {
    let category: FindingCategory
    let total: SizeTotal
    let share: Double
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: category.symbol)
                .font(.title3)
                .foregroundStyle(category.color)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(category.name).font(.headline)
                    Text(category.summary).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    Spacer()
                    Text(total.text).monospacedDigit()
                }
                Bar(share: share, color: category.color)
            }
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 9)
        .padding(.horizontal, 10)
        .background(isHovered ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 8))
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .combine)
    }
}

private struct DiskRow: View {
    let disk: Disk

    private var share: Double { disk.capacity > 0 ? Double(disk.used) / Double(disk.capacity) : 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: disk.isInternal ? "internaldrive" : "externaldrive").foregroundStyle(.secondary)
                Text(disk.names.formatted(.list(type: .and))).font(.headline).lineLimit(1)
                Spacer()
                Text("\(disk.available.byteText) of \(disk.capacity.byteText) available")
                    .foregroundStyle(share > 0.9 ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                    .monospacedDigit()
            }
            Bar(share: share, color: share > 0.9 ? .red : .accentColor)
        }
        .accessibilityElement(children: .combine)
    }
}

struct Bar: View {
    let share: Double
    let color: Color

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(color).frame(width: max(4, geometry.size.width * min(share, 1)))
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}
