import AppKit
import CoreText

// The Finder canvas is measured in points, top left first. Draw both 1x and 2x
// so Finder can move the window between screens without scaling a bitmap up.
let out = URL(fileURLWithPath: CommandLine.arguments[1])
typealias P = CGPoint
func point(_ x: CGFloat, _ y: CGFloat) -> P { P(x: x, y: y) }
func ink(_ value: Int, _ opacity: CGFloat = 1) -> CGColor {
  CGColor(
    srgbRed: CGFloat(value >> 16) / 255, green: CGFloat((value >> 8) & 255) / 255,
    blue: CGFloat(value & 255) / 255, alpha: opacity)
}
let white = ink(0xFFFFFF)
let navy = ink(0x173F72)
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

struct Artwork {
  let c: CGContext
  init(width: Int, height: Int, scale: CGFloat) {
    c = CGContext(
      data: nil, width: Int(CGFloat(width) * scale), height: Int(CGFloat(height) * scale),
      bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.translateBy(x: 0, y: CGFloat(height) * scale)
    c.scaleBy(x: scale, y: -scale)
    c.setLineCap(.round)
    c.setLineJoin(.round)
  }
  func save(_ name: String) throws {
    let rep = NSBitmapImageRep(cgImage: c.makeImage()!)
    try rep.representation(using: .png, properties: [:])!.write(
      to: out.appendingPathComponent(name + ".png"))
  }
  func local(
    _ x: CGFloat = 0, _ y: CGFloat = 0, scale: CGFloat = 1, angle: CGFloat = 0, _ draw: () -> Void
  ) {
    c.saveGState()
    c.translateBy(x: x, y: y)
    c.scaleBy(x: scale, y: scale)
    c.rotate(by: angle)
    draw()
    c.restoreGState()
  }
  func fill(_ path: CGPath, _ color: CGColor) {
    c.addPath(path)
    c.setFillColor(color)
    c.fillPath()
  }
  func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: CGColor, _ ry: CGFloat? = nil) {
    let h = ry ?? r
    c.setFillColor(color)
    c.fillEllipse(in: CGRect(x: x - r, y: y - h, width: 2 * r, height: 2 * h))
  }
  func stroke(_ path: CGPath, _ color: CGColor, _ width: CGFloat) {
    c.setStrokeColor(color)
    c.setLineWidth(width)
    c.addPath(path)
    c.strokePath()
  }
  func gradient(_ colors: [CGColor], _ start: P, _ end: P) {
    c.drawLinearGradient(
      CGGradient(colorsSpace: colorSpace, colors: colors as CFArray, locations: nil)!,
      start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
  }
  func text(
    _ string: String, size: CGFloat, weight: NSFont.Weight, baseline: CGFloat, color: CGColor
  ) {
    let font = NSFont.systemFont(ofSize: size, weight: weight)
    let rounded =
      NSFont(
        descriptor: font.fontDescriptor.withDesign(.rounded) ?? font.fontDescriptor, size: size)
      ?? font
    let line = CTLineCreateWithAttributedString(
      NSAttributedString(
        string: string, attributes: [.font: rounded, .foregroundColor: NSColor(cgColor: color)!]))
    local(342, baseline) {
      c.scaleBy(x: 1, y: -1)
      c.textMatrix = .identity
      c.textPosition = point(-CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) / 2, 0)
      CTLineDraw(line, c)
    }
  }
  func shine(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: CGColor) {
    local(x, y, scale: r) {
      let p = CGMutablePath()
      p.move(to: point(0, -1.15))
      for end in [point(0.84, 0), point(0, 1.15), point(-0.84, 0), point(0, -1.15)] {
        let a = p.currentPoint
        p.addQuadCurve(to: end, control: point((a.x + end.x) * 0.15, (a.y + end.y) * 0.15))
      }
      fill(p, color)
    }
  }
  func bubble(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
    local(x, y, scale: r) {
      let p = CGPath(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2), transform: nil)
      local {
        c.addPath(p)
        c.clip()
        gradient(
          [ink(0xFFFFFF, 0.84), ink(0xB3ECFF, 0.12), ink(0x55B9FF, 0.35)], point(-0.5, -1),
          point(0.4, 1))
      }
      stroke(p, ink(0xFFFFFF, 0.84), 0.10)
      dot(-0.32, -0.48, 0.19, white, 0.13)
      dot(0.40, 0.51, 0.09, white)
    }
  }
  func cloud(_ x: CGFloat, _ y: CGFloat, _ scale: CGFloat) {
    local(x, y, scale: scale) {
      let p = CGMutablePath()
      p.move(to: point(-24, 0))
      p.addCurve(to: point(35, -39), control1: point(-17, -36), control2: point(7, -53))
      p.addCurve(to: point(101, -17), control1: point(46, -80), control2: point(105, -62))
      p.addCurve(to: point(133, 2), control1: point(118, -25), control2: point(131, -13))
      p.addCurve(to: point(-24, 0), control1: point(101, 6), control2: point(14, 5))
      fill(p, ink(0xffffff, 0.66))
    }
  }
  // A rounded raindrop with a different expression for each end of the wave.
  func friend(_ x: CGFloat, _ y: CGFloat, _ scale: CGFloat, pink: Bool = false, angle: CGFloat = 0)
  {
    local(x, y, scale: scale, angle: angle) {
      let p = CGMutablePath()
      p.move(to: point(-5, -55))
      p.addCurve(to: point(6, -55), control1: point(-1, -59), control2: point(2, -59))
      p.addCurve(to: point(46, 9), control1: point(26, -35), control2: point(46, -14))
      p.addCurve(to: point(-46, 9), control1: point(46, 65), control2: point(-46, 65))
      p.addCurve(to: point(-5, -55), control1: point(-46, -14), control2: point(-24, -36))
      local {
        c.addPath(p)
        c.clip()
        gradient(
          pink
            ? [ink(0xFFE5F2), ink(0xFFB2D4), ink(0xFB76BC)]
            : [ink(0x8DF7FF), ink(0x34BEFC), ink(0x2275E7)], point(-16, -50), point(20, 48))
        stroke(p, ink(0xffffff, 0.28), 7)
      }
      stroke(p, ink(pink ? 0xD963A5 : 0x187AC9), 1.65)
      local(-22, -15, angle: 0.56) { dot(0, 0, 3.3, ink(0xffffff, 0.88), 7.6) }
      dot(-29, -4, 2, ink(0xffffff, 0.85))
      let offset: CGFloat = pink ? -4 : 4
      local(offset, 0) {
        for side: CGFloat in [-1, 1] {
          dot(side * 24, 19, 7.5, ink(pink ? 0xFF6498 : 0xFFABB9, 0.90), 4.1)
          let eyeX = side * 16
          if pink && side == -1 {
            let wink = CGMutablePath()
            wink.move(to: point(eyeX - 4.5, 11))
            wink.addQuadCurve(to: point(eyeX + 4.5, 11), control: point(eyeX, 3.5))
            stroke(wink, navy, 3.4)
          } else {
            dot(eyeX, 9, 3.75, navy, 5.5)
            dot(eyeX - 0.9, 7, 1.4, white)
          }
        }
        let mouth = CGMutablePath()
        mouth.move(to: point(-5, 15))
        mouth.addCurve(to: point(5, 15), control1: point(-3, 21), control2: point(3, 21))
        stroke(mouth, navy, 2.7)
      }
      if pink {
        local(19, -32, angle: 0.32) {
          for i in 0..<5 {
            local(angle: CGFloat(i) * 2 * CGFloat.pi / 5) { dot(0, -8, 5.3, white, 6.8) }
          }
          dot(0, 0, 5.8, ink(0xF9AD2F))
          dot(-1, -1.4, 3.9, ink(0xFFDC58))
        }
      }
    }
  }
  func wave(_ y: CGFloat, _ amp: CGFloat, _ phase: CGFloat, _ top: Int, _ bottom: Int) {
    let p = CGMutablePath()
    for i in -1...685 {
      let x = CGFloat(i)
      let pos = point(x, y + amp * (sin(x / 43 + phase) + 0.55 * cos(x / 24 + phase / 2)))
      if i == -1 { p.move(to: pos) } else { p.addLine(to: pos) }
    }
    p.addLine(to: point(685, 496))
    p.addLine(to: point(-1, 496))
    p.closeSubpath()
    local {
      c.addPath(p)
      c.clip()
      gradient([ink(top), ink(bottom)], point(0, y - 10), point(0, 438))
    }
    stroke(p, ink(0xFFFFFF, 0.7), 2.2)
  }
  func boat() {
    local(347, 365, angle: -0.09) {
      func fold(_ points: [P], _ color: Int) {
        let path = CGMutablePath()
        path.addLines(between: points)
        path.closeSubpath()
        fill(path, ink(color))
      }
      fold([point(-35, -8), point(0, -17), point(35, -8), point(0, 6)], 0xF59C54)
      fold([point(-19, -2), point(0, -24), point(19, -2)], 0xFFFAE3)
      fold([point(0, -24), point(19, -2), point(0, 3)], 0xFFD686)
      fold([point(-36, -9), point(18, 9), point(-19, 9)], 0xFFB157)
      fold([point(36, -9), point(-19, 9), point(19, 9)], 0xFFDE7F)
    }
  }
  func background() {
    gradient([ink(0xB4E3FF), ink(0xE6F8FF), ink(0xFCF9E7)], point(0, -16), point(0, 370))
    cloud(-17, 104, 1.12)
    cloud(579, 78, 1.15)
    cloud(633, 147, 0.62)
    cloud(-38, 238, 0.65)
    for (x, y, r): (CGFloat, CGFloat, CGFloat) in [
      (58, 145, 13), (84, 114, 5), (621, 219, 11), (602, 245, 4), (232, 291, 6), (437, 301, 9),
      (262, 324, 3.5),
    ] { bubble(x, y, r) }
    shine(161, 61, 9, white)
    shine(539, 96, 8, white)
    shine(209, 46, 4, white)
    shine(597, 176, 8, ink(0xFFBC46))
    shine(99, 219, 6, ink(0xFFC850))
    shine(319, 245, 5, white)
    text("Install Drop", size: 40, weight: .heavy, baseline: 70, color: navy)
    text(
      "Drag the app into Applications.", size: 18, weight: .semibold, baseline: 103,
      color: ink(0x39658B))
    shine(209, 72, 9, ink(0xFFB32B))
    shine(467, 43, 10, ink(0xFFB32B))
    shine(483, 57, 5, white)
    // Only the arrow is painted here. Finder supplies both working icons.
    let arrow = CGMutablePath()
    arrow.move(to: point(268, 207))
    arrow.addCurve(to: point(409, 202), control1: point(312, 165), control2: point(373, 171))
    let blue = ink(0x3685D8)
    local {
      c.setLineDash(phase: 0, lengths: [3, 11])
      stroke(arrow, blue, 5.5)
    }
    let end = CGMutablePath()
    end.addLines(between: [point(406, 185), point(415, 206), point(392, 210)])
    stroke(end, blue, 6)
    wave(350, 7, 1.9, 0xADFFFF, 0x6DD9F4)
    friend(105, 350, 0.96, angle: 0.14)
    friend(567, 356, 0.79, pink: true, angle: -0.18)
    bubble(36, 312, 8)
    bubble(57, 281, 4.5)
    bubble(640, 307, 14)
    bubble(662, 269, 6)
    shine(166, 313, 10, ink(0xFFBD30))
    shine(515, 327, 8, white)
    wave(381, 10, 0.2, 0x72EBF6, 0x2AACEE)
    boat()
    wave(393, 8, 2.7, 0x42CBF3, 0x328AE9)
    for (x, y, r): (CGFloat, CGFloat, CGFloat) in [
      (42, 396, 5), (202, 374, 4), (286, 408, 6), (406, 390, 3), (478, 379, 5), (639, 410, 7),
    ] { bubble(x, y, r) }
    shine(119, 406, 6, white)
    shine(537, 394, 5, white)
    shine(235, 398, 4, white)
  }
}

for scale in [1, 2] {
  let art = Artwork(width: 684, height: 490, scale: CGFloat(scale))
  art.background()
  try art.save(scale == 1 ? "Lagoon" : "Lagoon@2x")
  for size in [16, 32, 128, 256, 512] {
    let disk = Artwork(width: 128, height: 128, scale: CGFloat(scale * size) / 128)
    disk.friend(64, 68, 1.04, angle: 0.08)
    try disk.save("Volume.iconset/icon_\(size)x\(size)" + (scale == 2 ? "@2x" : ""))
  }
}
