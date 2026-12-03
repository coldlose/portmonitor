import Foundation

/// Docker 호환 런타임(Docker Desktop, OrbStack, Colima, Rancher Desktop)과 Podman의 실행 중인 컨테이너
enum Containers {
    struct Result {
        var items: [PortItem] = []
        /// docker CLI 조회가 성공했으면 Docker Desktop 백엔드 포트 항목은 숨긴다
        var dockerQuerySucceeded = false
    }

    static let dockerCLI: String? = findExecutable([
        "/usr/local/bin/docker",
        "/opt/homebrew/bin/docker",
        homeDirectory + "/.docker/bin/docker",
        homeDirectory + "/.orbstack/bin/docker",
        homeDirectory + "/.rd/bin/docker",
        "/Applications/Docker.app/Contents/Resources/bin/docker",
    ])

    static let podmanCLI: String? = findExecutable([
        "/opt/homebrew/bin/podman",
        "/usr/local/bin/podman",
        "/opt/podman/bin/podman",
    ])

    static func scan() -> Result {
        var result = Result()
        if let cli = dockerCLI {
            let (items, ok) = scanDocker(cli: cli)
            result.items += items
            result.dockerQuerySucceeded = ok
        }
        if let cli = podmanCLI {
            result.items += scanPodman(cli: cli)
        }
        return result
    }

    // MARK: Docker 호환

    private static func scanDocker(cli: String) -> ([PortItem], Bool) {
        let format = [
            "{{.ID}}", "{{.Names}}", "{{.Image}}", "{{.Ports}}", "{{.Status}}",
            "{{.Label \"com.docker.compose.project\"}}",
            "{{.Label \"com.docker.compose.service\"}}",
            "{{.Label \"com.docker.compose.project.working_dir\"}}",
        ].joined(separator: "\t")
        let response = run(cli, ["ps", "--format", format], timeout: 3)
        guard response.succeeded else { return ([], false) }
        let runtime = runtimeName(context: run(cli, ["context", "show"], timeout: 2).output)

        var items: [PortItem] = []
        for line in response.output.split(separator: "\n") {
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard f.count >= 8 else { continue }
            items += makeItems(id: f[0], name: f[1], image: f[2], status: f[4],
                               ports: parseDockerPorts(f[3]),
                               project: f[5].nilIfEmpty, service: f[6].nilIfEmpty, workingDir: f[7].nilIfEmpty,
                               runtime: runtime, cli: cli)
        }
        return (items, true)
    }

    /// docker context 이름 → 사람이 읽는 런타임 이름
    static func runtimeName(context: String) -> String {
        let name = context.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if name.contains("orbstack") { return "OrbStack" }
        if name.contains("colima") { return "Colima" }
        if name.contains("rancher") { return "Rancher Desktop" }
        return "Docker"
    }

    /// "0.0.0.0:5432->5432/tcp, [::]:5432->5432/tcp, 127.0.0.1:8787-8788->8787-8788/tcp, 6379/tcp"
    /// → [5432: ["0.0.0.0", "[::]"], 8787: ["127.0.0.1"], 8788: ["127.0.0.1"]]
    static func parseDockerPorts(_ text: String) -> [Int: Set<String>] {
        var ports: [Int: Set<String>] = [:]
        for part in text.components(separatedBy: ", ") {
            guard part.hasSuffix("/tcp"), let arrow = part.range(of: "->") else { continue }
            let host = part[..<arrow.lowerBound]
            guard let colon = host.lastIndex(of: ":") else { continue }
            let address = String(host[..<colon])
            let range = host[host.index(after: colon)...].split(separator: "-").compactMap { Int($0) }
            if range.count == 2, range[0] <= range[1] {
                for port in range[0]...range[1] { ports[port, default: []].insert(address) }
            } else if let single = range.first {
                ports[single, default: []].insert(address)
            }
        }
        return ports
    }

    // MARK: Podman

    private static func scanPodman(cli: String) -> [PortItem] {
        let response = run(cli, ["ps", "--format", "json"], timeout: 3)
        guard response.succeeded,
              let data = response.output.data(using: .utf8),
              let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        var items: [PortItem] = []
        for container in list {
            guard let id = (container["Id"] as? String).map({ String($0.prefix(12)) }) else { continue }
            let name = (container["Names"] as? [String])?.first ?? id
            let labels = container["Labels"] as? [String: String] ?? [:]
            var ports: [Int: Set<String>] = [:]
            for mapping in container["Ports"] as? [[String: Any]] ?? [] {
                guard (mapping["protocol"] as? String ?? "tcp") == "tcp",
                      let hostPort = mapping["host_port"] as? Int, hostPort > 0 else { continue }
                let count = max(1, mapping["range"] as? Int ?? 1)
                let address = mapping["host_ip"] as? String ?? ""
                for port in hostPort..<(hostPort + count) { ports[port, default: []].insert(address) }
            }
            items += makeItems(id: id, name: name, image: container["Image"] as? String ?? "",
                               status: container["Status"] as? String ?? "", ports: ports,
                               project: labels["com.docker.compose.project"],
                               service: labels["com.docker.compose.service"],
                               workingDir: labels["com.docker.compose.project.working_dir"],
                               runtime: "Podman", cli: cli)
        }
        return items
    }

    // MARK: 공통

    private static let nonHTTPImageHints = ["postgres", "redis", "mysql", "mariadb", "mongo", "memcached", "rabbitmq", "kafka", "zookeeper"]

    private static func makeItems(id: String, name: String, image: String, status: String,
                                  ports: [Int: Set<String>], project: String?, service: String?,
                                  workingDir: String?, runtime: String, cli: String) -> [PortItem] {
        var base = PortItem(port: nil, name: service ?? name, detail: image, kind: .container,
                            stop: .container(id: id, cli: cli), identity: "ctr:\(id)")
        base.folder = workingDir
        base.composeProject = project
        base.runtime = runtime
        if let dir = workingDir {
            base.groupKey = Projects.gitRoot(of: dir) ?? dir
        } else if let project = project {
            base.groupKey = "compose:\(project)"
        }
        base.tooltipLines = [L.container("\(name) (\(id))"), image, "\(runtime) · \(status)"]
        let imageLooksNonHTTP = nonHTTPImageHints.contains { image.lowercased().contains($0) }

        if ports.isEmpty {
            base.isHTTP = false
            return [base]
        }
        return ports.keys.sorted().map { port in
            var item = base
            item.port = port
            item.bindAddresses = Array(ports[port] ?? [])
            item.isHTTP = !imageLooksNonHTTP && !Defaults.nonHTTPPorts.contains(port)
            item.identity = "ctr:\(id):\(port)"
            return item
        }
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
