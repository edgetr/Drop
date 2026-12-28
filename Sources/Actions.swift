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
  func accepts(_ url: URL) -> Bool { accepts(FileKind(url)) }
  func accepts(_ kind: FileKind) -> Bool {
    if kind.folder { return group == "Files" }
    let type = kind.type
    let movie = type.conforms(to: .movie) || ["mkv", "webm", "avi", "m4v"].contains(kind.ext)
    let sound = type.conforms(to: .audio) || ["flac", "ogg", "opus"].contains(kind.ext)
    switch group {
    case "Images": return type.conforms(to: .image)
    case "PDF": return kind.ext == "pdf"
    case "Text":
      return type.conforms(to: .plainText) || ["md", "json", "csv", "log", "txt"].contains(kind.ext)
    case "Media":
      switch self {
      case .trim, .normalize: return sound || movie
      case .speech, .audio: return sound
      default: return movie
      }
    default: return true
    }
  }
  var hasOptions: Bool {
    ![.shrink, .normalize, .merge, .split, .organize, .inspect, .clean, .qr].contains(self)
  }
  var title: String { self == .frame ? "Add device frame" : rawValue }
  /// Shown as a tooltip.
  var tip: String {
    switch self {
    case .resize: return "Sets the longest side and keeps the proportions."
    case .compress: return "Saves a JPEG. Transparent areas become white."
    case .image: return "Animations become a still image. JPEG makes transparent areas white."
    case .ocr: return "Saves the words in the image as a text file."
    case .redact: return "Covers part of the image with black."
    case .trim: return "Saves video as MP4 and audio as M4A."
    case .gif: return "480 pixels wide, 12 frames per second."
    case .normalize: return "Evens out the volume. Video is saved as MP4."
    case .speech: return "Saves the speech as a text file."
    case .merge: return "Joins the PDFs in list order."
    case .organize: return "Copies the files into one folder per file type."
    case .rename: return "Numbers the copies in list order, such as Batch 001."
    case .inspect: return "Lists the total size and largest files in a text file."
    case .clean: return "Removes blank lines and extra spaces."
    default: return ""
    }
  }
  /// Shown in the editor, because the result can lose or reveal something.
  func caution(batch: Bool) -> String? {
    switch self {
    case .redact:
      return batch
        ? "The same area is covered in every image. Check each copy before sharing."
        : "Check the copy before sharing."
    case .reduce: return "The copy loses text search, links and forms."
    case .zip: return "Hidden files inside folders are included."
    default: return nil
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
  var renamePrefix: String? {
    let prefix = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !prefix.isEmpty, !prefix.hasPrefix("."), !prefix.contains(":"), !prefix.contains("/")
    else { return nil }
    return prefix
  }
  var resizeEdge: Int? {
    guard let edge = Int(value), (1...16000).contains(edge) else { return nil }
    return edge
  }
  var validSegment: Bool { start >= 0 && start.isFinite && duration > 0 && duration.isFinite }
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
    for step in recipe.steps {
      try Task.checkCancellation()
      let action = step.action
      for f in files {
        try f.require()
        guard action.accepts(f) else {
          throw Problem("\(action.title) doesn’t support \(f.lastPathComponent).")
        }
        if f.folder && vault.store.under(f) {
          throw Problem("This folder contains Drop’s working files. Select a smaller folder.")
        }
      }
      let dir = try vault.newFolder()
      report(action.title)
      switch action {
      case .zip, .organize, .inspect: files = [try await batch(action, files, dir)]
      case .merge: files = try pdf(step, files, dir)
      default:
        var next = [URL]()
        for (i, f) in files.enumerated() {
          try Task.checkCancellation()
          if files.count > 1 { report("\(action.title), \(i+1) of \(files.count)") }
          let out = try directory(dir.appendingPathComponent(String(i)))
          switch action.group {
          case "Images": next.append(try picture(step, f, out))
          case "PDF": next += try pdf(step, [f], out)
          case "Media": next.append(try await media(step, f, out))
          case "Text": next.append(try await text(step, f, out))
          default:
            guard let prefix = step.renamePrefix else {
              throw Problem("Choose a visible name without a slash or colon.")
            }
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
          report("Saving \(copies.count+1) of \(files.count)")
          copies.append(try Export.copy(f, to: dest))
        }
      } catch {
        if !copies.isEmpty {
          throw Export.Interrupted(
            saved: copies.count, remaining: Array(files.dropFirst(copies.count)),
            destination: dest, cause: error)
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
        "\(f.lastPathComponent)\n\(count) files, \(size(total)) on disk\n"
          + largest.map { "  \(size($0.1))  \($0.0)" }.joined(separator: "\n"))
    }
    let file = dir.appendingPathComponent("Storage.txt")
    try lines.joined(separator: "\n\n").write(to: file, atomically: true, encoding: .utf8)
    return file
  }
  func text(_ s: Step, _ f: URL, _ dir: URL) async throws -> URL {
    guard f.bytes <= 16_000_000, let input = try? String(contentsOf: f, encoding: .utf8) else {
      throw Problem("Use a plain text file under 16 MB.")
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
        guard let object = try? JSONSerialization.jsonObject(with: Data(input.utf8)) else {
          throw Problem(
            "Pretty JSON needs a valid JSON object or array. Check the file or choose another style."
          )
        }
        result = String(
          decoding: try JSONSerialization.data(
            withJSONObject: object, options: [.prettyPrinted, .sortedKeys]), as: UTF8.self)
      }
    case .translate:
      let source = Locale.Language(identifier: s.value)
      let target = Locale.Language(identifier: s.target)
      guard await LanguageAvailability().status(from: source, to: target) == .installed else {
        throw Problem(
          "This translation is unavailable. Download both languages in System Settings under Language & Region."
        )
      }
      result = try await TranslationSession(installedSource: source, target: target).translate(
        input
      ).targetText
    default:
      let url = dir.appendingPathComponent(f.stem + " QR.png")
      try writeImage(qrImage(input), url)
      return url
    }
    let out = dir.appendingPathComponent(f.stem + " " + s.action.rawValue + ".txt")
    try result.write(to: out, atomically: true, encoding: .utf8)
    return out
  }
}
