import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
for size in [16, 32, 128, 256, 512] {
  for scale in 1...2 {
    let n = size * scale
    let rep = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let c = NSGraphicsContext.current!.cgContext
    c.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
    func fill(_ path: CGPath, _ colors: [CGFloat], _ shadow: CGFloat = 0) {
      c.saveGState()
      if shadow > 0 {
        c.setShadow(
          offset: CGSize(width: 0, height: -shadow * CGFloat(n) / 1024),
          blur: shadow * CGFloat(n) / 512, color: CGColor(gray: 0, alpha: 0.32))
      }
      c.addPath(path)
      c.setFillColor(CGColor(gray: 0.22, alpha: 1))
      c.fillPath()
      c.restoreGState()
      c.saveGState()
      c.addPath(path)
      c.clip()
      let rect = path.boundingBox
      let grad = CGGradient(
        colorSpace: CGColorSpaceCreateDeviceRGB(), colorComponents: colors, locations: [0, 1],
        count: 2)!
      c.drawLinearGradient(
        grad, start: CGPoint(x: rect.minX, y: rect.maxY), end: CGPoint(x: rect.maxX, y: rect.minY),
        options: [])
      c.restoreGState()
    }
    func rect(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ r: CGFloat) -> CGPath {
      CGPath(
        roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r,
        transform: nil)
    }
    fill(rect(100, 100, 824, 824, 188), [0.09, 0.79, 0.96, 1, 0.07, 0.16, 0.68, 1], 14)
    let drop = CGMutablePath()
    drop.move(to: CGPoint(x: 512, y: 801))
    drop.addCurve(
      to: CGPoint(x: 708, y: 488), control1: CGPoint(x: 553, y: 768),
      control2: CGPoint(x: 708, y: 602))
    drop.addCurve(
      to: CGPoint(x: 316, y: 488), control1: CGPoint(x: 708, y: 226),
      control2: CGPoint(x: 316, y: 226))
    drop.addCurve(
      to: CGPoint(x: 512, y: 801), control1: CGPoint(x: 316, y: 602),
      control2: CGPoint(x: 471, y: 768))
    fill(drop, [1, 1, 1, 1, 0.65, 1, 0.95, 1], 15)
    let tray = CGMutablePath()
    tray.move(to: CGPoint(x: 249, y: 424))
    tray.addLine(to: CGPoint(x: 249, y: 335))
    tray.addQuadCurve(to: CGPoint(x: 337, y: 247), control: CGPoint(x: 249, y: 247))
    tray.addLine(to: CGPoint(x: 687, y: 247))
    tray.addQuadCurve(to: CGPoint(x: 775, y: 335), control: CGPoint(x: 775, y: 247))
    tray.addLine(to: CGPoint(x: 775, y: 424))
    fill(
      tray.copy(strokingWithWidth: 62, lineCap: .round, lineJoin: .round, miterLimit: 1),
      [0.87, 1, 1, 1, 0.38, 0.98, 0.95, 1], 11)
    let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
    try rep.representation(using: .png, properties: [:])!.write(
      to: folder.appendingPathComponent(name))
  }
}
