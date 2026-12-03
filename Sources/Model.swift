import Foundation

/// 항목을 멈추는 방법
enum StopMethod {
    /// 시작 시각으로 종료 직전에 같은 프로세스인지 확인한다 (PID 재사용 방지)
    case signal(pid: pid_t, startTime: UInt64)  // SIGINT(그룹)/SIGTERM → SIGKILL
    case brewService(name: String)             // brew services stop
    case container(id: String, cli: String)    // docker/podman stop
    case none                                  // 멈출 수 없음 (Docker Desktop 백엔드 등)
}

enum ItemKind {
    case process, brewService, container, tunnel
}

/// 메뉴의 한 줄 = 포트 하나 (포트 없는 컨테이너는 port == nil)
struct PortItem {
    var port: Int?
    var name: String
    var detail: String
    var kind: ItemKind
    var stop: StopMethod

    /// Finder/에디터로 열 폴더
    var folder: String?
    /// 같은 값끼리 하나의 프로젝트로 묶는다 (git 루트, cwd, compose working_dir)
    var groupKey: String?
    /// compose 프로젝트 이름. 있으면 항상 그룹으로 표시
    var composeProject: String?
    /// 그룹 안에 들어갔을 때 괄호 안에 보여줄 문구 (예: apps/web)
    var detailInGroup: String?
    /// 컨테이너 런타임 이름 (Docker, OrbStack, Colima, Podman ...)
    var runtime: String?

    var bindAddresses: [String] = []
    var isHTTP = true
    var publicURL: String?
    var uptime: Int?          // 초
    var memoryKB: Int?
    var isOrphan = false
    var tooltipLines: [String] = []

    /// 비정상 종료 감지용 식별자
    var identity: String
    /// 알림 등에서 쓰는 짧은 이름: "3000 vite (my-app)"
    var label: String { "\(port.map { "\($0) " } ?? "")\(name) (\(detail))" }

    var isExposed: Bool {
        bindAddresses.contains { ["*", "0.0.0.0", "[::]", "::", ""].contains($0) }
    }
    var exposedAddress: String? { bindAddresses.first { ["*", "0.0.0.0", "[::]", "::", ""].contains($0) } }
}

/// 메뉴 최상위 한 줄: 단일 항목 또는 프로젝트 묶음
enum MenuEntry {
    case single(PortItem)
    case group(name: String, detail: String, folder: String?, items: [PortItem])

    var sortPort: Int {
        switch self {
        case .single(let item): return item.port ?? Int.max
        case .group(_, _, _, let items): return items.compactMap { $0.port }.min() ?? Int.max
        }
    }
}

enum Grouping {
    /// groupKey가 같은 항목이 2개 이상이거나 compose 프로젝트면 묶는다.
    static func build(_ items: [PortItem]) -> [MenuEntry] {
        var buckets: [String: [PortItem]] = [:]
        var singles: [PortItem] = []
        for item in items {
            if let key = item.groupKey { buckets[key, default: []].append(item) } else { singles.append(item) }
        }
        var entries: [MenuEntry] = singles.map { .single($0) }
        for (key, bucket) in buckets {
            let compose = bucket.compactMap { $0.composeProject }.first
            if bucket.count < 2 && compose == nil {
                entries.append(.single(bucket[0]))
                continue
            }
            let name = compose ?? (key as NSString).lastPathComponent
            // 컨테이너만 있으면 런타임 이름(Docker, OrbStack...), 섞여 있으면 "서버 N개"
            let detail = bucket.allSatisfy { $0.kind == .container }
                ? (bucket.compactMap { $0.runtime }.first ?? "Docker")
                : L.serverCount(bucket.count)
            let folder = key.hasPrefix("/") ? key : bucket.compactMap { $0.folder }.first
            let sorted = bucket.sorted { ($0.port ?? Int.max, $0.name) < ($1.port ?? Int.max, $1.name) }
            entries.append(.group(name: name, detail: detail, folder: folder, items: sorted))
        }
        return entries.sorted {
            $0.sortPort != $1.sortPort ? $0.sortPort < $1.sortPort : title($0) < title($1)
        }
    }

    private static func title(_ entry: MenuEntry) -> String {
        switch entry {
        case .single(let item): return item.name
        case .group(let name, _, _, _): return name
        }
    }
}
