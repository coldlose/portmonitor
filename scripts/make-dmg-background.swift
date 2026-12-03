// DMG 창 배경(앱 → Applications 화살표)을 만든다.
//   swift scripts/make-dmg-background.swift packaging/dmg
// 결과: background.png(1x), background@2x.png → build.sh가 레티나용 TIFF로 합친다.
import AppKit

let width: CGFloat = 660, height: CGFloat = 400
// 아이콘 중심 (Finder 창 좌표, 위가 0). build.sh의 위치와 같아야 한다.
let appCenter = CGPoint(x: 170, y: 185), appsCenter = CGPoint(x: 490, y: 185)

func render(scale: CGFloat, to path: String) throws {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width * scale), pixelsHigh: Int(height * scale),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: width, height: height)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    // 배경: 아주 옅은 회색 그라데이션 (Finder 아이콘 이름이 검은 글씨라 밝은 배경)
    NSGradient(starting: NSColor(white: 0.985, alpha: 1), ending: NSColor(white: 0.935, alpha: 1))!
        .draw(in: NSRect(x: 0, y: 0, width: width, height: height), angle: -90)

    // 화살표 (위가 0인 좌표를 AppKit 좌표로 변환)
    let y = height - appCenter.y
    let start = appCenter.x + 92, end = appsCenter.x - 92
    let arrow = NSBezierPath()
    arrow.lineWidth = 6
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    arrow.move(to: NSPoint(x: start, y: y))
    arrow.line(to: NSPoint(x: end, y: y))
    arrow.move(to: NSPoint(x: end - 22, y: y + 20))
    arrow.line(to: NSPoint(x: end, y: y))
    arrow.line(to: NSPoint(x: end - 22, y: y - 20))
    NSColor(white: 0.62, alpha: 1).setStroke()
    arrow.stroke()

    // 안내 문구
    let text = "Drag PortMonitor to Applications to install"
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 14, weight: .medium),
        .foregroundColor: NSColor(white: 0.45, alpha: 1),
    ]
    let size = text.size(withAttributes: attributes)
    text.draw(at: NSPoint(x: (width - size.width) / 2, y: 62), withAttributes: attributes)

    NSGraphicsContext.restoreGraphicsState()
    try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

let dir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
try render(scale: 1, to: "\(dir)/background.png")
try render(scale: 2, to: "\(dir)/background@2x.png")
print("wrote \(dir)/background.png, background@2x.png")
