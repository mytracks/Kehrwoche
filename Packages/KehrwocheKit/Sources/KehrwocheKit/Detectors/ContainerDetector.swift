import Foundation

struct PodmanDetector: Detector {
    func detect(_ context: ScanContext) async -> DetectorOutput {
        guard let podman = context.environment.tools.podman else { return DetectorOutput() }
        let runner = context.environment.runner
        func json<T: Decodable>(_ type: T.Type, _ arguments: [String]) async throws -> T {
            let data = try await runner.output(podman, arguments)
            // Podman prints nothing or `null` for some empty lists.
            return try JSONDecoder().decode(type, from: data.isEmpty ? Data("[]".utf8) : data)
        }
        do {
            let connections = try await json([Connection]?.self, ["system", "connection", "list", "--format", "json"])
            guard let connection = connections?.first(where: { $0.isDefault == true }) else {
                return DetectorOutput(issues: [ScanIssue(.podman, .notRunning)])
            }
            guard connection.isLocal else { return DetectorOutput(issues: [ScanIssue(.podman, .remoteEngine)]) }
            let machines = try await json([Machine]?.self, ["machine", "list", "--format", "json"]) ?? []
            guard let machine = machines.first(where: { connection.belongs(to: $0.name) }), machine.running == true
            else { return DetectorOutput(issues: [ScanIssue(.podman, .notRunning)]) }

            let images = try await json([Image]?.self, ["images", "--format", "json"]) ?? []
            let usage = try await json([Usage]?.self, ["system", "df", "--format", "json"]) ?? []
            let containers = try await json(
                [Container]?.self, ["ps", "--all", "--size", "--format", "json"]) ?? []
            let volumes = try await json(
                [Volume]?.self, ["volume", "ls", "--filter", "dangling=true", "--format", "json"]) ?? []
            let details = String(
                decoding: try await runner.output(podman, ["system", "df", "--verbose"]), as: UTF8.self)

            var findings = Self.images(images, reclaimable: usage.first { $0.type == "Images" }?.reclaimable)
            findings += Self.containers(containers)
            findings += Self.volumes(volumes, sizes: Self.volumeSizes(details))
            findings += await machineDisk(machine.name, podman: podman, context: context)
            return DetectorOutput(findings: findings)
        } catch {
            return DetectorOutput(issues: [ScanIssue(.podman, .failed(describe(error)))])
        }
    }

    struct Connection: Decodable {
        let name: String
        let uri: String?
        let isDefault: Bool?

        enum CodingKeys: String, CodingKey { case name = "Name", uri = "URI", isDefault = "Default" }

        var isLocal: Bool {
            guard let uri, let components = URLComponents(string: uri) else { return false }
            return components.scheme == "unix" || ["127.0.0.1", "localhost", "::1", "[::1]"].contains(components.host)
        }

        func belongs(to machine: String) -> Bool { name == machine || name == "\(machine)-root" }
    }

    struct Machine: Decodable {
        let name: String
        let running: Bool?
        enum CodingKeys: String, CodingKey { case name = "Name", running = "Running" }
    }

    struct Image: Decodable {
        let id: String
        let names: [String]?
        let size: Int64?
        let created: Int64?
        let containers: Int?
        enum CodingKeys: String, CodingKey {
            case id = "Id", names = "Names", size = "Size", created = "Created", containers = "Containers"
        }
    }

    struct Usage: Decodable {
        let type: String
        let reclaimable: Int64?
        enum CodingKeys: String, CodingKey { case type = "Type", reclaimable = "RawReclaimable" }
    }

    struct Container: Decodable {
        struct Size: Decodable { let rwSize: Int64? }
        let id: String
        let names: [String]?
        let image: String?
        let state: String?
        let exitedAt: Int64?
        let size: Size?
        enum CodingKeys: String, CodingKey {
            case id = "Id", names = "Names", image = "Image", state = "State", exitedAt = "ExitedAt", size = "Size"
        }
    }

    struct Volume: Decodable {
        let name: String
        enum CodingKeys: String, CodingKey { case name = "Name" }
    }

