import Foundation

/// 시스템 언어가 한국어면 한국어, 아니면 영어.
enum L {
    static let isKorean: Bool = (Locale.preferredLanguages.first ?? "en").hasPrefix("ko")

    private static func t(_ ko: String, _ en: String) -> String { isKorean ? ko : en }

    // 메뉴
    static var noServers: String { t("실행 중인 개발 서버 없음", "No dev servers running") }
    static var refresh: String { t("새로고침", "Refresh") }
    static var quit: String { t("종료", "Quit") }
    static var settings: String { t("설정", "Settings") }
    static var launchAtLogin: String { t("로그인 시 실행", "Launch at Login") }
    static var notifyOnExit: String { t("서버 종료 알림", "Notify When a Server Stops") }
    static var openConfig: String { t("설정 파일 열기…", "Open Config File…") }
    static func forgotten(_ count: Int) -> String { t("잊힌 서버 정리 (\(count))", "Clean Up Forgotten Servers (\(count))") }
    static var killAll: String { t("모두 종료", "Kill All") }
    static var stopAll: String { t("전체 중지", "Stop All") }
    static func serverCount(_ count: Int) -> String { t("서버 \(count)개", "\(count) servers") }

    // 항목 동작
    static var openInBrowser: String { t("브라우저에서 열기", "Open in Browser") }
    static func openIn(_ app: String) -> String { t("\(app)에서 열기", "Open in \(app)") }
    static var copyURL: String { t("URL 복사", "Copy URL") }
    static func copyLANURL(_ url: String) -> String { t("LAN URL 복사 (\(url))", "Copy LAN URL (\(url))") }
    static func copyPublicURL(_ url: String) -> String { t("공개 URL 복사 (\(url))", "Copy Public URL (\(url))") }
    static var showInFinder: String { t("Finder에서 보기", "Show in Finder") }
    static var killProcess: String { t("프로세스 종료", "Kill Process") }
    static var stopContainer: String { t("컨테이너 중지", "Stop Container") }
    static var stopBrewService: String { t("서비스 중지 (brew services)", "Stop Service (brew services)") }
    static var closeTunnel: String { t("터널 닫기", "Close Tunnel") }
    static func killPrefix(_ label: String) -> String { t("종료: \(label)", "Kill: \(label)") }
    static func stopPrefix(_ label: String) -> String { t("중지: \(label)", "Stop: \(label)") }
    static func stopAllPrefix(_ label: String) -> String { t("전체 중지: \(label)", "Stop All: \(label)") }

    // 툴팁
    static func uptime(_ text: String) -> String { t("가동 시간 \(text)", "Uptime \(text)") }
    static func memory(_ text: String) -> String { t("메모리 \(text)", "Memory \(text)") }
    static var localOnly: String { t("로컬 전용 (127.0.0.1)", "Local only (127.0.0.1)") }
    static func exposed(_ address: String) -> String { t("네트워크에 공개됨 (\(address))", "Exposed to network (\(address))") }
    static func publicURL(_ url: String) -> String { t("공개 URL: \(url)", "Public URL: \(url)") }
    static var orphaned: String { t("부모 프로세스 없음 (터미널이 닫힌 듯함)", "Orphaned (its terminal was probably closed)") }
    static var dockerBackendHint: String {
        t("Docker Desktop 전체가 종료되므로 여기서는 종료할 수 없습니다.",
          "Killing this would quit Docker Desktop entirely, so it is disabled.")
    }
    static func container(_ name: String) -> String { t("컨테이너 \(name)", "Container \(name)") }
    static var brewManaged: String { t("brew services로 관리됨", "Managed by brew services") }

    // 알림
    static var serverStoppedTitle: String { t("서버가 종료됨", "Server stopped") }

    // 시간
    static func duration(_ seconds: Int) -> String {
        let days = seconds / 86400, hours = (seconds % 86400) / 3600, minutes = (seconds % 3600) / 60
        if days > 0 { return t("\(days)일 \(hours)시간", "\(days)d \(hours)h") }
        if hours > 0 { return t("\(hours)시간 \(minutes)분", "\(hours)h \(minutes)m") }
        return t("\(max(minutes, 1))분", "\(max(minutes, 1))m")
    }
}
