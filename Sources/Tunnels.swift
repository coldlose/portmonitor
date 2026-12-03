import Foundation

/// kubectl port-forward, SSH 터널, ngrok, cloudflared 해석
enum Tunnels {
    // MARK: kubectl

    /// "kubectl port-forward -n prod svc/api 8080:80" → "svc/api · prod"
    static func kubectlDetail(_ args: String) -> String {
        let parts = ProcessScanner.tokens(args)
        var namespace: String?
        var context: String?
        var positional: [String] = []
        var index = 1
        while index < parts.count {
            let token = parts[index]
            if token == "-n" || token == "--namespace" {
                namespace = index + 1 < parts.count ? parts[index + 1] : nil
                index += 2
                continue
            }
            if token.hasPrefix("--namespace=") { namespace = String(token.dropFirst("--namespace=".count)) }
            else if token == "--context" { context = index + 1 < parts.count ? parts[index + 1] : nil; index += 2; continue }
            else if token.hasPrefix("--context=") { context = String(token.dropFirst("--context=".count)) }
            else if !token.hasPrefix("-") { positional.append(token) }
            index += 1
        }
        guard let command = positional.first else { return "kubectl" }
        if command == "proxy" { return "proxy" }
        guard command == "port-forward", positional.count >= 2 else { return command }
        var detail = positional[1]
        if let namespace = namespace { detail += " · \(namespace)" }
        if let context = context { detail += " · \(context)" }
        return detail
    }

    // MARK: SSH

    /// ssh 옵션 중 값을 하나 받는 것들
    private static let sshOptionsWithValue: Set<Character> = [
        "B", "b", "c", "D", "E", "e", "F", "I", "i", "J", "L", "l", "m", "O", "o", "P", "p", "Q", "R", "S", "W", "w",
    ]

    /// "ssh -N -L 5432:db.internal:5432 bastion" + 로컬 포트 5432 → ("→ db.internal:5432 via bastion", 5432)
    static func sshDetail(_ args: String, localPort: Int) -> (String, Int?) {
        let parts = ProcessScanner.tokens(args)
        var forwards: [(flag: Character, spec: String)] = []
        var destination: String?
        var index = 1
        while index < parts.count {
            let token = parts[index]
            if token.hasPrefix("-"), token.count >= 2 {
                let flags = Array(token.dropFirst())
                // -L5432:host:5432 처럼 붙여 쓴 경우와 -L 5432:host:5432 처럼 띄운 경우 모두 처리
                for (offset, flag) in flags.enumerated() where sshOptionsWithValue.contains(flag) {
                    let attached = String(flags[(offset + 1)...])
                    let value: String
                    if !attached.isEmpty { value = attached } else {
                        index += 1
                        value = index < parts.count ? parts[index] : ""
                    }
                    if flag == "L" || flag == "D" { forwards.append((flag, value)) }
                    break
                }
            } else if destination == nil {
                destination = token
                break   // 나머지는 원격 명령
            }
            index += 1
        }

        let via = destination.map { " via \($0)" } ?? ""
        for forward in forwards {
            let fields = forward.spec.split(separator: ":").map(String.init)
            if forward.flag == "D" {
                if let port = fields.last.flatMap({ Int($0) }), port == localPort { return ("SOCKS\(via)", nil) }
                continue
            }
            // [bind:]port:host:hostport
            guard fields.count >= 3, let port = Int(fields[fields.count - 3]), port == localPort else { continue }
            let host = fields[fields.count - 2]
            let remotePort = Int(fields[fields.count - 1])
            return ("→ \(host):\(fields[fields.count - 1])\(via)", remotePort)
        }
        return (destination ?? "ssh", nil)
    }

    // MARK: ngrok

    /// ngrok 로컬 API(기본 4040)에서 [로컬 포트: 공개 URL]
    static func ngrokTunnels(apiPort: Int) -> [Int: String] {
        guard let json = fetchLocalJSON("http://127.0.0.1:\(apiPort)/api/tunnels") as? [String: Any],
              let tunnels = json["tunnels"] as? [[String: Any]] else { return [:] }
        var result: [Int: String] = [:]
        for tunnel in tunnels {
            guard let url = tunnel["public_url"] as? String,
                  let config = tunnel["config"] as? [String: Any],
                  let addr = config["addr"] as? String,
                  let port = trailingPort(addr) else { continue }
            // https가 있으면 https 우선
            if result[port] == nil || url.hasPrefix("https") { result[port] = url }
        }
        return result
    }

    // MARK: cloudflared

    /// "cloudflared tunnel --url http://localhost:3000" → 3000
    static func cloudflaredTarget(_ args: String) -> Int? {
        let parts = ProcessScanner.tokens(args)
        for (index, token) in parts.enumerated() {
            if token == "--url", index + 1 < parts.count { return trailingPort(parts[index + 1]) }
            if token.hasPrefix("--url=") { return trailingPort(String(token.dropFirst("--url=".count))) }
        }
        return nil
    }

    /// quick tunnel이면 메트릭 서버의 /quicktunnel 에서 *.trycloudflare.com 주소를 얻는다.
    static func cloudflaredQuickTunnelURL(metricsPort: Int) -> String? {
        guard let json = fetchLocalJSON("http://127.0.0.1:\(metricsPort)/quicktunnel") as? [String: Any],
              let host = json["hostname"] as? String, !host.isEmpty else { return nil }
        return "https://\(host)"
    }

    /// "http://localhost:3000", "localhost:3000", "3000" → 3000
    static func trailingPort(_ text: String) -> Int? {
        var value = text
        if let slash = value.range(of: "://") { value = String(value[slash.upperBound...]) }
        if let path = value.firstIndex(of: "/") { value = String(value[..<path]) }
        if let port = Int(value) { return port }
        if let colon = value.lastIndex(of: ":") { return Int(value[value.index(after: colon)...]) }
        return nil
    }
}