    static func images(_ images: [Image], reclaimable: Int64?) -> [Finding] {
        let pool = reclaimable.map { SizePool(id: "podman-images", cap: $0) }
        let unused = images.filter { ($0.containers ?? 0) == 0 }
        let untagged = unused.filter { ($0.names ?? []).isEmpty }
        var findings = unused.filter { !($0.names ?? []).isEmpty }.map { image in
            let names = image.names ?? []
            return ContainerFindings.image(
                engine: .podman, id: image.id, names: names, size: image.size ?? 0, pool: pool,
                created: image.created.map { Date(timeIntervalSince1970: TimeInterval($0)) },
                isLocal: names.allSatisfy { $0.hasPrefix("localhost/") })
        }
        if !untagged.isEmpty {
            findings.append(ContainerFindings.untaggedImages(
                engine: .podman, ids: untagged.map(\.id), size: untagged.reduce(0) { $0 + ($1.size ?? 0) }, pool: pool,
                newest: untagged.compactMap(\.created).max().map { Date(timeIntervalSince1970: TimeInterval($0)) }))
        }
        return findings
    }

    static func containers(_ containers: [Container]) -> [Finding] {
        containers.filter { ["exited", "created", "dead"].contains($0.state?.lowercased() ?? "") }.map {
            ContainerFindings.container(
                engine: .podman, id: $0.id, name: $0.names?.first ?? String($0.id.prefix(12)), image: $0.image ?? "",
                size: $0.size?.rwSize ?? 0,
                stopped: $0.exitedAt.flatMap { $0 > 0 ? Date(timeIntervalSince1970: TimeInterval($0)) : nil })
        }
    }

    static func volumes(_ volumes: [Volume], sizes: [String: Int64]) -> [Finding] {
        volumes.map { ContainerFindings.volume(engine: .podman, name: $0.name, size: sizes[$0.name]) }
    }

    /// Sizes of volumes are available only as a table with the columns name, links and size.
    static func volumeSizes(_ text: String) -> [String: Int64] {
        guard let start = text.range(of: "VOLUME NAME") else { return [:] }
        var sizes: [String: Int64] = [:]
        for line in text[start.upperBound...].split(separator: "\n").dropFirst() {
            let columns = line.split(separator: " ", omittingEmptySubsequences: true)
            guard columns.count == 3, let size = ByteSize.parse(String(columns[2])) else { continue }
            sizes[String(columns[0])] = size
        }
        return sizes
    }

    private func machineDisk(_ machine: String, podman: String, context: ScanContext) async -> [Finding] {
        let root = "\(context.home)/.local/share/containers/podman/machine"
        let disks = Files.subfolders(of: root).flatMap { provider in
            Files.names(in: "\(root)/\(provider)")
                .filter { $0.hasPrefix("\(machine)-") && $0.hasSuffix(".raw") }
                .map { "\(root)/\(provider)/\($0)" }
        }
        let runner = context.environment.runner
        guard disks.count == 1, let status = FileStatus(path: disks[0]),
              let discard = try? await runner.output(
                podman, ["machine", "ssh", machine, "lsblk", "-bdno", "DISC-MAX"], timeout: 20),
              String(decoding: discard, as: UTF8.self).split(separator: "\n")
                .contains(where: { (Int64($0.trimmingCharacters(in: .whitespaces)) ?? 0) > 0 }),
              let usage = try? await runner.output(
                podman, ["machine", "ssh", machine, "df", "-B1", "--output=used", "/var"], timeout: 20),
              let used = String(decoding: usage, as: UTF8.self).split(separator: "\n").last
                .flatMap({ Int64($0.trimmingCharacters(in: .whitespaces)) })
        else { return [] }
        // Some overhead of the file system always remains.
        let unused = status.allocatedBytes - used
        guard unused >= 1_000_000_000 else { return [] }
        return [Finding(
            id: "machine:\(machine)", kind: .machineDisk, title: machine, location: ContainerEngine.podman.displayName,
            risk: .safe, reasons: [.unusedSpaceInDiskImage(allocated: status.allocatedBytes, used: used)],
            size: .upTo(unused, pool: nil), removal: .tool(.trimMachineDisk(machine: machine)), usesContentDate: false)]
    }
}

