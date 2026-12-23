import KehrwocheKit
import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") { GeneralSettings() }
            Tab("Project Folders", systemImage: "folder") { FolderSettings() }
            Tab("Exclusions", systemImage: "eye.slash") { ExclusionSettings() }
        }
        .frame(width: 520, height: 360)
    }
}

private struct GeneralSettings: View {
    @Environment(AppModel.self) private var model
    private static let sizes: [Int64] = [0, 1_000_000, 10_000_000, 50_000_000, 100_000_000, 500_000_000]

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                LabeledContent("Suggest when unused for") {
                    Stepper("\(model.settings.staleDays) days", value: $model.settings.staleDays, in: 1...365)
                }
                LabeledContent("Temporary and session files") {
                    Stepper("\(model.settings.temporaryDays) days", value: $model.settings.temporaryDays, in: 1...90)
                }
            } footer: {
                Text("Newer findings are listed, but not preselected.").foregroundStyle(.secondary)
            }
            Section {
                Picker("Leave out findings below", selection: $model.settings.minimumSize) {
                    ForEach(Self.sizes, id: \.self) { Text($0.byteText).tag($0) }
                }
            } footer: {
                Text("Takes effect with the next analysis.").foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct FolderSettings: View {
    @Environment(AppModel.self) private var model
    @State private var isChoosing = false
    @State private var selected: String?
    @State private var roots: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Kehrwoche looks for build products in these folders and everything inside.")
                .foregroundStyle(.secondary)
            List(roots, id: \.self, selection: $selected) { root in
                Label(root.abbreviated(home: model.environment.home), systemImage: "folder")
            }
            .listStyle(.bordered)
            HStack {
                Button("Add…") { isChoosing = true }
                Button("Remove") {
                    model.settings.searchRoots = roots.filter { $0 != selected }
                    selected = nil
                }
                .disabled(selected == nil)
                Spacer()
                Button("Find Automatically") { model.settings.searchRoots = nil }
                    .disabled(model.settings.searchRoots == nil)
            }
        }
        .padding(20)
        .onAppear { roots = model.searchRoots }
        .onChange(of: model.settings.searchRoots) { roots = model.searchRoots }
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.folder], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            let added = urls.map { $0.path(percentEncoded: false) }.map { $0.count > 1 && $0.hasSuffix("/") ? String($0.dropLast()) : $0 }
            model.settings.searchRoots = roots + added.filter { !roots.contains($0) }
        }
    }
}

private struct ExclusionSettings: View {
    @Environment(AppModel.self) private var model
    @State private var selected: Exclusion.ID?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("These findings are never suggested.").foregroundStyle(.secondary)
            List(model.settings.exclusions, selection: $selected) { exclusion in
                VStack(alignment: .leading) {
                    Text(exclusion.title)
                    if let path = exclusion.path {
                        Text(path.abbreviated(home: model.environment.home)).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .listStyle(.bordered)
            .overlay {
                if model.settings.exclusions.isEmpty { Text("No exclusions").foregroundStyle(.secondary) }
            }
            Button("Remove Exclusion") {
                model.settings.exclusions.removeAll { $0.id == selected }
                selected = nil
            }
            .disabled(selected == nil)
        }
        .padding(20)
    }
}
