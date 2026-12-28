import AppKit
import UniformTypeIdentifiers

let fm = FileManager.default
struct Problem: LocalizedError {
  let errorDescription: String?
  init(_ message: String) { errorDescription = message }
}
extension URL {
  var ext: String { pathExtension.lowercased() }
  var stem: String { deletingPathExtension().lastPathComponent }
  var folder: Bool { (try? resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
  var bytes: Int64 { Int64((try? resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
  var kind: UTType { FileKind(self).type }
  var shortPath: String { (path as NSString).abbreviatingWithTildeInPath }
  var present: Bool { fm.fileExists(atPath: path) }
  /// Identifies the current contents, so a kept image is dropped once its file is edited.
  var version: String? {
    var url = self
    url.removeAllCachedResourceValues()
    guard
      let v = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
      let date = v.contentModificationDate
    else { return nil }
    return "\(date.timeIntervalSinceReferenceDate) \(v.fileSize ?? 0) \(path)"
  }
  func under(_ parent: URL) -> Bool {
    let p = parent.resolvingSymlinksInPath().standardizedFileURL.path
    let s = resolvingSymlinksInPath().standardizedFileURL.path
    return s == p || s.hasPrefix(p == "/" ? "/" : p + "/")
  }
  func require() throws {
    guard present, fm.isReadableFile(atPath: path) else {
      throw Problem("Can’t read \(lastPathComponent). Check its location and permissions.")
    }
  }
}
/// What decides which actions a file supports. Check each distinct kind once instead of every file.
struct FileKind: Hashable {
  let ext: String
  let folder: Bool
  init(ext: String, folder: Bool = false) {
    self.ext = ext
    self.folder = folder
  }
  init(_ url: URL) {
    ext = url.ext
    folder = url.folder
  }
  var type: UTType { folder ? .folder : UTType(filenameExtension: ext) ?? .data }
}
func size(_ bytes: Int64) -> String {
  ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}
@discardableResult func directory(_ url: URL) throws -> URL {
  try fm.createDirectory(
    at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
  return url
}

struct Entry: Identifiable, Codable, Equatable {
  enum Payload: String, Codable { case file, text, link, image }
  var id = UUID()
  var url: URL
  var payload: Payload = .file
  var date = Date()
  var label: String?
  var convertedFormat: String?
  var title: String { label ?? url.lastPathComponent }
  func detail(storedInDrop: Bool) -> String {
    guard url.present else { return "File missing" }
    let description: String
    switch payload {
    case .link: description = "Web link"
    case .text: description = "Text"
    default: description = url.folder ? "Folder" : size(url.bytes)
    }
    return storedInDrop ? "\(description) · In Drop" : description
  }
  var historyDetail: String {
    "\(detail(storedInDrop: false)) · \(date.formatted(date: .numeric, time: .shortened))"
  }
  func matches(_ query: String) -> Bool {
    if title.localizedCaseInsensitiveContains(query) { return true }
    guard payload == .text || payload == .link else { return false }
    // A label holds the first 120 characters with newlines shown as spaces. A shorter one is the
    // whole text, so only a search for a newline still needs the file.
    if let label, label.unicodeScalars.count < Self.labelLength,
      query.rangeOfCharacter(from: .newlines) == nil
    {
      return false
    }
    return
      (try? String(contentsOf: url, encoding: .utf8).localizedCaseInsensitiveContains(query))
      ?? false
  }
  static let labelLength = 120
}
struct Shelf: Identifiable, Codable, Equatable {
  var id = UUID()
  var name = "Drop"
  var entries = [Entry]()
}
struct State: Codable {
  var shelves = [Shelf()]
  var history = [Entry]()
  var capture = false, paused = false, shake = true
  var retention = 7
  var exclusions = "Passwords, 1Password, Bitwarden, KeePass, LastPass"
  var destinations = [URL]()
  var recipes = [Recipe]()
  var shortcut = 0, historyShortcut = 1
}
struct Vault {
  let base: URL
  var store: URL { base.appendingPathComponent("Items") }
  var index: URL { base.appendingPathComponent("Collections.json") }
  func load() throws -> State {
    try directory(store)
    return index.present
      ? try JSONDecoder().decode(State.self, from: Data(contentsOf: index)) : State()
  }
  func save(_ state: State) throws {
    try JSONEncoder().encode(state).write(to: index, options: .atomic)
  }
  func newFolder() throws -> URL { try directory(store.appendingPathComponent(UUID().uuidString)) }
  func create(_ data: Data, name: String, payload: Entry.Payload = .file, label: String? = nil)
    throws -> Entry
  {
    guard !["", ".", ".."].contains(name), !name.contains("/"), !name.contains("\0") else {
      throw Problem("Invalid attachment name.")
    }
    let url = try newFolder().appendingPathComponent(name)
    try data.write(to: url, options: .withoutOverwriting)
    return Entry(url: url, payload: payload, label: label)
  }
  func prune(keeping entries: [Entry]) {
    // Delete only direct, UUID-named workspaces we own, after persisting the index.
    let owned = ((try? fm.contentsOfDirectory(at: store, includingPropertiesForKeys: nil)) ?? [])
      .filter { UUID(uuidString: $0.lastPathComponent) != nil }
    guard !owned.isEmpty else { return }
    let root = store.standardizedFileURL.pathComponents
    let paths = Set(
      entries.compactMap { item -> String? in
        let parts = item.url.standardizedFileURL.pathComponents
        return parts.starts(with: root) && parts.count > root.count ? parts[root.count] : nil
      })
    for dir in owned where !paths.contains(dir.lastPathComponent) {
      try? fm.removeItem(at: dir)
    }
  }
  static let types: [NSPasteboard.PasteboardType] = [.fileURL, .URL, .png, .tiff, .string]
  static func sensitive(_ board: NSPasteboard) -> Bool {
    let types = (board.types ?? []) + (board.pasteboardItems ?? []).flatMap { $0.types }
    return types.contains { type in
      [
        "concealed", "transient", "autogenerated", "password", "sensitive", "private", "keepass",
        "bitwarden",
      ].contains { type.rawValue.lowercased().contains($0) }
    }
  }
  /// One pasteboard item, read but not stored yet.
  enum Clip {
    case file(URL), text(String), image(NSBitmapImageRep), png(Data)
    var encoded: Clip? {
      guard case .image(let rep) = self else { return self }
      return rep.representation(using: .png, properties: [:]).map { .png($0) }
    }
  }
  func ingest(_ board: NSPasteboard) throws -> [Entry] {
    try add(read(board).compactMap(\.encoded))
  }
  func add(_ clips: [Clip]) throws -> [Entry] {
    try clips.compactMap { clip in
      switch clip {
      case .file(let url): return Entry(url: url)
      case .png(let data): return try create(data, name: "Snapshot.png", payload: .image)
      case .image: return nil
      case .text(let value):
        let link =
          (value.hasPrefix("https://") || value.hasPrefix("http://"))
          && !value.contains(where: { $0.isWhitespace })
        return try create(
          Data(value.utf8), name: link ? "Link.txt" : "Note.txt", payload: link ? .link : .text,
          label: String(value.prefix(Entry.labelLength)).replacingOccurrences(of: "\n", with: " "))
      }
    }
  }
  func read(_ board: NSPasteboard, automatic: Bool = false) -> [Clip] {
    if automatic && Self.sensitive(board) { return [] }
    var clips = [Clip]()
    for item in board.pasteboardItems ?? [] {
      if let path = item.string(forType: .fileURL), let url = URL(string: path), url.isFileURL {
        clips.append(.file(url))
      } else if let raw = item.data(forType: .png) ?? item.data(forType: .tiff),
        let rep = NSBitmapImageRep(data: raw)
      {
        clips.append(.image(rep))
      } else if let value = item.string(forType: .URL) ?? item.string(forType: .string),
        !value.isEmpty
      {
        if automatic
          && value.range(
            of:
              #"(?i)-----BEGIN .*PRIVATE KEY|(?:password|secret|token|api[_ -]?key)\s*[:=]|^(\d{4,8}|sk-\S+|gh[pousr]_\S+)$|://[^/\s]+:[^/\s]+@"#,
            options: .regularExpression) != nil
        {
          return []
        }
        clips.append(.text(value))
      }
    }
    return clips
  }
}

enum Export {
  // Only completed exclusive renames count. Keep the exact suffix, including
  // generated workflow results that aren't on the shelf yet.
  struct Interrupted: LocalizedError {
    let saved: Int
    let remaining: [URL]
    let destination: URL
    let cause: Error
    var errorDescription: String? {
      let reason: String
      switch cause {
      case is CancellationError: reason = "Saving cancelled."
      case is Problem, is Unconfirmed: reason = cause.localizedDescription
      default: reason = "Check file permissions and free space."
      }
      return
        "Saved \(saved) of \(saved + remaining.count) to \(destination.lastPathComponent). \(reason)"
    }
  }
  struct Unconfirmed: LocalizedError {
    var errorDescription: String? {
      "Couldn’t confirm the last copy. Check the destination before saving again."
    }
  }
  static func check(_ source: URL, _ dest: URL) throws {
    try source.require()
    guard dest.folder, fm.isWritableFile(atPath: dest.path) else {
      throw Problem("Choose a writable destination folder.")
    }
    guard !dest.under(source) else {
      throw Problem("Can’t copy a folder into itself. Choose a different destination.")
    }
  }
  static func publish(_ temp: URL, named name: String, to dest: URL) throws -> URL {
    guard !["", ".", ".."].contains(name), !name.contains("/"), !name.contains("\0") else {
      throw Problem("Invalid filename.")
    }
    let base = dest.appendingPathComponent(name)
    for i in 1...10000 {
      try Task.checkCancellation()
      var target = base
      if i > 1 {
        target = dest.appendingPathComponent("\(base.stem) \(i)")
        if !base.pathExtension.isEmpty { target.appendPathExtension(base.pathExtension) }
      }
      if renamex_np(temp.path, target.path, UInt32(RENAME_EXCL)) == 0 { return target }
      if errno != EEXIST { throw Unconfirmed() }
    }
    throw Problem("Too many copies named \(name).")
  }
  static func copy(_ source: URL, to dest: URL, name: String? = nil) throws -> URL {
    try check(source, dest)
    let temp = dest.appendingPathComponent(".drop-\(UUID())")
    defer { try? fm.removeItem(at: temp) }
    try fm.copyItem(at: source, to: temp)
    return try publish(temp, named: name ?? source.lastPathComponent, to: dest)
  }
}
