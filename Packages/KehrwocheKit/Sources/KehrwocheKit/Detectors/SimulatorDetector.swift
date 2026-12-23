import Foundation

struct SimulatorDetector: Detector {
    func detect(_ context: ScanContext) async -> DetectorOutput {
        let environment = context.environment
        guard await environment.hasDeveloperTools() else { return DetectorOutput() }
        var output = DetectorOutput()
        do {
            async let deviceData = environment.runner.output(
                environment.tools.xcrun, ["simctl", "list", "devices", "-j"])
            async let runtimeData = environment.runner.output(
                environment.tools.xcrun, ["simctl", "runtime", "list", "-j"])
            let devices = try JSONDecoder().decode(DeviceList.self, from: await deviceData)
            let runtimes = try JSONDecoder().decode([String: Runtime].self, from: await runtimeData)
            output.findings += Self.simulators(devices, runtimes: runtimes)
            output.findings += Self.runtimes(runtimes, devices: devices)
        } catch {
            output.issues.append(ScanIssue(.simulators, .failed(describe(error))))
        }
        output.findings += simulatorSets(context)
        output.findings += caches(context)
        return output
    }

    struct DeviceList: Decodable {
        let devices: [String: [Device]]
    }

    struct Device: Decodable {
        let udid: String
        let name: String
        let state: String?
        let isAvailable: Bool?
        let dataPath: String?
        let lastUsedAt: String?
        /// Data and state of the simulator lie in the folder above its data folder.
        var folder: String? { dataPath?.parentPath }
        var isShutDown: Bool { state == nil || state == "Shutdown" }
    }

    struct Runtime: Decodable {
        let identifier: String
        let runtimeIdentifier: String?
        let version: String?
        let build: String?
        let deletable: Bool?
        let sizeBytes: Int64?
        let lastUsedAt: String?
    }

    /// `com.apple.CoreSimulator.SimRuntime.iOS-27-0` is iOS 27.0.
    static func systemName(_ runtimeIdentifier: String) -> String {
        let name = runtimeIdentifier.split(separator: ".").last.map(String.init) ?? runtimeIdentifier
        let parts = name.split(separator: "-")
        guard parts.count > 1 else { return name }
        return "\(parts[0]) \(parts.dropFirst().joined(separator: "."))"
    }

    static func date(_ text: String?) -> Date? {
        text.flatMap { try? Date($0, strategy: .iso8601) }
    }

    static func simulators(_ list: DeviceList, runtimes: [String: Runtime]) -> [Finding] {
        list.devices.sorted { $0.key < $1.key }.flatMap { runtime, devices in
            devices.compactMap { device in
                guard let folder = device.folder, folder.lastComponent == device.udid else { return nil }
                let isUnavailable = device.isAvailable == false
                return Finding(
                    id: "simulator:\(device.udid)", kind: .simulator, title: device.name, location: folder,
                    risk: isUnavailable ? .safe : .review,
                    reasons: [.systemVersion(systemName(runtime)), isUnavailable ? .runtimeMissing : .containsSimulatorData],
                    blocker: device.isShutDown ? nil : .running, lastUsed: date(device.lastUsedAt),
                    removal: .tool(.deleteSimulator(udid: device.udid)), usesContentDate: false)
            }
        }
    }

    static func runtimes(_ runtimes: [String: Runtime], devices: DeviceList) -> [Finding] {
        runtimes.values.sorted { $0.identifier < $1.identifier }.compactMap { runtime in
            guard runtime.deletable == true, let size = runtime.sizeBytes else { return nil }
            let users = runtime.runtimeIdentifier.flatMap { devices.devices[$0] } ?? []
            let system = runtime.runtimeIdentifier.map(systemName) ?? runtime.version ?? runtime.identifier
            // Several builds of one version share an identifier; then the simulators stay usable.
            let isLastBuild = runtimes.values.filter { $0.runtimeIdentifier == runtime.runtimeIdentifier }.count == 1
            var reasons: [Reason] = [.downloadedAgain]
            if isLastBuild && !users.isEmpty { reasons.append(.simulatorsBecomeUnavailable(count: users.count)) }
            return Finding(
                id: "runtime:\(runtime.identifier)", kind: .simulatorRuntime,
                title: [system, runtime.build.map { "(\($0))" }].compactMap(\.self).joined(separator: " "),
                location: "simctl", risk: .review, reasons: reasons,
                blocker: users.contains { !$0.isShutDown } ? .running : nil, lastUsed: date(runtime.lastUsedAt),
                size: .exact(size), removal: .tool(.deleteRuntime(identifier: runtime.identifier)),
                usesContentDate: false)
        }
    }

    private func simulatorSets(_ context: ScanContext) -> [Finding] {
        let root = "\(context.library)/Developer"
        return ["XCTestDevices", "XCPGDevices"].compactMap { name in
            let path = root.appending(component: name)
            guard !Files.subfolders(of: path).isEmpty else { return nil }
            return Finding(
                id: "path:\(path)", kind: .simulatorTestSet, title: name, location: path, risk: .safe,
                reasons: [.leftoverTestSimulators], removal: .tool(.deleteSimulatorSet(path: path)))
        }
    }

    private func caches(_ context: ScanContext) -> [Finding] {
        guard let root = Files.resolved("\(context.library)/Developer/CoreSimulator") else { return [] }
        return [Finding(
            kind: .simulatorCache, title: "CoreSimulator Caches", path: root.appending(component: "Caches"),
            root: root, risk: .safe, reasons: [.regenerated])].compactMap(\.self)
    }
}
