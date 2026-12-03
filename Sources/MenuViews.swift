import AppKit

// MARK: - 클릭해도 메뉴가 닫히지 않는 항목

/// 일반 NSMenuItem은 클릭하면 메뉴가 닫히므로, '새로고침'만 순정 항목 모양을 흉내 낸 커스텀 뷰로 그린다.
final class StayOpenMenuItemView: NSView {
    // macOS 26(Tahoe)는 메뉴 항목이 더 높고 '종료' 같은 표준 항목에 아이콘을 자동으로 붙인다. 그에 맞춘 수치.
    static let isTahoe: Bool = { if #available(macOS 26, *) { return true } else { return false } }()
    static let height: CGFloat = isTahoe ? 24 : 22
    static let iconInset: CGFloat = 16.5
    static let titleInset: CGFloat = isTahoe ? 36 : 14
    static let trailingInset: CGFloat = 13
    static let keyColumnWidth: CGFloat = 6.5
    static let highlightInset: CGFloat = 5
    static let highlightRadius: CGFloat = isTahoe ? 6 : 4

    private let onClick: () -> Void
    private let iconView: NSImageView?
    private let titleField: NSTextField
    private let modifierField: NSTextField
    private let keyField: NSTextField

    init(title: String, symbol: String, key: String, onClick: @escaping () -> Void) {
        self.onClick = onClick
        let font = NSFont.menuFont(ofSize: 0)
        titleField = NSTextField(labelWithString: title)
        modifierField = NSTextField(labelWithString: "⌘")
        keyField = NSTextField(labelWithString: key.uppercased())
        if Self.isTahoe, let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
            iconView = NSImageView(image: image)
            iconView?.symbolConfiguration = .init(pointSize: font.pointSize, weight: .regular)
        } else {
            iconView = nil
        }

        let height = Self.height
        super.init(frame: NSRect(x: 0, y: 0, width: 120, height: height))
        autoresizingMask = [.width]

        for field in [titleField, modifierField, keyField] {
            field.font = font
            field.sizeToFit()
            field.frame.origin.y = floor((height - field.frame.height) / 2)
            addSubview(field)
        }
        titleField.frame.origin.x = Self.titleInset
        titleField.autoresizingMask = [.maxXMargin]

        // 순정 메뉴처럼 수정자 키(⌘)와 키 문자를 별도 열에 오른쪽 정렬
        keyField.frame.origin.x = bounds.width - Self.trailingInset - keyField.frame.width
        keyField.autoresizingMask = [.minXMargin]
        modifierField.frame.origin.x = bounds.width - Self.trailingInset - Self.keyColumnWidth - 3 - modifierField.frame.width
        modifierField.autoresizingMask = [.minXMargin]

        if let iconView = iconView {
            iconView.sizeToFit()
            iconView.frame.origin = NSPoint(x: Self.iconInset, y: floor((height - iconView.frame.height) / 2))
            iconView.autoresizingMask = [.maxXMargin]
            addSubview(iconView)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override var allowsVibrancy: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let highlighted = enclosingMenuItem?.isHighlighted ?? false
        if highlighted {
            NSColor.selectedContentBackgroundColor.setFill()
            let rect = bounds.insetBy(dx: Self.highlightInset, dy: 0)
            NSBezierPath(roundedRect: rect, xRadius: Self.highlightRadius, yRadius: Self.highlightRadius).fill()
        }
        let main: NSColor = highlighted ? .selectedMenuItemTextColor : .labelColor
        let secondary: NSColor = highlighted ? .selectedMenuItemTextColor : .tertiaryLabelColor
        titleField.textColor = main
        iconView?.contentTintColor = main
        modifierField.textColor = secondary
        keyField.textColor = secondary
    }

    override func mouseUp(with event: NSEvent) {
        onClick()
    }
}


// MARK: - 클로저로 동작하는 메뉴 항목

final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError() }

    @objc private func fire() { handler() }
}
