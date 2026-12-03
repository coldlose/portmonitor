import AppKit
import ServiceManagement
import UserNotifications

// MARK: - 로그인 시 실행 (macOS 13+ SMAppService)

enum LoginItem {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static func toggle() {
        do {
            if isEnabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSLog("PortMonitor: 로그인 항목 변경 실패: \(error)")
        }
        // 사용자가 시스템 설정에서 승인해야 하는 경우
        if SMAppService.mainApp.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        }
    }
}

// MARK: - 서버 종료 알림

final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()
    private static let enabledKey = "notifyOnExit"

    /// .app 번들로 실행했을 때만 UNUserNotificationCenter 사용 가능
    private var canUseUserNotifications: Bool { Bundle.main.bundleIdentifier != nil }

    var isEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: Self.enabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.enabledKey) }
    }

    func setUp() {
        guard canUseUserNotifications else { return }
        UNUserNotificationCenter.current().delegate = self
    }

    func toggle() {
        isEnabled.toggle()
        if isEnabled && canUseUserNotifications {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
    }

    func post(title: String, body: String) {
        guard isEnabled else { return }
        guard canUseUserNotifications else {
            postWithAppleScript(title: title, body: body)
            return
        }
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
                self.postWithAppleScript(title: title, body: body)
                return
            }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
            UNUserNotificationCenter.current().add(request)
        }
    }

    /// 알림 권한이 없을 때의 대체 수단
    private func postWithAppleScript(title: String, body: String) {
        func escape(_ s: String) -> String { s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") }
        let script = "display notification \"\(escape(body))\" with title \"\(escape(title))\""
        DispatchQueue.global().async { run("/usr/bin/osascript", ["-e", script], timeout: 5) }
    }

    // 메뉴 바 앱은 항상 '활성' 상태로 취급될 수 있으므로 배너를 강제로 표시
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}
