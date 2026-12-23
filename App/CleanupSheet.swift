import KehrwocheKit
import SwiftUI

struct CleanupSheet: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            switch model.cleanup {
            case .confirming: ConfirmationView()
            case .running(let current, let completed, let total, let isStopping):
                RunningView(current: current, completed: completed, total: total, isStopping: isStopping)
            case .finished(let report): ResultView(report: report)
            case nil: EmptyView()
            }
        }
        .frame(width: 600)
    }
}

private struct ConfirmationView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let findings = model.selectedFindings
        let cautions = findings.filter { $0.risk == .caution }
        let others = findings.filter { $0.risk != .caution }
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Clean up \(findings.count) items?").font(.title2.bold())
                Text("Total size: \(SizeTotal(findings).text)").foregroundStyle(.secondary).monospacedDigit()
            }
            List {
                if !cautions.isEmpty {
                    Section {
                        ForEach(cautions) { ItemRow(finding: $0, detail: $0.reasonText(home: model.environment.home)) }
                    } header: {
                        Label("May hold data that cannot be restored", systemImage: Risk.caution.symbol)
                            .foregroundStyle(Risk.caution.color)
                    }
                }
                Section {
                    ForEach(others) { ItemRow(finding: $0, detail: nil) }
                }
            }
            .listStyle(.bordered)
            .frame(height: 280)

            Picker("Files and folders", selection: $model.removalMode) {
                Text("Delete permanently").tag(RemovalMode.delete)
                Text("Move to the Trash").tag(RemovalMode.trash)
            }
            .pickerStyle(.radioGroup)

            VStack(alignment: .leading, spacing: 6) {
                if model.removalMode == .trash {
                    note("The space is freed only when you empty the Trash.")
                    if findings.contains(where: \.isAlwaysPermanent) {
                        note("Simulators, worktrees, container data and Trash contents can only be deleted permanently.")
                    }
                } else if findings.contains(where: \.isAlwaysTrashed) {
                    note("Archives are moved to the Trash in any case.")
                }
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { model.closeCleanup() }.keyboardShortcut(.cancelAction)
                Button(model.removalMode == .delete ? "Delete" : "Clean Up", role: .destructive) { model.startCleanup() }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
            }
            .controlSize(.large)
        }
        .padding(24)
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Label(text, systemImage: "info.circle")
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct ItemRow: View {
    let finding: Finding
    let detail: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Image(systemName: finding.risk.symbol)
                .foregroundStyle(finding.risk.color)
                .accessibilityLabel(finding.risk.name)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(finding.title).lineLimit(1).truncationMode(.middle)
                    Text(finding.kind.name).font(.callout).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                }
                if let detail {
                    Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer()
            Text(finding.sizeText).monospacedDigit().foregroundStyle(.secondary)
        }
        .help(finding.location)
    }
}

private struct RunningView: View {
    @Environment(AppModel.self) private var model
    let current: Finding?
    let completed: Int
    let total: Int
    let isStopping: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Cleaning up …").font(.title2.bold())
            ProgressView(value: Double(completed), total: Double(max(total, 1)))
            Text(current?.title ?? " ").lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
            HStack {
                if isStopping { Text("Finishing the current item …").foregroundStyle(.secondary) }
                Spacer()
                Button("Stop") { model.stopCleanup() }.disabled(isStopping).controlSize(.large)
            }
        }
        .padding(24)
        .interactiveDismissDisabled()
    }
}

private struct ResultView: View {
    @Environment(AppModel.self) private var model
    let report: CleanupReport

    var body: some View {
        let done = report.items.filter(\.outcome.isSuccess)
        let problems = report.items.filter { !$0.outcome.isSuccess }
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(done.count) of \(report.items.count) items cleaned up").font(.title2.bold()).foregroundStyle(Color.primary)
                Text("Size of these items: \(SizeTotal(done.map(\.finding)).text)")
                Text("Measured gain of available space: \(report.freedSpace.byteText)")
                Text("The two values can differ, for example because of the Trash, snapshots or shared data.")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(.secondary)
            .monospacedDigit()

            if !problems.isEmpty {
                List(problems) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.finding.title).lineLimit(1).truncationMode(.middle)
                        Text(item.outcome.text).font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
                .listStyle(.bordered)
                .frame(height: 180)
            }
            HStack {
                Button("Show Cleanup History") { model.openHistory() }
                Spacer()
                Button("Done") { model.closeCleanup() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        }
        .padding(24)
    }
}
