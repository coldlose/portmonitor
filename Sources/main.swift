// PortMonitor — 메뉴 바에서 LISTEN 중인 개발 서버 포트를 보고 관리하는 앱.
// 빌드: ./build.sh  (swiftc만 사용, 외부 의존성 없음)

import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let controller = MenuController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller.start()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
