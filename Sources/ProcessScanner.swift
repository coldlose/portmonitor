import Foundation
import Darwin

/// lsof로 LISTEN 중인 TCP 소켓을 찾아 개발 프로세스만 PortItem으로 만든다.
enum ProcessScanner {
    struct Result {
        var items: [PortItem] = []
        /// Docker Desktop 백엔드(com.docker.*)가 연 포트. 컨테이너 정보를 못 얻었을 때만 표시.
        var dockerBackendItems: [PortItem] = []
        /// 터널이 공개 중인 로컬 포트 → 공개 URL (ngrok, cloudflared)
        var publicURLs: [Int: String] = [:]
    }

    private struct ProcInfo {
        var ppid: pid_t = 0
        var uptime: Int?
        var memoryKB: Int?
        var args = ""
    }

    static func scan(config: Config) -> Result {
        // 1. LISTEN 소켓: pid → (명령, 포트 → 바인드 주소들)
        let lsof = run("/usr/sbin/lsof", ["+c", "0", "-iTCP", "-sTCP:LISTEN", "-n", "-P", "-F", "pcn"]).output
        var commands: [pid_t: String] = [:]
        var listeners: [pid_t: [Int: Set<String>]] = [:]
        var currentPid: pid_t = 0
        for line in lsof.split(separator: "\n") {
            guard let tag = line.first else { continue }
            let value = String(line.dropFirst())
            switch tag {
            case "p": currentPid = pid_t(value) ?? 0
            case "c": commands[currentPid] = value
            case "n":
                // *:3000, 127.0.0.1:3000, [::1]:3000
                if let colon = value.lastIndex(of: ":"), let port = Int(value[value.index(after: colon)...]) {
                    listeners[currentPid, default: [:]][port, default: []].insert(String(value[..<colon]))
                }
            default: break
            }
        }

        // 2. 필터
        let include = Set(config.includeProcesses.map { $0.lowercased() })
        let exclude = Set(config.excludeProcesses.map { $0.lowercased() })
        var candidates: [(pid: pid_t, name: String, path: String?)] = []
        for pid in listeners.keys {
            let path = executablePath(of: pid)
            let name = path.map { ($0 as NSString).lastPathComponent } ?? commands[pid] ?? ""
            if isDevProcess(name: name, path: path, include: include, exclude: exclude) {
                candidates.append((pid, name, path))
            }
        }
        var result = Result()
        if candidates.isEmpty { return result }

        // 3. 부가 정보 일괄 조회
        let pidList = candidates.map { String($0.pid) }.joined(separator: ",")
        let infos = parsePS(run("/bin/ps", ["-o", "pid=,ppid=,etime=,rss=,args=", "-p", pidList]).output)
        let cwds = parseCwd(run("/usr/sbin/lsof", ["-a", "-p", pidList, "-d", "cwd", "-F", "pn"]).output)
        let brewServices = brewServicePids()

        // 4. 항목 만들기
        for candidate in candidates {
            let info = infos[candidate.pid] ?? ProcInfo(args: candidate.name)
            let cwd = cwds[candidate.pid]
            let lower = candidate.name.lowercased()
            let ports = listeners[candidate.pid] ?? [:]

            var base = PortItem(port: nil, name: candidate.name, detail: "", kind: .process,
                                stop: .signal(pid: candidate.pid, startTime: ProcessControl.startTime(of: candidate.pid) ?? 0),
                                identity: "")
            base.uptime = info.uptime
            base.memoryKB = info.memoryKB
            base.isOrphan = info.ppid == 1
            base.tooltipLines = ["PID \(candidate.pid)"]
            if let cwd = cwd { base.tooltipLines.append(cwd) }
            base.tooltipLines.append(info.args)

            if lower.hasPrefix("com.docker.") {
                base.name = "docker"
                base.detail = "Docker Desktop"
                base.stop = .none
                base.tooltipLines.append(L.dockerBackendHint)
                for (port, addresses) in ports {
                    var item = base
                    item.port = port
                    item.bindAddresses = Array(addresses)
                    item.identity = "docker-backend:\(port)"
                    result.dockerBackendItems.append(item)
                }
                continue
            }

            var targetPorts: [Int] = []   // 터널이 가리키는 로컬 포트 (ngrok, cloudflared)
            switch lower {
            case "ssh":
                // Colima/Lima가 내부적으로 쓰는 ssh 포워딩은 컨테이너 쪽에서 보여주므로 숨김
                if info.args.contains("lima") { continue }
                base.kind = .tunnel
                base.name = "ssh"
            case "kubectl":
                base.kind = .tunnel
                base.name = "kubectl"
                base.detail = Tunnels.kubectlDetail(info.args)
            case "ngrok":
                base.kind = .tunnel
                base.name = "ngrok"
                var targets: [String] = []
                for port in ports.keys {
                    for (local, url) in Tunnels.ngrokTunnels(apiPort: port) {
                        result.publicURLs[local] = url
                        targets.append("localhost:\(local)")
                        targetPorts.append(local)
                    }
                }
                base.detail = targets.isEmpty ? "inspector" : "→ " + targets.sorted().joined(separator: ", ")
            case "cloudflared":
                base.kind = .tunnel
                base.name = "cloudflared"
                if let local = Tunnels.cloudflaredTarget(info.args) {
                    base.detail = "→ localhost:\(local)"
                    targetPorts.append(local)
                    for port in ports.keys {
                        if let url = Tunnels.cloudflaredQuickTunnelURL(metricsPort: port) {
                            result.publicURLs[local] = url
                        }
                    }
                } else {
                    base.detail = "tunnel"
                }
            default:
                if let service = brewServices[candidate.pid] {
                    base.kind = .brewService
                    base.stop = .brewService(name: service)
                    base.name = toolName(in: info.args) ?? displayName(for: candidate.name)
                    base.detail = service
                    base.tooltipLines.append(L.brewManaged)
                } else {
                    base.name = toolName(in: info.args) ?? displayName(for: candidate.name)
                    let folder = projectFolder(cwd: cwd, args: info.args)
                    base.folder = folder
                    base.detail = folder.map { ($0 as NSString).lastPathComponent } ?? summary(of: info.args)
                    if let folder = folder {
                        let root = Projects.gitRoot(of: folder) ?? folder
                        base.groupKey = root
                        if folder != root, folder.hasPrefix(root + "/") {
                            base.detailInGroup = String(folder.dropFirst(root.count + 1))
                        }
                    }
                }
            }
            if Defaults.nonHTTPNames.contains(lower) || base.kind == .brewService && Defaults.nonHTTPNames.contains(base.name) {
                base.isHTTP = false
            }

            for (port, addresses) in ports {
                var item = base
                item.port = port
                item.bindAddresses = Array(addresses)
                item.identity = "pid:\(candidate.pid):\(port)"
                if lower == "ssh" {
                    let (detail, remotePort) = Tunnels.sshDetail(info.args, localPort: port)
                    item.detail = detail
                    item.isHTTP = remotePort.map { !Defaults.nonHTTPPorts.contains($0) } ?? false
                }
                if Defaults.nonHTTPPorts.contains(port) { item.isHTTP = false }
                if lower == "cloudflared" { item.isHTTP = false }  // 메트릭 포트
                if !targetPorts.isEmpty, let url = targetPorts.compactMap({ result.publicURLs[$0] }).first {
                    item.publicURL = url
                }
                result.items.append(item)
            }
        }
        return result
    }

