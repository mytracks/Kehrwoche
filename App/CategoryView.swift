import KehrwocheKit
import SwiftUI

struct CategoryView: View {
    @Environment(AppModel.self) private var model
    let category: FindingCategory

    var body: some View {
        let findings = model.findings(in: category)
        List {
            ForEach(Risk.allCases, id: \.self) { risk in
                let members = findings.filter { $0.risk == risk && $0.blocker == nil }
                if !members.isEmpty {
                    Section {
                        ForEach(members) { FindingRow(finding: $0) }
                    } header: {
                        RiskHeader(risk: risk, findings: members)
                    }
                }
            }
            let blocked = findings.filter { $0.blocker != nil }
            if !blocked.isEmpty {
                Section {
                    ForEach(blocked) { FindingRow(finding: $0) }
                } header: {
                    GroupHeader(
                        title: String(localized: "Not Possible at the Moment"),
                        explanation: String(localized: "In use, or with work that would be lost."),
                        symbol: "lock.circle.fill", color: .secondary)
                }
            }
        }
        .listStyle(.inset)
        .navigationTitle(category.name)
        .navigationSubtitle(SizeTotal(findings).text)
    }
}

private struct GroupHeader: View {
    let title: String
    let explanation: String
    let symbol: String
    let color: Color

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: symbol).foregroundStyle(color)
            Text(title).font(.headline).foregroundStyle(.primary)
            Text(explanation).font(.callout).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(.vertical, 4)
    }
}

private struct RiskHeader: View {
    @Environment(AppModel.self) private var model
    let risk: Risk
    let findings: [Finding]

    var body: some View {
        let selectable = findings.filter(\.isSelectable)
        let isAllSelected = !selectable.isEmpty && selectable.allSatisfy(model.isSelected)
        HStack {
            GroupHeader(title: risk.name, explanation: risk.explanation, symbol: risk.symbol, color: risk.color)
            Spacer()
            Button(isAllSelected ? "Deselect All" : "Select All") {
                model.setSelected(!isAllSelected, for: selectable)
            }
            .buttonStyle(.link)
            .disabled(selectable.isEmpty)
        }
    }
}

private struct FindingRow: View {
    @Environment(AppModel.self) private var model
    let finding: Finding

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Toggle(isOn: Binding(
                get: { model.isSelected(finding) },
                set: { model.setSelected($0, for: [finding]) })
            ) {
                Text(finding.title)
            }
            .labelsHidden()
            .toggleStyle(.checkbox)
            .disabled(!finding.isSelectable)
            .padding(.top, 1)

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(finding.title).font(.body.weight(.medium)).lineLimit(1).truncationMode(.middle)
                    Text(finding.kind.name).font(.callout).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                }
                if let blocker = finding.blocker {
                    Label(blocker.text, systemImage: "lock.fill").font(.callout).foregroundStyle(.orange)
                }
                if !finding.reasons.isEmpty {
                    Text(finding.reasonText(home: model.environment.home))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let path = finding.path {
                    Text(path.abbreviated(home: model.environment.home))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(path)
                }
            }
            Spacer(minLength: 16)
            VStack(alignment: .trailing, spacing: 3) {
                if finding.size == .pending {
                    ProgressView().controlSize(.small)
                } else {
                    Text(finding.sizeText).monospacedDigit()
                }
                if let lastUsed = finding.lastUsed {
                    Text(lastUsed.formatted(date: .abbreviated, time: .omitted))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .help("Last used")
                        .accessibilityLabel("Last used: \(lastUsed.formatted(date: .long, time: .omitted))")
                }
            }
            if finding.path != nil {
                Button("Show in Finder", systemImage: "magnifyingglass") { model.reveal(finding) }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Show in Finder")
            }
        }
        .padding(.vertical, 5)
        .contextMenu {
            if finding.path != nil { Button("Show in Finder") { model.reveal(finding) } }
            Button("Never Suggest Again") { model.exclude(finding) }.disabled(model.isBusy)
        }
    }
}
