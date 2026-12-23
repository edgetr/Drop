import AppKit
import CoreImage
import PDFKit
import UniformTypeIdentifiers
import Vision

let renderer = CIContext(options: [.cacheIntermediates: false])
func qrImage(_ string: String) throws -> CGImage {
  guard !string.isEmpty, string.utf8.count < 2300,
    let code = CIFilter(
      name: "CIQRCodeGenerator",
      parameters: ["inputMessage": Data(string.utf8), "inputCorrectionLevel": "M"])?.outputImage
  else { throw Problem("Use a shorter, nonempty message for the QR code.") }
  let bounds = code.extent.insetBy(dx: -4, dy: -4)
  let image = code.composited(over: CIImage(color: .white).cropped(to: bounds)).transformed(
    by: CGAffineTransform(scaleX: 10, y: 10))
  guard let cg = renderer.createCGImage(image, from: image.extent) else {
    throw Problem("Couldn’t render the code.")
  }
  return cg
}
func writeImage(_ image: CGImage, _ url: URL, quality: Double = 0.92) throws {
  guard let type = UTType(filenameExtension: url.ext),
    let dest = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil)
  else { throw Problem("Unsupported output format.") }
  CGImageDestinationAddImage(
    dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
  guard CGImageDestinationFinalize(dest) else {
    throw Problem("Image export failed. Check available storage.")
  }
}
func sourceImage(_ url: URL, maxEdge: Int = 20000) throws -> CGImage {
  guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
    let info = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any],
    let w = info[kCGImagePropertyPixelWidth as String] as? Int,
    let h = info[kCGImagePropertyPixelHeight as String] as? Int,
    maxEdge < 20000 || (max(w, h) <= 20000 && Double(w) * Double(h) <= 80_000_000),
    let image = CGImageSourceCreateThumbnailAtIndex(
      src, 0,
      [
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceThumbnailMaxPixelSize: min(max(w, h), maxEdge),
      ] as CFDictionary)
  else { throw Problem("Choose a readable image up to 80 megapixels and 20,000 px per edge.") }
  return image
}
func canvas(_ w: Int, _ h: Int) throws -> CGContext {
  guard w > 0, h > 0, Double(w) * Double(h) < 130_000_000,
    let context = CGContext(
      data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
  else { throw Problem("Image too large to render.") }
  context.interpolationQuality = .high
  return context
}
func decorated(_ image: CGImage, _ step: Step) throws -> CGImage {
  let frame = step.action == .frame
  let redact = step.action == .redact
  let pad = redact ? 0 : max(8, max(image.width, image.height) / 9)
  let w = image.width + 2 * pad
  let h = image.height + 2 * pad
  let ctx = try canvas(w, h)
  let rect = CGRect(x: pad, y: pad, width: image.width, height: image.height)
  if !redact {
    let pair: [CGFloat]
    switch step.option {
    case "Sunset": pair = [1, 0.74, 0.44, 1, 0.79, 0.17, 0.46, 1]
    case "Graphite": pair = [0.36, 0.4, 0.46, 1, 0.08, 0.09, 0.15, 1]
    case "Pearl": pair = [1, 1, 1, 1, 0.76, 0.8, 0.86, 1]
    default: pair = [0.23, 0.9, 0.78, 1, 0.15, 0.24, 0.79, 1]
    }
    let grad = CGGradient(
      colorSpace: CGColorSpaceCreateDeviceRGB(), colorComponents: pair, locations: [0, 1], count: 2)!
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: h), end: CGPoint(x: w, y: 0), options: [])
    let corner = min(rect.width, rect.height) * (frame ? 0.1 : 0.035)
    let border = frame ? max(2, corner * 0.36) : 0
    func path(_ extra: CGFloat) -> CGPath {
      CGPath(
        roundedRect: rect.insetBy(dx: -extra, dy: -extra), cornerWidth: corner + extra,
        cornerHeight: corner + extra, transform: nil)
    }
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -CGFloat(pad) * 0.2), blur: CGFloat(pad) * 0.45)
    ctx.setFillColor(CGColor(gray: 0.7, alpha: 1))
    ctx.addPath(path(border * 1.12))
    ctx.fillPath()
    ctx.restoreGState()
    ctx.setFillColor(CGColor(gray: 0.06, alpha: 1))
    ctx.addPath(path(border))
    ctx.fillPath()
    ctx.addPath(path(0))
    ctx.clip()
  }
  ctx.draw(image, in: rect)
  if redact {
    let b = step.box.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    guard b.width > 0 && b.height > 0 else {
      throw Problem("Drag across the image to choose an area.")
    }
    ctx.setBlendMode(.copy)
    ctx.setShouldAntialias(false)
    ctx.setFillColor(CGColor(gray: 0, alpha: 1))
    ctx.fill(
      CGRect(
        x: rect.width * b.minX, y: rect.height * (1 - b.maxY), width: rect.width * b.width,
        height: rect.height * b.height
      ).integral)
  }
  guard let output = ctx.makeImage() else { throw Problem("Couldn’t create the image.") }
  return output
}
extension Engine {
  func picture(_ s: Step, _ file: URL, _ dir: URL) throws -> URL {
    var ext = "png"
    var image = try sourceImage(file)
    switch s.action {
    case .resize:
      guard let n = Int(s.value), (1...16000).contains(n) else {
        throw Problem("Choose a size from 1 to 16,000 pixels.")
      }
      let scale = Double(n) / Double(max(image.width, image.height))
      let w = max(1, Int((Double(image.width) * scale).rounded()))
      let h = max(1, Int((Double(image.height) * scale).rounded()))
      let ctx = try canvas(w, h)
      ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
      guard let result = ctx.makeImage() else { throw Problem("Resize failed.") }
      image = result
    case .compress: ext = "jpg"
    case .image: ext = s.option == "JPEG" ? "jpg" : s.option.lowercased()
    case .cutout:
      let request = VNGenerateForegroundInstanceMaskRequest()
      let handler = VNImageRequestHandler(cgImage: image)
      try handler.perform([request])
      guard let mask = request.results?.first, !mask.allInstances.isEmpty else {
        throw Problem("No subject found in this image.")
      }
      let buffer = try mask.generateMaskedImage(
        ofInstances: mask.allInstances, from: handler, croppedToInstancesExtent: false)
      let ci = CIImage(cvPixelBuffer: buffer)
      guard let result = renderer.createCGImage(ci, from: ci.extent) else {
        throw Problem("Couldn’t remove the background.")
      }
      image = result
    case .ocr:
      let request = VNRecognizeTextRequest()
      request.recognitionLevel = .accurate
      request.automaticallyDetectsLanguage = true
      try VNImageRequestHandler(cgImage: image).perform([request])
      let result = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(
        separator: "\n")
      guard !result.isEmpty else { throw Problem("No text found in this image.") }
      let out = dir.appendingPathComponent(file.stem + " OCR.txt")
      try result.write(to: out, atomically: true, encoding: .utf8)
      return out
    default: image = try decorated(image, s)
    }
    try Task.checkCancellation()
    if ext == "jpg" && ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo) {
      let ctx = try canvas(image.width, image.height)
      let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
      ctx.setFillColor(CGColor(gray: 1, alpha: 1))
      ctx.fill(rect)
      ctx.draw(image, in: rect)
      guard let opaque = ctx.makeImage() else { throw Problem("JPEG conversion failed.") }
      image = opaque
    }
    let suffix = s.action == .image ? "" : " " + s.action.rawValue
    let out = dir.appendingPathComponent(file.stem + suffix + "." + ext)
    try writeImage(image, out, quality: s.action == .image ? 0.93 : s.quality)
    return out
  }
  func pdf(_ s: Step, _ files: [URL], _ dir: URL) throws -> [URL] {
    let combined = PDFDocument()
    var outputs = [URL]()
    let name = files[0].stem
    func save(_ doc: PDFDocument, _ suffix: String) throws {
      let url = dir.appendingPathComponent(name + " " + suffix + ".pdf")
      guard doc.pageCount > 0, doc.write(to: url), PDFDocument(url: url)?.pageCount == doc.pageCount
      else { throw Problem("Couldn’t save PDF.") }
      outputs.append(url)
    }
    for f in files {
      guard let doc = PDFDocument(url: f), !doc.isLocked, doc.pageCount > 0 else {
        throw Problem("Can’t open this PDF. Make sure it is unlocked.")
      }
      var indices = Array(0..<doc.pageCount)
      if s.action == .pages {
        indices = []
        for spec in s.value.replacingOccurrences(of: " ", with: "").components(separatedBy: ",") {
          let parts = spec.components(separatedBy: "-")
          guard parts.count <= 2, let a = Int(parts[0]), let b = Int(parts.last!), a > 0, b >= a,
            b <= doc.pageCount, indices.count + b - a < 10000
          else { throw Problem("Invalid page range. This PDF has \(doc.pageCount) pages.") }
          indices += Array((a - 1)..<b)
        }
      }
      for i in indices {
        try Task.checkCancellation()
        try autoreleasepool {
          guard let page = doc.page(at: i)?.copy() as? PDFPage else {
            throw Problem("Unreadable page \(i+1).")
          }
          switch s.action {
          case .split:
            let single = PDFDocument()
            single.insert(page, at: 0)
            try save(single, "Page \(i+1)")
            return
          case .rotate: page.rotation = (page.rotation + (Int(s.option) ?? 90)) % 360
          case .reduce:
            let bounds = page.bounds(for: .mediaBox)
            let ratio = min(1, 1200 / max(bounds.width, bounds.height))
            let thumb = page.thumbnail(
              of: CGSize(width: bounds.width * ratio, height: bounds.height * ratio), for: .mediaBox
            )
            guard let raw = thumb.tiffRepresentation, let rep = NSBitmapImageRep(data: raw),
              let data = rep.representation(
                using: .jpeg, properties: [.compressionFactor: s.quality]),
              let img = NSImage(data: data), let flat = PDFPage(image: img)
            else { throw Problem("Couldn’t compress page \(i+1).") }
            combined.insert(flat, at: combined.pageCount)
            return
          default: break
          }
          combined.insert(page, at: combined.pageCount)
        }
      }
    }
    if s.action != .split { try save(combined, s.action.rawValue) }
    return outputs
  }
}
