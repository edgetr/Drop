import Accessibility
import AppIntents
import SwiftUI

enum Pane: Identifiable, Equatable {
  case editor, settings, share, preview
  var id: String { String(describing: self) }
}
final class Model: ObservableObject {
  let vault: Vault
  @Published var state: State {
    didSet {
      // A rapid resume must not accept an image from the previous recording session.
      if !state.capture || state.paused { capturing?.cancel() }
    }
  }
  @Published var history = false
  @Published var query = "" { didSet { matches = nil } }
  // Each redraw reads the results several times, and a search can open every saved text.
  private var matches: (query: String, history: [Entry], entries: [Entry])?
  // Clearing a shelf selection changes the action target to every file. Keep it
  // independent of searches, selection and deletion in clipboard history.
  @Published private var shelfSelection = Set<UUID>()
  @Published private var historySelection = Set<UUID>()
  var selection: Set<UUID> {
    get { history ? historySelection : shelfSelection }
    set {
      if history { historySelection = newValue } else { shelfSelection = newValue }
    }
  }
  @Published var pane: Pane? {
    // An open sheet shows its own error, so closing it also dismisses that error.
    didSet { if oldValue != nil && pane == nil { message = nil } }
  }
  @Published var draft = Recipe()
  // Finishing a task and dismissing its sheet can both save the library.
  // Neither write determines what was already published to another folder.
  @Published private var actionMessage: String?
  @Published private var libraryWarning: String?
  var message: String? {
    get {
      if let actionMessage, let libraryWarning { return actionMessage + "\n\n" + libraryWarning }
      return actionMessage ?? libraryWarning
    }
    set {
      actionMessage = newValue
      libraryWarning = nil
    }
  }
  struct Notice {
    let text: String
    let copies: [URL]
    let history: Bool
  }
  @Published var notice: Notice?
  @Published var busy = ""
  @Published var undoShelf: Shelf?
  // Keep the snapshot for Back to Drop, but never apply it to a history action.
  var availableShelfUndo: Shelf? { history ? nil : undoShelf }
  @Published var previewIndex = 0
  let download = Download()
  var task: Task<Void, Never>?
  var change = -1
  var capturing: Task<Void, Never>?
  var errorLoading = false
  var refreshKeys: () -> Void = {}
  var reveal: (Bool) -> Void = { _ in }
  var keyIssue = ""
  var toastWork: DispatchWorkItem?
  init(_ vault: Vault) {
    self.vault = vault
    do {
      state = try vault.load()
      // Preserve the 1.0 index format, flattening saved lists in their original order.
      var single = state.shelves.first ?? Shelf()
      single.name = "Drop"
      single.entries = state.shelves.flatMap(\.entries)
      state.shelves = [single]
    } catch {
      state = State()
      libraryWarning = Self.loadFailure
      errorLoading = true
    }
    download.onError = { [weak self] e in self?.message = e }
  }
  var shelf: Shelf {
    get { state.shelves[0] }
    set { state.shelves[0] = newValue }
  }
  var visible: [Entry] {
    if !history { return shelf.entries }
    if query.isEmpty { return state.history }
    if let matches, matches.query == query, matches.history == state.history {
      return matches.entries
    }
    let entries = state.history.filter { $0.matches(query) }
    matches = (query, state.history, entries)
    return entries
  }
  var picked: [Entry] { visible.filter { selection.contains($0.id) } }
  var shelfSelectionSummary: String? {
    guard !history, shelf.entries.count > 1 else { return nil }
    return selection.isEmpty ? "All \(shelf.entries.count) items" : "\(selection.count) selected"
  }
  var chosen: [Entry] { selection.isEmpty && !history ? visible : picked }
  var inputs: [URL] { chosen.map(\.url) }
  var actions: [Action] {
    let files = inputs
    let kinds = Set(files.map(FileKind.init))
    return Action.allCases.filter { op in
      !files.isEmpty && (op != .merge || files.count > 1) && kinds.allSatisfy(op.accepts)
    }
  }
  func toast(_ text: String, copies: [URL] = []) {
    notice = Notice(text: text, copies: copies, history: history)
    AccessibilityNotification.Announcement(text).post()
    toastWork?.cancel()
    let work = DispatchWorkItem { [weak self] in self?.notice = nil }
    toastWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + (copies.isEmpty ? 4 : 8), execute: work)
  }
  private static let loadFailure =
    "Couldn’t open the Drop library. Changes won’t persist. Save new files elsewhere before reopening Drop."

  @discardableResult func save() -> Bool {
    guard !errorLoading else {
      libraryWarning = Self.loadFailure
      return false
    }
    do {
      try vault.save(state)
      if libraryWarning != nil { libraryWarning = nil }
      if task == nil && !download.active {
        vault.prune(
          keeping: state.shelves.flatMap(\.entries) + state.history + (undoShelf?.entries ?? []))
      }
      return true
    } catch {
      libraryWarning = "Drop couldn’t save its library. Check free space and permissions before quitting."
      return false
    }
  }
  func add(_ items: [Entry], at row: Int? = nil) {
    guard !items.isEmpty else { return }
    notice = nil
    undoShelf = shelf
    history = false
    shelf.entries.insert(
      contentsOf: items, at: min(shelf.entries.count, max(0, row ?? shelf.entries.count)))
    selection = Set(items.map(\.id))
    save()
  }
  func addClipboard() {
    let items = picked.map { item in
      var e = item
      e.id = UUID()
      return e
    }
    add(items)
    toast("Added to Drop")
  }
  @discardableResult func receive(_ board: NSPasteboard, at row: Int? = nil) -> Bool {
    do {
      let entries = try vault.ingest(board)
      guard !entries.isEmpty else { throw Problem("Drop files, images, links or plain text here.") }
      add(entries, at: row)
      return true
    } catch {
      message = error.localizedDescription
      return false
    }
  }
  func remove(_ ids: Set<UUID>) {
    guard !ids.isEmpty else { return }
    notice = nil
    if history {
      state.history.removeAll { ids.contains($0.id) }
    } else {
      undoShelf = shelf
      shelf.entries.removeAll { ids.contains($0.id) }
    }
    selection.subtract(ids)
    save()
  }
  func reorder(_ ids: Set<UUID>, to row: Int) {
    guard !history else { return }
    var entries = shelf.entries
    entries.move(
      fromOffsets: IndexSet(entries.indices.filter { ids.contains(entries[$0].id) }),
      toOffset: min(entries.count, max(0, row)))
    guard entries != shelf.entries else { return }
    undoShelf = shelf
    shelf.entries = entries
    save()
  }
  func undo() {
    guard let previous = availableShelfUndo else { return }
    notice = nil
    shelf = previous
    selection = []
    undoShelf = nil
    save()
  }
  func copySelection(_ board: NSPasteboard = .general) {
    let items = chosen
    guard !items.isEmpty else { return }
    do {
      for e in items { try e.url.require() }
      let objects: [NSPasteboardWriting] = try items.map { e in
        if e.payload == .text || e.payload == .link {
          return try String(contentsOf: e.url, encoding: .utf8) as NSString
        }
        if e.payload == .image, let image = NSImage(contentsOf: e.url) { return image }
        return e.url as NSURL
      }
      board.clearContents()
      guard board.writeObjects(objects) else {
        throw Problem("Couldn’t copy these items together.")
      }
      change = board.changeCount
      toast("Copied")
    } catch { message = error.localizedDescription }
  }
  func trimHistory() {
    let before = state.history.count
    state.history.removeAll {
      $0.date < Date().addingTimeInterval(-86400 * Double(state.retention))
    }
    state.history = Array(state.history.prefix(200))
    if state.history.count != before {
      historySelection.formIntersection(state.history.map(\.id))
      save()
    }
  }
  func clearHistory() {
    capturing?.cancel()
    state.history = []
    historySelection = []
    query = ""
    save()
  }
  func monitor(_ board: NSPasteboard, source: String) {
    guard state.capture, !state.paused, capturing == nil else { return }
    let count = board.changeCount
    guard change != count else { return }
    defer { change = count }
    let excludes = state.exclusions.split(separator: ",").map {
      $0.trimmingCharacters(in: .whitespacesAndNewlines)
    }.filter { !$0.isEmpty }
    guard change >= 0, !excludes.contains(where: { source.localizedCaseInsensitiveContains($0) })
    else { return }
    let clips = vault.read(board, automatic: true)
    guard clips.contains(where: { if case .image = $0 { true } else { false } }) else {
      record(clips)
      return
    }
    // Encoding a large screenshot or photo would freeze the window.
    capturing = Task { @MainActor [self] in
      let encoded = await Task.detached(priority: .userInitiated) {
        clips.compactMap(\.encoded)
      }.value
      capturing = nil
      if !Task.isCancelled && state.capture { record(encoded) }
    }
  }
  private func record(_ clips: [Vault.Clip]) {
    do {
      let items = try vault.add(clips)
      if !items.isEmpty {
        state.history.insert(contentsOf: items, at: 0)
        trimHistory()
        save()
      }
    } catch { toast("Clipboard capture failed") }
  }
  func toggleHistory() {
    history.toggle()
    historySelection = []
    query = ""
    trimHistory()
  }
  func edit(_ action: Action? = nil) {
    draft = Recipe(steps: action.map { [Step($0)] } ?? [])
    pane = .editor
  }
  func saveDraft() {
    let previous = state.recipes
    notice = nil
    if let i = state.recipes.firstIndex(where: { $0.id == draft.id }) {
      state.recipes[i] = draft
    } else {
      state.recipes.append(draft)
    }
    guard save() else {
      state.recipes = previous
      if !errorLoading {
        message =
          "Workflow not saved. Check free space and permissions, then try Save workflow again."
      }
      return
    }
    pane = nil
    toast("Workflow saved")
  }
  func quickLook() {
    guard !chosen.isEmpty else { return }
    previewIndex = 0
    pane = .preview
  }
  func convert(_ option: Conversion, to format: String) {
    guard option.formats.contains(format) else { return }
    var step = Step(option.action)
    step.option = format
    run(Recipe(steps: [step]), sources: option.files)
  }

  func run(_ recipe: Recipe, shareSeconds: Double? = nil, sources: [URL]? = nil) {
    let urls = sources ?? inputs
    guard task == nil, !urls.isEmpty else { return }
    let editing = pane == .editor
    message = nil
    notice = nil
    busy = "Preparing…"
    let vault = vault
    task = Task(priority: .userInitiated) { @MainActor [self] in
      let engine = Engine(vault: vault) { progress in
        DispatchQueue.main.async { [weak self] in if self?.task != nil { self?.busy = progress } }
      }
      // Recovery may need staged workflow results. Prune only after handling the error.
      defer { self.finished() }
      do {
        if let shareSeconds {
          let result = try await engine.snapshot(urls)
          try Task.checkCancellation()
          if self.pane == .share {
            try self.download.start(snapshot: result, seconds: shareSeconds)
          }
        } else {
          let results = try await engine.run(recipe, urls)
          if editing { self.pane = nil }
          if let dest = recipe.destination {
            self.toast("Saved to \(dest.lastPathComponent)", copies: results)
          } else {
            let format = sources == nil ? nil : recipe.steps.first?.option
            self.add(results.map { Entry(url: $0, convertedFormat: format) })
            let total = results.reduce(Int64(0)) { $0 + $1.bytes }
            let compress =
              recipe.steps.count == 1
              && [.compress, .reduce, .shrink].contains(recipe.steps[0].action)
            let larger = compress && total >= urls.reduce(Int64(0)) { $0 + $1.bytes }
            if sources != nil {
              self.toast(results.count == 1 ? "Converted" : "\(results.count) converted")
            } else {
              self.toast(larger ? "Not smaller" : "Done")
            }
          }
        }
      } catch let failure as Export.Interrupted {
        if editing { self.pane = nil }
        self.recover(failure, recipe: recipe, inputs: urls)
      } catch let failure as Export.Unconfirmed {
        // Don't leave Return bound to another run when the copy may already exist.
        if editing { self.pane = nil }
        self.message = failure.localizedDescription
      } catch is CancellationError {
        if editing {
          self.message = "Cancelled. You can edit the steps and try again."
        } else {
          self.toast("Cancelled")
        }
      } catch {
        switch error {
        case is Problem: self.message = error.localizedDescription
        default:
          self.message =
            "Couldn’t finish. Check the files, permissions and free space, then try again."
        }
      }
    }
  }
  private func recover(_ failure: Export.Interrupted, recipe: Recipe, inputs: [URL]) {
    let summary = failure.localizedDescription
    if failure.cause is Export.Unconfirmed {
      message = summary
      return
    }
    guard !history, pane == nil, self.inputs == inputs else {
      message = summary + " Check the folder before saving more copies."
      return
    }
    if recipe.steps.isEmpty {
      // Use row order, not URL equality. The shelf can contain the same URL twice.
      selection = Set(chosen.dropFirst(failure.saved).map(\.id))
    } else {
      add(failure.remaining.map { Entry(url: $0) })
    }
    message = summary + " Only unsaved items are selected. Press ⌘S to save them."
  }
  func finished() {
    busy = ""
    task = nil
    if !save(), actionMessage == nil, let notice, !notice.copies.isEmpty {
      actionMessage = notice.text + "."
    }
  }
  func pickFolder(saving files: [URL] = [], _ callback: @escaping (URL) -> Void) {
    let p = NSOpenPanel()
    p.canChooseFiles = false
    p.canChooseDirectories = true
    p.canCreateDirectories = true
    if let file = files.first {
      p.message = files.count == 1
        ? "Save a copy of \(file.lastPathComponent)"
        : "Save copies of \(files.count) items"
      p.prompt = files.count == 1 ? "Save copy" : "Save copies"
    }
    p.level = .floating
    if p.runModal() == .OK, let url = p.url { callback(url) }
  }
  func browse() {
    let p = NSOpenPanel()
    p.canChooseDirectories = true
    p.allowsMultipleSelection = true
    p.level = .floating
    if p.runModal() == .OK { add(p.urls.map { Entry(url: $0) }) }
  }
}
