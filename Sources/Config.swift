import Foundation

// MARK: - 기본 필터 (코드 기본값. 사용자는 ~/.config/portmonitor/config.json 으로 확장)

enum Defaults {
    /// 실행 파일 이름이 정확히 일치하면 표시 (소문자 비교)
    static let allowedNames: Set<String> = [
        "node", "nodejs", "deno", "bun",
        "java", "go", "dotnet", "beam.smp", "erl",
        "ruby", "php", "php-fpm", "perl",
        "uvicorn", "gunicorn", "hypercorn", "vite", "next-server",
        "postgres", "redis-server", "mysqld", "mariadbd", "mongod", "memcached",
        "nginx", "httpd", "caddy",
        "ssh", "kubectl", "ngrok", "cloudflared",
    ]

    /// 이 접두사로 시작하면 표시 (python3.12, ruby3.3, com.docker.backend 등)
    static let allowedPrefixes: [String] = ["python", "ruby", "php", "com.docker."]

    /// 실행 파일 경로에 들어 있으면 표시 (go run / cargo run 으로 띄운 바이너리)
    static let allowedPathFragments: [String] = ["/go-build", "/target/debug/", "/target/release/"]

    /// 항상 숨김
    static let blockedNames: Set<String> = [
        "controlcenter", "rapportd", "sharingd", "airplayxpchelper", "identityservicesd",
        "launchd", "mdnsresponder", "remoted", "usereventagent",
    ]

    /// 앱 번들 안의 실행 파일은 숨기되 이 번들은 예외
    static let allowedAppBundles: Set<String> = ["python.app", "docker.app"]

    /// 명령줄에서 찾으면 프로세스명 대신 보여줄 도구 이름
    static let toolNames: [String: String] = [
        "vite": "vite", "next": "next", "next-server": "next", "nuxt": "nuxt", "nuxi": "nuxt",
        "astro": "astro", "remix": "remix", "webpack": "webpack", "webpack-dev-server": "webpack",
        "react-scripts": "react-scripts", "ng": "angular", "nest": "nest", "nodemon": "nodemon",
        "ts-node": "ts-node", "tsx": "tsx", "storybook": "storybook", "expo": "expo",
        "uvicorn": "uvicorn", "gunicorn": "gunicorn", "hypercorn": "hypercorn", "flask": "flask",
        "manage.py": "django", "streamlit": "streamlit", "jupyter": "jupyter",
        "jupyter-lab": "jupyter", "jupyter-notebook": "jupyter", "http.server": "http.server",
        "fastapi": "fastapi", "rails": "rails", "puma": "puma", "jekyll": "jekyll",
    ]

    /// HTTP가 아닌 서비스: '브라우저에서 열기'를 보여주지 않음
    static let nonHTTPNames: Set<String> = [
        "postgres", "redis-server", "mysqld", "mariadbd", "mongod", "memcached", "ssh",
    ]
    static let nonHTTPPorts: Set<Int> = [
        5432, 6379, 6380, 26379, 3306, 27017, 11211, 5672, 9092, 2181, 1433, 1521, 9042,
    ]
}

// MARK: - 사용자 설정 파일

struct Config: Codable, Equatable {
    /// 추가로 표시할 프로세스 이름 (예: ["air", "hugo"])
    var includeProcesses: [String] = []
    /// 숨길 프로세스 이름 (기본 목록보다 우선)
    var excludeProcesses: [String] = []
    /// 숨길 포트
    var hidePorts: [Int] = []
    /// 목록 갱신 주기(초)
    var refreshInterval: Double = 5
    /// SIGTERM 후 SIGKILL까지 기다리는 시간(초)
    var terminateTimeout: Double = 2
    /// 이 시간(시간 단위) 이상 실행 중이면 '잊힌 서버'로 표시
    var staleAfterHours: Double = 24
    /// '...에서 열기'에 쓸 에디터 앱 이름 (예: "Cursor", "Visual Studio Code"). 비우면 자동 감지
    var editor: String? = nil

    enum CodingKeys: String, CodingKey {
        case includeProcesses, excludeProcesses, hidePorts, refreshInterval,
             terminateTimeout, staleAfterHours, editor
    }

    init() {}

    // 일부 키만 적어도 되도록 없는 키는 기본값 사용
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Config()
        includeProcesses = try c.decodeIfPresent([String].self, forKey: .includeProcesses) ?? d.includeProcesses
        excludeProcesses = try c.decodeIfPresent([String].self, forKey: .excludeProcesses) ?? d.excludeProcesses
        hidePorts = try c.decodeIfPresent([Int].self, forKey: .hidePorts) ?? d.hidePorts
        refreshInterval = max(1, try c.decodeIfPresent(Double.self, forKey: .refreshInterval) ?? d.refreshInterval)
        terminateTimeout = max(0.2, try c.decodeIfPresent(Double.self, forKey: .terminateTimeout) ?? d.terminateTimeout)
        staleAfterHours = try c.decodeIfPresent(Double.self, forKey: .staleAfterHours) ?? d.staleAfterHours
        editor = try c.decodeIfPresent(String.self, forKey: .editor)
    }
}

enum ConfigStore {
    static let fileURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/portmonitor/config.json")

    private static var cached = Config()
    private static var cachedModified: Date?

    /// 파일이 바뀌었을 때만 다시 읽는다. 파싱에 실패하면 이전 설정을 유지.
    static func load() -> Config {
        let modified = (try? FileManager.default.attributesOfItem(atPath: fileURL.path))?[.modificationDate] as? Date
        guard modified != cachedModified else { return cached }
        cachedModified = modified
        if modified == nil {
            cached = Config()
        } else if let data = try? Data(contentsOf: fileURL),
                  let config = try? JSONDecoder().decode(Config.self, from: data) {
            cached = config
        } else {
            NSLog("PortMonitor: \(fileURL.path) 파싱 실패, 이전 설정 유지")
        }
        return cached
    }

    /// 설정 파일이 없으면 기본값으로 만든다.
    static func ensureFileExists() {
        guard !FileManager.default.fileExists(atPath: fileURL.path) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        let template = """
        {
          "includeProcesses": [],
          "excludeProcesses": [],
          "hidePorts": [],
          "refreshInterval": 5,
          "terminateTimeout": 2,
          "staleAfterHours": 24,
          "editor": null
        }

        """
        try? template.write(to: fileURL, atomically: true, encoding: .utf8)
    }
}
