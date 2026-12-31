import AppKit
// Usage: swift make-icon.swift <output.iconset>
let dir = CommandLine.arguments[1]
func c(_ h: Int, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a)
}
func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x, y: y) }

func draw() {
    let body = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(starting: c(0x111418), ending: c(0x353C46))!.draw(in: body, angle: 60)
    body.addClip()

    // Terminal prompt.
    let prompt = NSBezierPath(); prompt.lineWidth = 76; prompt.lineCapStyle = .round; prompt.lineJoinStyle = .round
    prompt.move(to: p(250, 662)); prompt.line(to: p(385, 512)); prompt.line(to: p(250, 362))
    c(0x5EEAD4).setStroke(); prompt.stroke()

    // Feather, drawn upright along x = 0 and then tilted. Each vane has notches where the barbs part.
    NSGraphicsContext.saveGraphicsState()
    let tilt = NSAffineTransform(); tilt.translateX(by: 640, yBy: 530); tilt.rotate(byDegrees: -22); tilt.scale(by: 0.92); tilt.concat()

    let left = NSBezierPath()
    left.move(to: p(18, 350))
    left.curve(to: p(-122, 60), controlPoint1: p(-70, 300), controlPoint2: p(-122, 180))
    left.line(to: p(-62, 84)); left.line(to: p(-124, 8))
    left.curve(to: p(-104, -110), controlPoint1: p(-124, -40), controlPoint2: p(-118, -76))
    left.line(to: p(-50, -70)); left.line(to: p(-92, -142))
    left.curve(to: p(0, -236), controlPoint1: p(-74, -188), controlPoint2: p(-36, -220))
    left.curve(to: p(18, 350), controlPoint1: p(-14, -40), controlPoint2: p(-10, 180))
    c(0xFFFFFF).setFill(); left.fill()

    let right = NSBezierPath()
    right.move(to: p(18, 350))
    right.curve(to: p(112, 120), controlPoint1: p(78, 290), controlPoint2: p(108, 210))
    right.line(to: p(56, 118)); right.line(to: p(112, 66))
    right.curve(to: p(92, -84), controlPoint1: p(112, 10), controlPoint2: p(106, -40))
    right.line(to: p(42, -62)); right.line(to: p(80, -118))
    right.curve(to: p(0, -236), controlPoint1: p(62, -172), controlPoint2: p(34, -212))
    right.curve(to: p(18, 350), controlPoint1: p(-14, -40), controlPoint2: p(-10, 180))
    c(0xC3CBD6).setFill(); right.fill()

    let quill = NSBezierPath(); quill.lineWidth = 20; quill.lineCapStyle = .round
    quill.move(to: p(14, -356)); quill.curve(to: p(4, 190), controlPoint1: p(-8, -220), controlPoint2: p(-14, 0))
    c(0x4B5563).setStroke(); quill.stroke()
    NSGraphicsContext.restoreGraphicsState()
}

for (pt, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let px = pt * scale
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let t = NSAffineTransform(); t.scale(by: CGFloat(px) / 1024); t.concat()
    draw()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/icon_\(pt)x\(pt)\(scale == 2 ? "@2x" : "").png"))
}