    // MARK: 필터

    static func isDevProcess(name: String, path: String?, include: Set<String>, exclude: Set<String>) -> Bool {
        let lower = name.lowercased()
        if Defaults.blockedNames.contains(lower) || exclude.contains(lower) { return false }
        if include.contains(lower) { return true }

        // 앱 번들 안의 실행 파일(Chrome, Orca 등이 내장한 node 포함)은 숨김
        if let path = path, let bundle = innermostAppBundle(in: path),
           !Defaults.allowedAppBundles.contains(bundle.lowercased()) {
            return false
        }
        if Defaults.allowedNames.contains(lower) { return true }
        if Defaults.allowedPrefixes.contains(where: { lower.hasPrefix($0) }) { return true }
        if let path = path, Defaults.allowedPathFragments.contains(where: { path.contains($0) }) { return true }
        return false
    }

    /// "/Applications/Xcode.app/.../Python.app/Contents/MacOS/Python" → "Python.app"
    static func innermostAppBundle(in path: String) -> String? {
        path.split(separator: "/").last(where: { $0.hasSuffix(".app") }).map(String.init)
    }

    static func executablePath(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(cString: buffer)
    }

    // MARK: 파싱

    private static func parsePS(_ output: String) -> [pid_t: ProcInfo] {
        var result: [pid_t: ProcInfo] = [:]
        for line in output.split(separator: "\n") {
            // pid ppid etime rss args...
            let fields = line.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true)
            guard fields.count >= 4, let pid = pid_t(fields[0]) else { continue }
            var info = ProcInfo()
            info.ppid = pid_t(fields[1]) ?? 0
            info.uptime = parseElapsed(String(fields[2]))
            info.memoryKB = Int(fields[3])
            info.args = fields.count == 5 ? String(fields[4]) : ""
            result[pid] = info
        }
        return result
    }

    /// ps etime: "[[dd-]hh:]mm:ss" → 초
    static func parseElapsed(_ text: String) -> Int? {
        var days = 0
        var rest = Substring(text)
        if let dash = rest.firstIndex(of: "-") {
            days = Int(rest[..<dash]) ?? 0
            rest = rest[rest.index(after: dash)...]
        }
        let parts = rest.split(separator: ":").compactMap { Int($0) }
        guard !parts.isEmpty else { return nil }
        let seconds = parts.reduce(0) { $0 * 60 + $1 }
        return days * 86400 + seconds
    }

    private static func parseCwd(_ output: String) -> [pid_t: String] {
        var result: [pid_t: String] = [:]
        var currentPid: pid_t = 0
        for line in output.split(separator: "\n") {
            guard let tag = line.first else { continue }
            let value = String(line.dropFirst())
            if tag == "p" { currentPid = pid_t(value) ?? 0 }
            if tag == "n" { result[currentPid] = value }
        }
        return result
    }

    /// launchctl에 homebrew.mxcl.<이름> 으로 등록된 서비스의 PID
    private static func brewServicePids() -> [pid_t: String] {
        var result: [pid_t: String] = [:]
        for line in run("/bin/launchctl", ["list"], timeout: 3).output.split(separator: "\n") {
            let fields = line.split(separator: "\t")
            guard fields.count == 3, let pid = pid_t(fields[0]), fields[2].hasPrefix("homebrew.mxcl.") else { continue }
            result[pid] = String(fields[2].dropFirst("homebrew.mxcl.".count))
        }
        return result
    }

    static func tokens(_ args: String) -> [String] {
        args.split(separator: " ").map(String.init)
    }

    /// 명령줄에서 vite, next, uvicorn 같은 도구 이름 찾기
    static func toolName(in args: String) -> String? {
        let parts = tokens(args)
        for (index, token) in parts.enumerated() {
            if token == "-m", index + 1 < parts.count, let tool = Defaults.toolNames[parts[index + 1]] {
                return tool
            }
            if let tool = Defaults.toolNames[(token as NSString).lastPathComponent] { return tool }
        }
        return nil
    }

    static func displayName(for executable: String) -> String {
        executable.lowercased().hasPrefix("python") ? "python" : executable
    }

    /// 프로젝트 폴더: cwd. cwd가 / 또는 홈이면 명령줄의 스크립트 경로가 있는 폴더.
    static func projectFolder(cwd: String?, args: String) -> String? {
        if let cwd = cwd, cwd != "/", cwd != homeDirectory { return cwd }
        for token in tokens(args).dropFirst() where !token.hasPrefix("-") {
            var path = (token as NSString).expandingTildeInPath
            if !path.hasPrefix("/"), let cwd = cwd {
                path = (cwd as NSString).appendingPathComponent(path)
            }
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else { continue }
            let folder = ((isDirectory.boolValue ? path : (path as NSString).deletingLastPathComponent) as NSString)
                .standardizingPath
            if folder != "/" && folder != homeDirectory { return folder }
        }
        return nil
    }

    /// "/opt/homebrew/bin/redis-server *:6379" → "redis-server *:6379"
    static func summary(of args: String) -> String {
        var parts = tokens(args)
        if let first = parts.first { parts[0] = (first as NSString).lastPathComponent }
        let text = parts.joined(separator: " ")
        return text.count > 40 ? String(text.prefix(39)) + "…" : text
    }
}

enum Projects {
    private static var cache: [String: String?] = [:]

    /// 폴더에서 위로 올라가며 .git이 있는 폴더를 찾는다. (홈 디렉터리 자체는 제외)
    static func gitRoot(of folder: String) -> String? {
        if let cached = cache[folder] { return cached }
        var current = folder
        var found: String?
        while current != "/" && current != homeDirectory && !current.isEmpty {
            if FileManager.default.fileExists(atPath: current + "/.git") { found = current; break }
            current = (current as NSString).deletingLastPathComponent
        }
        cache[folder] = found
        return found
    }
}
