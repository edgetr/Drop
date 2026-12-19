import Foundation
import Translation
import UniformTypeIdentifiers

enum Action: String, CaseIterable, Codable, Identifiable {
  case resize = "Resize"
  case compress = "Compress image"
  case image = "Convert image"
  case cutout = "Remove background"
  case ocr = "Read text"
  case redact = "Redact"
  case backdrop = "Add background"
  case frame = "Device frame"
  case trim = "Trim"
  case video = "Convert video"
  case shrink = "Compress video"
  case extract = "Extract audio"
  case gif = "Make GIF"
  case audio = "Convert audio"
  case normalize = "Normalize audio"
  case speech = "Transcribe"
  case merge = "Merge PDFs"
  case split = "Split PDF"
  case reduce = "Compress PDF"
  case rotate = "Rotate PDF"
  case pages = "Extract pages"
  case zip = "Create ZIP"
  case organize = "Organize by type"
  case rename = "Batch rename"
  case inspect = "Inspect storage"
  case format = "Format text"
  case clean = "Clean text"
  case translate = "Translate"
  case qr = "Make QR code"
  var id: String { rawValue }
  var group: String {
    switch self {
    case .resize, .compress, .image, .cutout, .ocr, .redact, .backdrop, .frame: return "Images"
    case .trim, .video, .shrink, .extract, .gif, .audio, .normalize, .speech: return "Media"
    case .merge, .split, .reduce, .rotate, .pages: return "PDF"
    case .zip, .organize, .rename, .inspect: return "Files"
    default: return "Text"
    }
  }
  var choices: [String] {
    switch self {
    case .image: return ["PNG", "JPEG", "HEIC", "TIFF", "AVIF"]
    case .video: return ["MP4", "MOV", "WebM", "MKV"]
    case .audio, .extract: return ["M4A", "WAV", "MP3", "FLAC"]
    case .backdrop, .frame: return ["Ocean", "Sunset", "Graphite", "Pearl"]
    case .format: return ["Uppercase", "Lowercase", "Title Case", "Pretty JSON"]
    case .rotate: return ["90", "180", "270"]
    default: return []
    }
  }
  func accepts(_ url: URL) -> Bool {
    let type = url.kind
    let movie = type.conforms(to: .movie) || ["mkv", "webm", "avi", "m4v"].contains(url.ext)
    let sound = type.conforms(to: .audio) || ["flac", "ogg", "opus"].contains(url.ext)
    switch group {
    case "Images": return type.conforms(to: .image)
    case "PDF": return url.ext == "pdf"
    case "Text":
      return type.conforms(to: .plainText) || ["md", "json", "csv", "log", "txt"].contains(url.ext)
    case "Media":
      switch self {
      case .trim, .normalize: return sound || movie
      case .speech, .audio: return sound
      default: return movie
      }
    default: return true
    }
  }
  var tip: String {
    switch self {
    case .redact:
      return
        "Drag across the preview to burn a black rectangle into a flattened PNG. Check the result before sharing."
    case .image:
      return "Exports a single still. JPEG uses a white background for transparent pixels."
    case .compress: return "JPEG flattens transparency. Lower quality usually saves space."
    case .resize: return "Fit within this long edge, preserving proportions."
    case .speech: return "Uses installed on-device speech models. Enter a locale such as en_US."
    case .translate:
      return "Use language codes for an installed macOS translation pair, such as en and tr."
    case .trim: return "Enter start and duration in seconds. Movies export to MP4, audio to M4A."
    case .normalize: return "Target −16 LUFS. Movies keep their video stream and export to MP4."
    case .reduce:
      return
        "Renders pages into images. Text search, forms and interactive content are lost in the copy."
    case .rename: return "Copies are numbered in list order and keep their extensions."
    case .gif: return "480 px wide at 12 fps. Choose a short segment."
    case .pages: return "Enter page numbers in order, starting at 1. For example, 1-3,5."
    case .merge: return "Combines PDFs in list order."
    case .zip: return "Includes folder contents, including hidden files. Review before sharing."
    case .inspect:
      return "Reports allocated space, file count and largest files. Skips symbolic links."
    default: return "Creates new copies. Originals stay where they are."
    }
  }
}
struct Step: Codable, Equatable, Identifiable {
  var id = UUID()
  var action: Action
  var option: String
  var value = "", target = "tr"
  var quality = 0.76, start = 0.0, duration = 5.0
  var box = CGRect(x: 0.2, y: 0.37, width: 0.6, height: 0.22)
  init(_ action: Action) {
    self.action = action
    option = action.choices.first ?? ""
    switch action {
    case .resize: value = "1280"
    case .rename: value = "Batch"
    case .pages: value = "1"
    case .speech: value = Locale.current.identifier
    case .translate: value = "en"
    default: break
    }
  }
}
struct Recipe: Identifiable, Codable, Equatable {
  var id = UUID()
  var name = "New workflow"
  var steps = [Step]()
  var destination: URL?
}
struct Engine {
  let vault: Vault
  var report: (String) -> Void = { _ in }
  func run(_ recipe: Recipe, _ inputs: [URL]) async throws -> [URL] {
    var files = inputs
    guard !files.isEmpty else { throw Problem("Select at least one item.") }
    for (idx, step) in recipe.steps.enumerated() {
      try Task.checkCancellation()
      let action = step.action
      for f in files {
        try f.require()
        guard action.accepts(f) else {
          throw Problem("\(action.rawValue) doesn’t support \(f.lastPathComponent).")
        }
        if f.folder && vault.store.under(f) {
          throw Problem("This folder contains Drop’s working files. Select a smaller folder.")
        }
      }
      let dir = try vault.newFolder()
      let heading =
        recipe.steps.count == 1
        ? action.rawValue : "\(idx+1)/\(recipe.steps.count)  \(action.rawValue)"
      report(heading)
      switch action {
      case .zip, .organize, .inspect: files = [try await batch(action, files, dir)]
      case .merge: files = try pdf(step, files, dir)
      default:
        var next = [URL]()
        for (i, f) in files.enumerated() {
          try Task.checkCancellation()
          if files.count > 1 { report("\(heading)  ·  \(i+1) of \(files.count)") }
          let out = try directory(dir.appendingPathComponent(String(i)))
          switch action.group {
          case "Images": next.append(try picture(step, f, out))
          case "PDF": next += try pdf(step, [f], out)
          case "Media": next.append(try await media(step, f, out))
          case "Text": next.append(try await text(step, f, out))
          default:
            let prefix = step.value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !prefix.isEmpty, !prefix.hasPrefix("."), !prefix.contains(":"),
              !prefix.contains("/")
            else { throw Problem("Choose a visible name without a slash or colon.") }
            let suffix = f.pathExtension.isEmpty ? "" : "." + f.pathExtension
            next.append(
              try Export.copy(f, to: out, name: prefix + String(format: " %03d", i + 1) + suffix))
          }
        }
        files = next
      }
      for f in files where !f.folder && f.bytes == 0 && action.group != "Text" && action != .rename
      { throw Problem("The output was empty. Try a different format.") }
    }
    try Task.checkCancellation()
    if let dest = recipe.destination {
      guard !dest.under(vault.store) else {
        throw Problem("Choose a folder outside Drop’s temporary storage.")
      }
      for f in files { try Export.check(f, dest) }
      var copies = [URL]()
      do {
        for f in files {
          try Task.checkCancellation()
          report("Copying \(copies.count+1) of \(files.count)")
          copies.append(try Export.copy(f, to: dest))
        }
      } catch {
        if !copies.isEmpty {
          throw Problem(
            "\(copies.count) completed copies remain in \(dest.lastPathComponent). \(error.localizedDescription)"
          )
        }
        throw error
      }
      return copies
    }
    return files
  }
  func batch(_ action: Action, _ files: [URL], _ dir: URL) async throws -> URL {
    if action == .inspect { return try inspect(files, dir) }
    let staged = try directory(dir.appendingPathComponent(action == .zip ? "Archive" : "Organized"))
    for f in files {
      try Task.checkCancellation()
      let category = f.folder ? "Folders" : (f.ext.isEmpty ? "Other" : f.ext.uppercased())
      let dest =
        action == .zip
        ? staged
        : try directory(
          staged.appendingPathComponent(category == ".." || category == "." ? "Other" : category))
      _ = try Export.copy(f, to: dest)
    }
    if action == .organize { return staged }
    let archive = dir.appendingPathComponent("Archive.zip")
    defer { try? fm.removeItem(at: staged) }
    try await execute(
      URL(fileURLWithPath: "/usr/bin/zip"), ["-qry", archive.path, "."], cwd: staged)
    return archive
  }
  func inspect(_ files: [URL], _ dir: URL) throws -> URL {
    var lines = [String]()
    for f in files {
      var total: Int64 = 0
      var count = 0
      var largest = [(String, Int64)]()
      let keys: Set<URLResourceKey> = [
        .isRegularFileKey, .totalFileAllocatedSizeKey, .fileSizeKey, .isSymbolicLinkKey,
      ]
      func measure(_ file: URL) throws {
        try Task.checkCancellation()
        let v = try file.resourceValues(forKeys: keys)
        guard v.isRegularFile == true, v.isSymbolicLink != true else { return }
        let n = Int64(v.totalFileAllocatedSize ?? v.fileSize ?? 0)
        total += n
        count += 1
        largest.append((file.lastPathComponent, n))
        largest.sort { $0.1 > $1.1 }
        if largest.count > 10 { largest.removeLast() }
      }
      if f.folder {
        var failure: Error?
        guard
          let walk = fm.enumerator(
            at: f, includingPropertiesForKeys: Array(keys),
            errorHandler: { _, e in
              failure = e
              return false
            })
        else { throw Problem("Can’t inspect \(f.lastPathComponent).") }
        for case let file as URL in walk { try measure(file) }
        if let failure { throw failure }
      } else {
        try measure(f)
      }
      lines.append(
        "\(f.lastPathComponent) • \(count) files • \(size(total)) allocated\n"
          + largest.map { "  \(size($0.1))  \($0.0)" }.joined(separator: "\n"))
    }
    let file = dir.appendingPathComponent("Storage.txt")
    try lines.joined(separator: "\n\n").write(to: file, atomically: true, encoding: .utf8)
    return file
  }
  func text(_ s: Step, _ f: URL, _ dir: URL) async throws -> URL {
    guard f.bytes <= 16_000_000, let input = try? String(contentsOf: f, encoding: .utf8) else {
      throw Problem("Use a UTF-8 plain text file under 16 MB.")
    }
    var result = input
    switch s.action {
    case .clean:
      result = input.components(separatedBy: .newlines).map {
        $0.trimmingCharacters(in: .whitespaces)
      }.filter { !$0.isEmpty }.joined(separator: "\n")
    case .format:
      switch s.option {
      case "Uppercase": result = input.uppercased()
      case "Lowercase": result = input.lowercased()
      case "Title Case": result = input.capitalized
      default:
        let object = try JSONSerialization.jsonObject(with: Data(input.utf8))
        result = String(
          decoding: try JSONSerialization.data(
            withJSONObject: object, options: [.prettyPrinted, .sortedKeys]), as: UTF8.self)
      }
    case .translate:
      let source = Locale.Language(identifier: s.value)
      let target = Locale.Language(identifier: s.target)
      guard await LanguageAvailability().status(from: source, to: target) == .installed else {
        throw Problem(
          "Language pair unavailable. Install both languages in macOS Translation settings.")
      }
      result = try await TranslationSession(installedSource: source, target: target).translate(
        input
      ).targetText
    default:
      let url = dir.appendingPathComponent(f.stem + " QR.png")
      try writeImage(qrImage(input), url)
      return url
    }
    let out = dir.appendingPathComponent(f.stem + " • " + s.action.rawValue + ".txt")
    try result.write(to: out, atomically: true, encoding: .utf8)
    return out
  }
}