struct DockerDetector: Detector {
    func detect(_ context: ScanContext) async -> DetectorOutput {
        guard let docker = context.environment.tools.docker else { return DetectorOutput() }
        let runner = context.environment.runner
        func text(_ arguments: [String]) async throws -> String {
            String(decoding: try await runner.output(docker, arguments), as: UTF8.self)
        }
        do {
            let host = try await text(["context", "inspect", "--format", "{{.Endpoints.docker.Host}}"])
            guard host.hasPrefix("unix://") else { return DetectorOutput(issues: [ScanIssue(.docker, .remoteEngine)]) }
            guard (try? await text(["info", "--format", "{{.ServerVersion}}"])) != nil else {
                return DetectorOutput(issues: [ScanIssue(.docker, .notRunning)])
            }
            let details = try JSONDecoder().decode(
                Details.self, from: Data(try await text(["system", "df", "--verbose", "--format", "{{json .}}"]).utf8))
            let summary = try await text(["system", "df", "--format", "{{json .}}"])
                .split(separator: "\n").map { try JSONDecoder().decode(Usage.self, from: Data($0.utf8)) }
            return DetectorOutput(findings: Self.findings(details, summary: summary))
        } catch {
            return DetectorOutput(issues: [ScanIssue(.docker, .failed(describe(error)))])
        }
    }

    struct Usage: Decodable {
        let type: String
        let reclaimable: String?
        enum CodingKeys: String, CodingKey { case type = "Type", reclaimable = "Reclaimable" }
        var bytes: Int64? { reclaimable?.split(separator: " ").first.flatMap { ByteSize.parse(String($0)) } }
    }

    struct Details: Decodable {
        struct Image: Decodable {
            let ID: String
            let Repository: String?
            let Tag: String?
            let Digest: String?
            let Size: String?
            let CreatedAt: String?
            let Containers: String?
        }
        struct Container: Decodable {
            let ID: String
            let Names: String?
            let Image: String?
            let State: String?
            let Size: String?
        }
        struct Volume: Decodable {
            let Name: String
            let Links: String?
            let Size: String?
        }
        let Images: [Image]?
        let Containers: [Container]?
        let Volumes: [Volume]?
    }

    static func date(_ text: String?) -> Date? {
        // 2026-12-22 18:47:27 +0100 CET
        guard let text, text.count >= 25 else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        return formatter.date(from: String(text.prefix(25)))
    }

    static func findings(_ details: Details, summary: [Usage]) -> [Finding] {
        let reclaimable = summary.first { $0.type == "Images" }?.bytes
        let pool = reclaimable.map { SizePool(id: "docker-images", cap: $0) }
        // "N/A" means unknown; an image is unused only if Docker says so.
        let unused = (details.Images ?? []).filter { $0.Containers == "0" }
        func isUntagged(_ image: Details.Image) -> Bool { image.Repository ?? "<none>" == "<none>" || image.Tag == "<none>" }

        // One image with several tags is reported once per tag.
        let used = Set((details.Images ?? []).filter { $0.Containers != "0" }.map(\.ID))
        var findings = Dictionary(grouping: unused.filter { !isUntagged($0) && !used.contains($0.ID) }, by: \.ID)
            .sorted { $0.key < $1.key }.map { id, images in
                ContainerFindings.image(
                    engine: .docker, id: id, names: images.map { "\($0.Repository ?? ""):\($0.Tag ?? "")" },
                    size: images[0].Size.flatMap(ByteSize.parse) ?? 0, pool: pool, created: date(images[0].CreatedAt),
                    isLocal: images.allSatisfy { $0.Digest == nil || $0.Digest == "<none>" })
            }
        let untagged = unused.filter { isUntagged($0) && $0.Repository ?? "<none>" == "<none>" }
        if !untagged.isEmpty {
            findings.append(ContainerFindings.untaggedImages(
                engine: .docker, ids: untagged.map(\.ID),
                size: untagged.reduce(0) { $0 + ($1.Size.flatMap(ByteSize.parse) ?? 0) }, pool: pool,
                newest: untagged.compactMap { date($0.CreatedAt) }.max()))
        }
        findings += (details.Containers ?? [])
            .filter { ["exited", "created", "dead"].contains($0.State?.lowercased() ?? "") }
            .map {
                ContainerFindings.container(
                    engine: .docker, id: $0.ID, name: $0.Names ?? $0.ID, image: $0.Image ?? "",
                    size: $0.Size.flatMap { ByteSize.parse(String($0.prefix { $0 != " " })) } ?? 0, stopped: nil)
            }
        findings += (details.Volumes ?? []).filter { $0.Links == "0" }
            .map { ContainerFindings.volume(engine: .docker, name: $0.Name, size: $0.Size.flatMap(ByteSize.parse)) }
        if let cache = summary.first(where: { $0.type == "Build Cache" })?.bytes, cache > 0 {
            findings.append(Finding(
                id: "docker:buildcache", kind: .containerBuildCache, title: "Docker Build Cache", location: "Docker",
                risk: .safe, reasons: [.regenerated], size: .upTo(cache, pool: nil),
                removal: .tool(.pruneBuildCache(.docker)), usesContentDate: false))
        }
        return findings
    }
}

