import Foundation

struct XcodeDetector: Detector {
    func detect(_ context: ScanContext) async -> DetectorOutput {
        let xcode = "\(context.library)/Developer/Xcode"
        var findings = derivedData(context)
        findings += archives(context.environment.archivesFolder)
        for platform in Files.subfolders(of: xcode) where platform.hasSuffix(" DeviceSupport") {
            findings += deviceSupport(xcode.appending(component: platform))
        }
        let singles: [(String, String, FindingKind)] = [
            ("\(xcode)/UserData", "Previews", .previews),
            (xcode, "DocumentationCache", .documentationCache),
            ("\(context.library)/Caches", "com.apple.dt.Xcode", .xcodeSharedCache),
        ]
        for (root, name, kind) in singles {
            guard let root = Files.resolved(root), Files.isDirectory(root.appending(component: name)) else { continue }
            findings += [Finding(
                kind: kind, title: name, path: root.appending(component: name), root: root, risk: .safe,
                reasons: [kind == .documentationCache ? .downloadedAgain : .regenerated])].compactMap(\.self)
        }
        return DetectorOutput(findings: findings)
    }

    // MARK: Derived data

    private static let sharedCaches: Set<String> = [
        "Build", "Index", "Logs", "ModuleCache", "SDKExplicitPrecompiledModules", "SourcePackages",
    ]

    private func derivedData(_ context: ScanContext) -> [Finding] {
        guard let root = Files.resolved(context.environment.derivedDataFolder) else { return [] }
        return Files.subfolders(of: root).compactMap { name in
            let path = root.appending(component: name)
            let info = Files.propertyList(path.appending(component: "info.plist"))
            let isProjectFolder = name.wholeMatch(of: /.+-[a-z]{28}/) != nil
            if let project = info?["WorkspacePath"] as? String {
                var reasons: [Reason] = [.regenerated]
                switch Self.state(of: project, volumesFolder: context.environment.volumesFolder) {
                case .exists: break
                case .missing: reasons.insert(.projectMissing(path: project), at: 0)
                case .volumeNotMounted: reasons.insert(.volumeNotMounted(path: project), at: 0)
                }
                return Finding(
                    kind: .derivedData, title: Self.projectName(name), path: path, root: root, risk: .safe,
                    reasons: reasons, lastUsed: info?["LastAccessedDate"] as? Date)
            }
            if name.hasSuffix(".noindex") || Self.sharedCaches.contains(name) {
                return Finding(
                    kind: .xcodeSharedCache, title: name, path: path, root: root, risk: .safe,
                    reasons: [.regenerated])
            }
            guard isProjectFolder else { return nil }
            return Finding(
                kind: .derivedData, title: Self.projectName(name), path: path, root: root, risk: .safe,
                reasons: [.regenerated])
        }
    }

    enum ProjectState { case exists, missing, volumeNotMounted }

    static func state(of project: String, volumesFolder: String) -> ProjectState {
        guard Files.isMissing(project) else { return .exists }
        if project.isInside(volumesFolder) {
            let volume = project.dropFirst(volumesFolder.count + 1).prefix { $0 != "/" }
            if Files.isMissing(volumesFolder.appending(component: String(volume))) { return .volumeNotMounted }
        }
        return .missing
    }

    /// `MyApp-ajffudauyjwinlgozzpamcwdhayj` belongs to the project `MyApp`.
    static func projectName(_ folder: String) -> String {
        guard let match = folder.wholeMatch(of: /(.+)-[a-z]{28}/) else { return folder }
        return String(match.1)
    }

    // MARK: Archives

    private func archives(_ folder: String) -> [Finding] {
        guard let root = Files.resolved(folder) else { return [] }
        return Files.subfolders(of: root).flatMap { day in
            let dayFolder = root.appending(component: day)
            return Files.subfolders(of: dayFolder).filter { $0.hasSuffix(".xcarchive") }.compactMap { name in
                let path = dayFolder.appending(component: name)
                let info = Files.propertyList(path.appending(component: "Info.plist"))
                let properties = info?["ApplicationProperties"] as? [String: Any]
                let version = properties?["CFBundleShortVersionString"] as? String
                let build = properties?["CFBundleVersion"] as? String
                let title = [
                    info?["Name"] as? String ?? (name as NSString).deletingPathExtension, version,
                    build.map { "(\($0))" },
                ].compactMap(\.self).joined(separator: " ")
                return Finding(
                    kind: .archive, title: title, path: path, root: root, risk: .caution,
                    reasons: [.containsDebugSymbols], lastUsed: info?["CreationDate"] as? Date,
                    usesContentDate: info?["CreationDate"] == nil)
            }
        }
    }

    // MARK: Device support

    /// Folders are called `iPhone17,1 27.2.1 (24B156)`, or without the model in older versions of Xcode.
    static func parseDeviceSupport(_ name: String) -> (model: String, version: String)? {
        guard let match = name.firstMatch(of: /^(?:(\S+) )?([0-9]+(?:\.[0-9]+)*) \(\w+\)/) else { return nil }
        return (match.1.map(String.init) ?? "", String(match.2))
    }

    private func deviceSupport(_ folder: String) -> [Finding] {
        guard let root = Files.resolved(folder) else { return [] }
        let entries = Files.subfolders(of: root).compactMap { name in
            Self.parseDeviceSupport(name).map { (name: name, model: $0.model, version: $0.version) }
        }
        return entries.compactMap { entry in
            let newest = entries.filter { $0.model == entry.model }
                .max { $0.version.compare($1.version, options: .numeric) == .orderedAscending }
            // Without a model the folder can belong to any device, so nothing is known to be superseded.
            let isSuperseded = !entry.model.isEmpty
                && newest?.version.compare(entry.version, options: .numeric) == .orderedDescending
            return Finding(
                kind: .deviceSupport, title: entry.name, path: root.appending(component: entry.name), root: root,
                risk: isSuperseded ? .safe : .review,
                reasons: (isSuperseded ? [.superseded(by: newest?.version ?? "")] : []) + [.copiedFromDeviceAgain])
        }
    }
}
