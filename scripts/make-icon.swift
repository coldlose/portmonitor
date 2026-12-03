// 앱 아이콘 원본(아무 크기, 둥근 사각형 바깥에 그림자·번짐이 있어도 됨)을
// macOS 아이콘 규격(1024 캔버스, 824px 둥근 사각형 본체, 바깥 투명)에 맞춘다.
// macOS 26은 이 모양을 벗어난 아이콘을 회색 틀에 넣어 작게 보여주기 때문이다.
//
//   swift scripts/make-icon.swift <원본.png> Resources/AppIcon.png
import AppKit

let args = CommandLine.arguments
guard args.count == 3, let source = NSBitmapImageRep(data: try Data(contentsOf: URL(fileURLWithPath: args[1]))) else {
    print("usage: swift scripts/make-icon.swift <source.png> <output.png>"); exit(1)
}

// 1. 불투명한 본체 찾기 (가운데 가로·세로줄에서 알파 0.9 이상)
func alpha(_ x: Int, _ y: Int) -> CGFloat { source.colorAt(x: x, y: y)?.alphaComponent ?? 0 }
let w = source.pixelsWide, h = source.pixelsHigh
guard let left = (0..<w).first(where: { alpha($0, h / 2) >= 0.9 }),
      let right = (0..<w).last(where: { alpha($0, h / 2) >= 0.9 }),
      let top = (0..<h).first(where: { alpha(w / 2, $0) >= 0.9 }) else { print("no opaque body found"); exit(1) }
let side = right - left + 1
let body = NSRect(x: left, y: h - top - side, width: side, height: side)   // AppKit 좌표 (아래가 0)

// 2. 원본 모서리 둥글기 (대각선으로 처음 불투명해지는 지점)
let inset = (0..<side / 2).first { alpha(left + $0, top + $0) >= 0.9 } ?? 0
let sourceCornerRatio = CGFloat(inset) / 0.2929 / CGFloat(side)

// 3. 원본의 둥근 모서리가 Apple 모양 바깥으로 나가도록 키운 크기
let canvas: CGFloat = 1024, shape: CGFloat = 824, radius: CGFloat = 185.4
let maskInset = 0.2929 * radius
let minArt = (shape / 2 - maskInset) / (0.5 - 0.2929 * sourceCornerRatio)
let art = max(shape, ceil(minArt) + 8)

let output = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(canvas), pixelsHigh: Int(canvas),
                              bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                              colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: output)
NSGraphicsContext.current?.imageInterpolation = .high
let shapeRect = NSRect(x: (canvas - shape) / 2, y: (canvas - shape) / 2, width: shape, height: shape)
NSBezierPath(roundedRect: shapeRect, xRadius: radius, yRadius: radius).addClip()
let image = NSImage(size: NSSize(width: w, height: h))
image.addRepresentation(source)
image.draw(in: NSRect(x: (canvas - art) / 2, y: (canvas - art) / 2, width: art, height: art),
           from: body, operation: .copy, fraction: 1)
NSGraphicsContext.restoreGraphicsState()

try output.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
print("body \(side)px at (\(left),\(top)), source corner \(Int(sourceCornerRatio * 100))% → art \(Int(art))px in \(Int(shape))px shape")
