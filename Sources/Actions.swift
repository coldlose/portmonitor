import AppKit
import Darwin

enum Actions {
    // MARK: 멈추기

    static let brewCLI: String? = findExecutable(["/opt/homebrew/bin/brew", "/usr/local/bin/brew"])

    /// 여러 항목을 동시에 멈추고 모두 끝나면 completion (메인 스레드)
    static func stop(_ items: [PortItem], timeout: TimeInterval, completion: @escaping () -> Void) {
        let group = DispatchGroup()
        var seen = Set<String>()
        for item in items {
            let key: String
            switch item.stop {
            case .signal(let pid): key = "pid:\(pid)"
            case .brewService(let name): key = "brew:\(name)"
            case .container(let id, _): key = "ctr:\(id)"
            case .none: continue
            }
            guard seen.insert(key).inserted else { continue }  // 포트가 여러 개인 같은 프로세스
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                perform(item.stop, timeout: timeout)
                group.leave()
            }
        }
        group.notify(queue: .main, execute: completion)
    }

    private static func perform(_ method: StopMethod, timeout: TimeInterval) {
        switch method {
        case .signal(let pid):
            terminate(pid, timeout: timeout)
        case .brewService(let name):
            if let brew = brewCLI { run(brew, ["services", "stop", name], timeout: 30) }
        case .container(let id, let cli):
            run(cli, ["stop", id], timeout: 30)
        case .none:
            break
        }
    }

    /// SIGTERM 후 timeout 안에 안 죽으면 SIGKILL
    static func terminate(_ pid: pid_t, timeout: TimeInterval) {
        kill(pid, SIGTERM)
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline && kill(pid, 0) == 0 {
            usleep(100_000)
        }
        if kill(pid, 0) == 0 {
            kill(pid, SIGKILL)
            usleep(200_000)
        }
    }

    // MARK: 열기 / 복사

    static func localURL(_ port: Int) -> String { "http://localhost:\(port)" }

    static func openInBrowser(_ port: Int) {
        if let url = URL(string: localURL(port)) { NSWorkspace.shared.open(url) }
    }

    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    static func revealInFinder(_ path: String) {
        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: path)
    }

    static func open(_ path: String, with appURL: URL) {
        NSWorkspace.shared.open([URL(fileURLWithPath: path)], withApplicationAt: appURL,
                                configuration: NSWorkspace.OpenConfiguration())
    }
}

// MARK: - 에디터

enum Editors {
    /// (표시 이름, 번들 ID). 앞에 있을수록 자동 감지 우선순위가 높다.
    private static let known: [(String, String)] = [
        ("Cursor", "com.todesktop.230313mzl4w4u92"),
        ("VS Code", "com.microsoft.VSCode"),
        ("Windsurf", "com.exafunction.windsurf"),
        ("Zed", "dev.zed.Zed"),
        ("VSCodium", "com.vscodium"),
        ("VS Code Insiders", "com.microsoft.VSCodeInsiders"),
        ("Sublime Text", "com.sublimetext.4"),
        ("Nova", "com.panic.Nova"),
    ]

    private static var cache: (key: String?, value: (name: String, url: URL)?)?

    /// 설정의 editor 이름(앱 이름) 또는 설치된 에디터 자동 감지
    static func preferred(configured: String?) -> (name: String, url: URL)? {
        if let cache = cache, cache.key == configured { return cache.value }
        var found: (String, URL)?
        if let configured = configured, !configured.isEmpty {
            let candidates = ["/Applications", homeDirectory + "/Applications"].map { "\($0)/\(configured).app" }
            if let path = candidates.first(where: { FileManager.default.fileExists(atPath: $0) }) {
                found = (configured, URL(fileURLWithPath: path))
            } else if let match = known.first(where: { $0.0.caseInsensitiveCompare(configured) == .orderedSame }),
                      let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: match.1) {
                found = (match.0, url)
            }
        }
        if found == nil {
            for (name, bundleID) in known {
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                    found = (name, url)
                    break
                }
            }
        }
        cache = (configured, found)
        return found
    }
}

// MARK: - 네트워크

enum Network {
    /// 같은 Wi-Fi/LAN의 다른 기기가 접속할 수 있는 이 Mac의 IPv4 주소 (en0 우선)
    static func lanIPv4() -> String? {
        var addresses: [(interface: String, ip: String)] = []
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else { return nil }
        defer { freeifaddrs(pointer) }
        for entry in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let flags = Int32(entry.pointee.ifa_flags)
            guard let addr = entry.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET),
                  flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0 else { continue }
            let interface = String(cString: entry.pointee.ifa_name)
            guard interface.hasPrefix("en") else { continue }   // utun(VPN), bridge 등 제외
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                addresses.append((interface, String(cString: host)))
            }
        }
        return (addresses.first { $0.interface == "en0" } ?? addresses.first)?.ip
    }
}