enum ContainerFindings {
    static func image(
        engine: ContainerEngine, id: String, names: [String], size: Int64, pool: SizePool?, created: Date?, isLocal: Bool
    ) -> Finding {
        Finding(
            id: "\(engine.rawValue):image:\(id)", kind: .image, title: names.joined(separator: ", "),
            location: engine.displayName, risk: .review,
            reasons: [.unusedByContainers, isLocal ? .builtLocally : .downloadedAgain], lastUsed: created,
            size: .upTo(size, pool: pool),
            // The engines refuse to remove an image with several names by its identifier.
            removal: .tool(.removeImages(engine, references: names.count > 1 ? names : [id])), usesContentDate: false)
    }

    static func untaggedImages(
        engine: ContainerEngine, ids: [String], size: Int64, pool: SizePool?, newest: Date?
    ) -> Finding {
        Finding(
            id: "\(engine.rawValue):untagged", kind: .untaggedImages, title: engine.displayName,
            location: engine.displayName, risk: .safe, reasons: [.imageCount(ids.count), .unusedByContainers],
            lastUsed: newest, size: .upTo(size, pool: pool),
            removal: .tool(.removeImages(engine, references: ids)), usesContentDate: false)
    }

    static func container(
        engine: ContainerEngine, id: String, name: String, image: String, size: Int64, stopped: Date?
    ) -> Finding {
        Finding(
            id: "\(engine.rawValue):container:\(id)", kind: .container, title: name, location: engine.displayName,
            risk: .review, reasons: [.containerStopped(image: image)], lastUsed: stopped, size: .exact(size),
            // Even a tiny container matters, because it keeps its image in use.
            removal: .tool(.removeContainer(engine, id: id)), usesContentDate: false, minimumSize: 0)
    }

    static func volume(engine: ContainerEngine, name: String, size: Int64?) -> Finding {
        Finding(
            id: "\(engine.rawValue):volume:\(name)", kind: .containerVolume, title: name, location: engine.displayName,
            risk: .caution, reasons: [.unusedByContainers, .volumeHoldsData], size: .exact(size ?? 0),
            removal: .tool(.removeVolume(engine, name: name)), usesContentDate: false)
    }
}

enum ByteSize {
    /// Parses sizes as printed by Podman and Docker, for example `4.18GB`, `9.588kB` or `0B`.
    static func parse(_ text: String) -> Int64? {
        guard let match = text.wholeMatch(of: /([0-9]+(?:\.[0-9]+)?(?:e\+[0-9]+)?)\s*([kKMGT]?)(i?)B/),
              let value = Double(match.1)
        else { return nil }
        let exponents: [String: Double] = ["": 0, "k": 1, "K": 1, "M": 2, "G": 3, "T": 4]
        let base: Double = match.3.isEmpty ? 1000 : 1024
        return Int64((value * pow(base, exponents[String(match.2)] ?? 0)).rounded())
    }
}
