import KehrwocheKit
import SwiftUI

struct MainView: View {
    enum Page: Hashable {
        case overview
        case category(FindingCategory)
    }

    @Environment(AppModel.self) private var model
    @State private var page: Page? = .overview

    var body: some View {
        NavigationSplitView {
            List(selection: $page) {
                Label("Overview", systemImage: "internaldrive").tag(Page.overview)
                if !model.categories.isEmpty {
                    Section("Findings") {
                        ForEach(model.categories) { category in
                            Label(category.name, systemImage: category.symbol)
                                .badge(Text(model.total(in: category).bytes.byteText))
                                .tag(Page.category(category))
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 230, ideal: 260)
        } detail: {
            Group {
                switch page {
                case .category(let category) where model.categories.contains(category):
                    CategoryView(category: category).id(category)
                default:
                    OverviewView(page: $page)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !model.findings.isEmpty { SelectionBar() }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if model.isScanning {
                    Button("Stop Analysis", systemImage: "stop.fill") { model.cancelScan() }
                } else {
                    Button("Analyze", systemImage: "arrow.clockwise") { model.startScan() }
                        .disabled(model.isBusy)
                }
            }
        }
        .sheet(isPresented: Binding(get: { model.cleanup != nil }, set: { if !$0 { model.closeCleanup() } })) {
            CleanupSheet().environment(model)
        }
        .onChange(of: model.categories) { _, categories in
            if case .category(let category) = page, !categories.contains(category) { page = .overview }
        }
    }
}

private struct SelectionBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let selected = model.selectedFindings
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(selected.count) items selected")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Text(SizeTotal(selected).text)
                    .font(.title3.bold())
                    .monospacedDigit()
            }
            .accessibilityElement(children: .combine)
            Spacer()
            Button("Select Suggestions") { model.selectSuggestions() }
            Button("Select Nothing") { model.setSelected(false, for: selected) }
                .disabled(selected.isEmpty)
            Button("Clean Up…") { model.confirmCleanup() }
                .buttonStyle(.borderedProminent)
                .disabled(selected.isEmpty || model.isBusy)
        }
        .controlSize(.large)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}
