import AppKit

final class MenuController: NSObject, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private var footerItems: [NSMenuItem] = []
    private let settingsMenu = NSMenu()

    private let scanQueue = DispatchQueue(label: "PortMonitor.scan")
    private var isScanning = false
    private var needsAnotherScan = false
    private var timer: Timer?

    private var config = Config()
    private var items: [PortItem] = []

    // 메뉴가 열려 있는 동안 목록을 다시 만들면 열린 하위 메뉴가 닫히므로,
    // 서버 구성이 바뀌었을 때만 다시 만들고 나머지(가동 시간 등)는 메뉴를 닫을 때 반영한다.
    private var isMenuOpen = false
    private var shownSignature = ""
    private var needsRebuildOnClose = false

    // 비정상 종료 알림용
    private var previousLabels: [String: String]?   // identity → label
    private var expectedToStop = Set<String>()

    // MARK: 시작

    func start() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "server.rack", accessibilityDescription: "PortMonitor")
            image?.isTemplate = true
            button.image = image
            button.imagePosition = .imageLeading
        }
        menu.delegate = self
        menu.autoenablesItems = false
        settingsMenu.autoenablesItems = false
        statusItem.menu = menu

        // 하단 고정 항목: 구분선, 설정, 새로고침(메뉴 유지), 종료
        let settingsItem = NSMenuItem(title: L.settings, action: nil, keyEquivalent: "")
        settingsItem.submenu = settingsMenu
        // Tahoe는 '종료'에 아이콘을 자동으로 붙이므로 하단 항목끼리 맞춘다 (이전 macOS 메뉴는 아이콘 없음)
        if StayOpenMenuItemView.isTahoe {
            settingsItem.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: NSFont.menuFont(ofSize: 0).pointSize, weight: .regular))
        }
        let refreshItem = NSMenuItem(title: L.refresh, action: #selector(refreshClicked), keyEquivalent: "r")
        refreshItem.target = self
        refreshItem.view = StayOpenMenuItemView(title: L.refresh, symbol: "arrow.clockwise", key: "r") { [weak self] in
            self?.refresh(force: true)
        }
        let quitItem = NSMenuItem(title: L.quit, action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        footerItems = [.separator(), settingsItem, refreshItem, quitItem]
        footerItems.forEach(menu.addItem)

        Notifier.shared.setUp()
        config = ConfigStore.load()
        rebuildMenu()
        refresh()
        scheduleTimer()
    }

    private func scheduleTimer() {
        timer?.invalidate()
        let timer = Timer(timeInterval: config.refreshInterval, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(timer, forMode: .common)  // 메뉴가 열려 있을 때도 동작
        self.timer = timer
    }

    func menuWillOpen(_ menu: NSMenu) {
        isMenuOpen = true
        rebuildSettingsMenu()
        refresh()
    }

    func menuDidClose(_ menu: NSMenu) {
        isMenuOpen = false
        if needsRebuildOnClose {
            needsRebuildOnClose = false
            rebuildMenu()
        }
    }

    @objc private func refreshClicked() {
        refresh(force: true)
    }

    // MARK: 스캔

    /// 동시에 두 번 스캔하지 않고, 스캔 중 요청이 오면 끝난 뒤 한 번 더 실행
    private func refresh(force: Bool = false) {
        if force { forceNextRebuild = true }
        if isScanning { needsAnotherScan = true; return }
        isScanning = true
        let newConfig = ConfigStore.load()
        let configChanged = newConfig != config
        config = newConfig
        if configChanged { scheduleTimer() }

        scanQueue.async {
            let scanned = Scanner.scanAll(config: newConfig)
            DispatchQueue.main.async {
                self.apply(scanned, configChanged: configChanged)
                self.isScanning = false
                if self.needsAnotherScan {
                    self.needsAnotherScan = false
                    self.refresh()
                }
            }
        }
    }

    private var forceNextRebuild = false

    private func apply(_ scanned: [PortItem], configChanged: Bool) {
        detectUnexpectedExits(scanned, configChanged: configChanged)
        items = scanned
        updateStatusButton()
        let force = forceNextRebuild || configChanged
        forceNextRebuild = false
        if isMenuOpen && !force && signature(of: scanned) == shownSignature {
            needsRebuildOnClose = true
        } else {
            rebuildMenu()
        }
    }

    /// 메뉴 구조를 결정하는 값만 모은 것 (가동 시간·메모리·상태 문구처럼 계속 바뀌는 값은 제외)
    private func signature(of list: [PortItem]) -> String {
        list.map { "\($0.identity)|\($0.name)|\($0.detail)|\($0.publicURL ?? "")|\(isForgotten($0))" }
            .sorted().joined(separator: "\n")
    }

    /// 사용자가 멈추지 않았는데 사라진 서버를 알림
    private func detectUnexpectedExits(_ scanned: [PortItem], configChanged: Bool) {
        var labels: [String: String] = [:]
        for item in scanned { labels[item.identity] = item.label }
        defer {
            previousLabels = labels
            expectedToStop.formIntersection(labels.keys)
        }
        guard let previous = previousLabels, !configChanged else { return }
        let gone = previous.filter { labels[$0.key] == nil && !expectedToStop.contains($0.key) }
        guard !gone.isEmpty else { return }
        let lines = gone.values.sorted()
        var body = lines.prefix(3).joined(separator: "\n")
        if lines.count > 3 { body += "\n+\(lines.count - 3)" }
        Notifier.shared.post(title: L.serverStoppedTitle, body: body)
    }

    private func stop(_ targets: [PortItem]) {
        expectedToStop.formUnion(targets.map { $0.identity })
        // 같은 프로세스/컨테이너의 다른 포트도 함께 사라지므로 예상 목록에 포함
        for target in targets {
            for item in items where sameOwner(item, target) { expectedToStop.insert(item.identity) }
        }
        Actions.stop(targets, timeout: config.terminateTimeout) { [weak self] in self?.refresh() }
    }

    private func sameOwner(_ a: PortItem, _ b: PortItem) -> Bool {
        switch (a.stop, b.stop) {
        case (.signal(let x, _), .signal(let y, _)): return x == y
        case (.brewService(let x), .brewService(let y)): return x == y
        case (.container(let x, _), .container(let y, _)): return x == y
        default: return false
        }
    }

    // MARK: 상태 표시줄

    private func updateStatusButton() {
        guard let button = statusItem.button else { return }
        let count = items.filter { $0.port != nil }.count
        if count == 0 {
            button.attributedTitle = NSAttributedString(string: "")
        } else {
            let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
            button.attributedTitle = NSAttributedString(string: " \(count)", attributes: [.font: font])
        }
    }

    // MARK: 메뉴 구성

    private lazy var rowAttributes: [NSAttributedString.Key: Any] = {
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.menuFont(ofSize: 0).pointSize, weight: .regular)
        let paragraph = NSMutableParagraphStyle()
        paragraph.tabStops = [NSTextTab(textAlignment: .left, location: 52)]
        return [.font: font, .paragraphStyle: paragraph]
    }()

    /// "3000\tvite (my-app)" 형태. 포트가 없으면 포트 칸을 비운다.
    /// aligned가 false면(같은 메뉴에 포트 번호가 하나도 없으면) 빈 포트 칸 없이 왼쪽부터 쓴다.
    private func rowTitle(_ port: Int?, _ text: String, aligned: Bool = true) -> (String, NSAttributedString) {
        let title = aligned ? "\(port.map(String.init) ?? "")\t\(text)" : text
        return (title, NSAttributedString(string: title, attributes: rowAttributes))
    }

    /// 포트 영역만 교체한다. 하단 항목은 그대로 두어 메뉴가 열린 채로도 안전하게 갱신된다.
    private func rebuildMenu() {
        shownSignature = signature(of: items)
        while let first = menu.items.first, !footerItems.contains(first) {
            menu.removeItem(first)
        }
        var content: [NSMenuItem] = []

        let entries = Grouping.build(items)
        if entries.isEmpty {
            let empty = NSMenuItem(title: L.noServers, action: nil, keyEquivalent: "")
            empty.isEnabled = false
            content.append(empty)
        }
        // 최상위에 포트 번호가 있는 줄이 하나라도 있을 때만 포트 칸을 맞춘다
        let topHasPorts = entries.contains { entry in
            if case .single(let item) = entry { return item.port != nil }
            return false
        }
        for entry in entries {
            switch entry {
            case .single(let item):
                content += rows(for: item, inGroup: false, aligned: topHasPorts)
            case .group(let name, let detail, let folder, let groupItems):
                content += groupRows(name: name, detail: detail, folder: folder, items: groupItems,
                                     aligned: topHasPorts)
            }
        }

        let forgotten = items.filter(isForgotten)
        if !forgotten.isEmpty {
            content.append(.separator())
            content.append(forgottenItem(forgotten))
        }

        for (index, item) in content.enumerated() {
            menu.insertItem(item, at: index)
        }
    }

    /// 항목 한 줄 + ⌥를 누르면 바뀌는 '종료' 대체 줄
    private func rows(for item: PortItem, inGroup: Bool, aligned: Bool) -> [NSMenuItem] {
        let detail = inGroup ? (item.detailInGroup ?? item.detail) : item.detail
        let text = "\(item.name) (\(detail))"
        let (title, attributed) = rowTitle(item.port, text, aligned: aligned)
        let primary = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        primary.attributedTitle = attributed

        if case .none = item.stop {
            // 하위 메뉴가 없는 비활성 줄이라 이유를 보여줄 곳이 툴팁뿐
            primary.isEnabled = false
            primary.toolTip = infoLines(for: item).joined(separator: "\n")
            return [primary]
        }
        primary.submenu = actionsMenu(for: item)
        primary.keyEquivalentModifierMask = []

        let prefixed = item.kind == .container || item.kind == .brewService ? L.stopPrefix(text) : L.killPrefix(text)
        let (altTitle, altAttributed) = rowTitle(item.port, prefixed, aligned: aligned)
        let alternate = ClosureMenuItem(title: altTitle) { [weak self] in self?.stop([item]) }
        alternate.attributedTitle = altAttributed
        alternate.isAlternate = true
        alternate.keyEquivalentModifierMask = [.option]
        return [primary, alternate]
    }

    private func actionsMenu(for item: PortItem) -> NSMenu {
        let submenu = NSMenu()
        submenu.autoenablesItems = false
        // 상세 정보는 툴팁 대신 하위 메뉴 맨 위에 비활성 줄로 (툴팁은 메뉴 항목을 가린다)
        for line in infoLines(for: item) {
            let info = NSMenuItem(title: line, action: nil, keyEquivalent: "")
            info.isEnabled = false
            submenu.addItem(info)
        }
        if !submenu.items.isEmpty { submenu.addItem(.separator()) }
        if let port = item.port, item.isHTTP {
            submenu.addItem(ClosureMenuItem(title: L.openInBrowser) { Actions.openInBrowser(port) })
            submenu.addItem(ClosureMenuItem(title: L.copyURL) { Actions.copy(Actions.localURL(port)) })
            if item.isExposed, let ip = Network.lanIPv4() {
                let url = "http://\(ip):\(port)"
                submenu.addItem(ClosureMenuItem(title: L.copyLANURL(url)) { Actions.copy(url) })
            }
        }
        if let url = item.publicURL {
            submenu.addItem(ClosureMenuItem(title: L.copyPublicURL(url)) { Actions.copy(url) })
        }
        if let folder = item.folder {
            addFolderActions(to: submenu, folder: folder)
        }
        if let last = submenu.items.last, !last.isSeparatorItem { submenu.addItem(.separator()) }
        submenu.addItem(ClosureMenuItem(title: stopTitle(for: item)) { [weak self] in self?.stop([item]) })
        return submenu
    }

    private func addFolderActions(to submenu: NSMenu, folder: String) {
        if let editor = Editors.preferred(configured: config.editor) {
            submenu.addItem(ClosureMenuItem(title: L.openIn(editor.name)) { Actions.open(folder, with: editor.url) })
        }
        submenu.addItem(ClosureMenuItem(title: L.showInFinder) { Actions.revealInFinder(folder) })
    }

    private func stopTitle(for item: PortItem) -> String {
        switch item.kind {
        case .process: return L.killProcess
        case .brewService: return L.stopBrewService
        case .container: return L.stopContainer
        case .tunnel: return L.closeTunnel
        }
    }

    /// 프로젝트 한 줄 (하위 메뉴에 서버별 줄) + ⌥ '전체 중지' 대체 줄
    private func groupRows(name: String, detail: String, folder: String?, items groupItems: [PortItem],
                           aligned: Bool) -> [NSMenuItem] {
        let text = "\(name) (\(detail))"
        let (title, attributed) = rowTitle(nil, text, aligned: aligned)
        let primary = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        primary.attributedTitle = attributed
        primary.keyEquivalentModifierMask = []

        let submenu = NSMenu()
        submenu.autoenablesItems = false
        for item in groupItems {
            rows(for: item, inGroup: true, aligned: groupItems.contains { $0.port != nil }).forEach(submenu.addItem)
        }
        if let folder = folder {
            submenu.addItem(.separator())
            addFolderActions(to: submenu, folder: folder)
        }
        submenu.addItem(.separator())
        submenu.addItem(ClosureMenuItem(title: L.stopAll) { [weak self] in self?.stop(groupItems) })
        primary.submenu = submenu

        let (altTitle, altAttributed) = rowTitle(nil, L.stopAllPrefix(name), aligned: aligned)
        let alternate = ClosureMenuItem(title: altTitle) { [weak self] in self?.stop(groupItems) }
        alternate.attributedTitle = altAttributed
        alternate.isAlternate = true
        alternate.keyEquivalentModifierMask = [.option]
        return [primary, alternate]
    }

    // MARK: 잊힌 서버

    private func isForgotten(_ item: PortItem) -> Bool {
        guard item.kind == .process else { return false }
        if item.isOrphan { return true }
        if let uptime = item.uptime, config.staleAfterHours > 0 {
            return Double(uptime) >= config.staleAfterHours * 3600
        }
        return false
    }

    private func forgottenItem(_ forgotten: [PortItem]) -> NSMenuItem {
        let submenu = NSMenu()
        submenu.autoenablesItems = false
        for item in forgotten.sorted(by: { ($0.port ?? 0) < ($1.port ?? 0) }) {
            var text = "\(item.name) (\(item.detail))"
            if let uptime = item.uptime { text += " · \(L.duration(uptime))" }
            let (title, attributed) = rowTitle(item.port, text)
            let row = ClosureMenuItem(title: title) { [weak self] in self?.stop([item]) }
            row.attributedTitle = attributed
            submenu.addItem(row)
        }
        submenu.addItem(.separator())
        submenu.addItem(ClosureMenuItem(title: L.killAll) { [weak self] in self?.stop(forgotten) })

        // 포트가 여러 개인 프로세스는 하나로 센다
        let processCount = Set(forgotten.compactMap { item -> pid_t? in
            if case .signal(let pid, _) = item.stop { return pid } else { return nil }
        }).count
        let item = NSMenuItem(title: L.forgotten(processCount), action: nil, keyEquivalent: "")
        item.submenu = submenu
        return item
    }

    // MARK: 상세 정보

    private func infoLines(for item: PortItem) -> [String] {
        var lines = item.tooltipLines.map(shorten)
        var stats: [String] = []
        if let uptime = item.uptime { stats.append(L.uptime(L.duration(uptime))) }
        if let kb = item.memoryKB { stats.append(L.memory(formatMemory(kb))) }
        if !stats.isEmpty { lines.append(stats.joined(separator: " · ")) }
        if item.port != nil {
            if let address = item.exposedAddress {
                lines.append(L.exposed(address.isEmpty || address == "*" ? "0.0.0.0" : address))
            } else if !item.bindAddresses.isEmpty {
                lines.append(L.localOnly)
            }
        }
        if let url = item.publicURL { lines.append(L.publicURL(url)) }
        if item.isOrphan { lines.append(L.orphaned) }
        return lines
    }

    /// 홈 경로는 ~로, 너무 긴 줄(긴 명령줄 등)은 가운데를 …로 줄여 메뉴 폭이 넓어지지 않게 한다.
    private func shorten(_ line: String) -> String {
        var text = line.replacingOccurrences(of: homeDirectory, with: "~")
        let limit = 60
        if text.count > limit {
            text = String(text.prefix(limit / 2 - 1)) + "…" + String(text.suffix(limit / 2))
        }
        return text
    }

    private func formatMemory(_ kb: Int) -> String {
        kb >= 1024 * 1024 ? String(format: "%.1f GB", Double(kb) / 1024 / 1024) : "\(kb / 1024) MB"
    }

    // MARK: 설정 하위 메뉴

    private func rebuildSettingsMenu() {
        settingsMenu.removeAllItems()

        let login = ClosureMenuItem(title: L.launchAtLogin) { LoginItem.toggle() }
        login.state = LoginItem.isEnabled ? .on : .off
        settingsMenu.addItem(login)

        let notify = ClosureMenuItem(title: L.notifyOnExit) { Notifier.shared.toggle() }
        notify.state = Notifier.shared.isEnabled ? .on : .off
        settingsMenu.addItem(notify)

        settingsMenu.addItem(.separator())
        settingsMenu.addItem(ClosureMenuItem(title: L.openConfig) {
            ConfigStore.ensureFileExists()
            // 기본 텍스트 편집기로 열기
            run("/usr/bin/open", ["-t", ConfigStore.fileURL.path], timeout: 5)
        })

        settingsMenu.addItem(.separator())
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        let versionItem = NSMenuItem(title: "PortMonitor \(version)", action: nil, keyEquivalent: "")
        versionItem.isEnabled = false
        settingsMenu.addItem(versionItem)
    }
}
