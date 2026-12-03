import Foundation

/// 프로세스·컨테이너·터널 스캔 결과를 하나로 합친다.
enum Scanner {
    static func scanAll(config: Config) -> [PortItem] {
        let processes = ProcessScanner.scan(config: config)
        let containers = Containers.scan()

        var items = processes.items
        // docker CLI가 Podman 소켓을 가리키는 경우 등 중복 컨테이너 제거
        var seen = Set<String>()
        for item in containers.items where seen.insert(item.identity).inserted {
            items.append(item)
        }
        // 컨테이너 정보를 못 얻었을 때만 Docker Desktop 백엔드 포트를 그대로 보여준다
        if !containers.dockerQuerySucceeded {
            items += processes.dockerBackendItems
        }

        // ngrok/cloudflared가 공개 중인 포트에 공개 URL 연결
        for index in items.indices where items[index].kind != .tunnel {
            if let port = items[index].port, let url = processes.publicURLs[port] {
                items[index].publicURL = url
            }
        }

        let hidden = Set(config.hidePorts)
        return items.filter { item in item.port.map { !hidden.contains($0) } ?? true }
    }
}
