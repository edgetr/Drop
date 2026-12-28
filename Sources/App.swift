import AppIntents
import Carbon.HIToolbox
import Combine
import SwiftUI

let keyNames = ["⌃⌥D", "⌃⌥V", "⌃⌥S", "⌃⌥Space", "⌃⇧D", "⌃⇧V", "⌘⇧Space", "Off"]
struct Shake {
  var previous = CGPoint.zero, turn = CGPoint.zero, started = 0.0, lastFire = -5.0
  var flips = 0, direction = 0.0
  mutating func sample(_ point: CGPoint, time: Double) -> Bool {
    if time - started > 0.85 || time - lastFire < 1.4 {
      started = time
      turn = point
      previous = point
      flips = 0
      direction = 0
      return false
    }
    let dx = point.x - previous.x
    if direction == 0 {
      if abs(dx) > 10 {
        direction = dx.sign == .minus ? -1 : 1
        previous = point
      }
      return false
    }
    if dx * direction > 0 {
      previous = point
    } else if abs(dx) > 22 {
      if abs(turn.x - previous.x) > 32 { flips += 1 }
      turn = previous
      direction *= -1
      previous = point
      if flips >= 3 {
        lastFire = time
        return true
      }
    }
    return false
  }
}
class Floating: NSPanel {
  weak var table: ShelfTable?
  override var canBecomeKey: Bool { true }

  func focusItems() {
    guard let table, table.window === self, attachedSheet == nil else { return }
    makeFirstResponder(table)
  }
}
final class App: NSObject, NSApplicationDelegate {
  static var shared: App!
  static let menuBarSymbol = "square.stack.3d.up.fill"
  var panel: Floating!
  var item: NSStatusItem!
  var model: Model!
  let updates = Updates()
  private var clipboardTimer: Timer?
  private var recording: AnyCancellable?
  var hotKeys = [EventHotKeyRef]()
  var shake = Shake()
  var tests: URL?
  func applicationDidFinishLaunching(_ notification: Notification) {
    if let root = ProcessInfo.processInfo.environment["DROP_ISOLATED_TEST"],
      root.hasSuffix(".drop-test"), fm.fileExists(atPath: root + "/.fixture")
    {
      tests = URL(fileURLWithPath: root)
    }
    let base =
      tests
      ?? fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(
        "local.egesuren.Drop")
    model = Model(Vault(base: base))
    model.trimHistory()
    model.save()
    panel = Floating(
      contentRect: NSRect(x: 0, y: 0, width: 344, height: 232),
      styleMask: [.titled, .fullSizeContentView, .closable, .resizable, .nonactivatingPanel],
      backing: .buffered, defer: false)
    panel.title = "Drop"
    panel.titleVisibility = .hidden
    panel.titlebarAppearsTransparent = true
    for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
      panel.standardWindowButton(b)?.isHidden = true
    }
    panel.level = .floating
    panel.isFloatingPanel = true
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false
    panel.isMovableByWindowBackground = true
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    panel.minSize = NSSize(width: 318, height: 180)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    let host = NSHostingView(rootView: ShelfView(m: model).ignoresSafeArea(.container, edges: .top))
    host.sizingOptions = []
    panel.contentView = host
    model.refreshKeys = { [weak self] in self?.registerKeys() }
    model.reveal = { [weak self] history in self?.show(history: history) }
    buildMenu()
    fitContent()
    if tests != nil && !tests!.appendingPathComponent("live").present {
      show()
      Task { @MainActor in await self.verify() }
      return
    }
    if tests == nil { updates.start() }
    NSApp.servicesProvider = self
    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item.button?.image = NSImage(
      systemSymbolName: Self.menuBarSymbol, accessibilityDescription: "Drop")
    item.button?.target = self
    item.button?.action = #selector(status)
    item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    item.button?.toolTip = "Drop. Right-click for options."
    var type = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(
      GetApplicationEventTarget(),
      { _, event, _ in
        var key = EventHotKeyID()
        GetEventParameter(
          event, UInt32(kEventParamDirectObject), UInt32(typeEventHotKeyID), nil,
          MemoryLayout<EventHotKeyID>.size, nil, &key)
        App.shared.toggle(key.id == 2)
        return noErr
      }, 1, &type, nil, nil)
    registerKeys()
    if tests == nil {
      // macOS has no clipboard notification. Poll only while history is recording.
      recording = model.$state.map { $0.capture && !$0.paused }.removeDuplicates()
        .sink { [weak self] in self?.pollClipboard($0) }
    }
    Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
      self?.model.trimHistory()
    }.tolerance = 10
    NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [weak self] event in
      guard let self, self.model.state.shake, self.model.pane == nil,
        self.shake.sample(NSEvent.mouseLocation, time: event.timestamp),
        NSPasteboard(name: .drag).availableType(from: Vault.types) != nil
      else { return }
      self.show(drag: true)
    }
    NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
      guard let self, event.window === self.panel, self.model.pane == nil,
        self.panel.attachedSheet == nil
      else { return event }
      let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
      if let editor = self.panel.firstResponder as? NSTextView, editor.hasMarkedText() {
        return event
      }
      if modifiers.isEmpty, self.model.history, self.panel.firstResponder is NSTextView,
        event.keyCode == kVK_DownArrow || event.keyCode == kVK_Return,
        let first = self.model.visible.first
      {
        self.model.selection = [first.id]
        self.panel.focusItems()
        return nil
      }
      if modifiers.isEmpty, event.keyCode == kVK_Escape {
        if self.model.history && !self.model.query.isEmpty {
          self.model.query = ""
        } else {
          self.hide()
        }
        return nil
      }
      // A nonactivating panel may receive keys without its app menu being active.
      // Keep text editing and control activation with the actual first responder.
      if modifiers == .command, event.charactersIgnoringModifiers == "," {
        self.settings()
        return nil
      }
      if modifiers == .command, event.charactersIgnoringModifiers == "z",
        !(self.panel.firstResponder is NSTextView), self.model.availableShelfUndo != nil
      {
        self.model.undo()
        return nil
      }
      return event
    }
    show()
    if let tests {
      panel.setFrameOrigin(NSPoint(x: 760, y: 360))
      try? String(panel.windowNumber).write(
        to: tests.appendingPathComponent("window"), atomically: true, encoding: .utf8)
    }
  }
  private func pollClipboard(_ active: Bool) {
    clipboardTimer?.invalidate()
    clipboardTimer =
      !active
      ? nil
      : Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in
        let source = NSWorkspace.shared.frontmostApplication
        self?.model.monitor(
          .general, source: (source?.bundleIdentifier ?? "") + " " + (source?.localizedName ?? ""))
      }
  }
  // Expand downwards for more files, preserving a manually resized window.
  private var automaticHeight: CGFloat = 232
  func fitContent(workflow: Bool = false) {
    guard let panel, abs(panel.frame.height - automaticHeight) < 1, !panel.inLiveResize else {
      return
    }
    let count = model.shelf.entries.count
    let populatedHeight: CGFloat = 125 + 55 * CGFloat(min(count, 5)) + (workflow ? 30 : 0)
    let height: CGFloat = model.history ? 358 : (count == 0 ? 232 : populatedHeight)
    guard height != automaticHeight else { return }
    var frame = panel.frame
    frame.origin.y = max(panel.screen?.visibleFrame.minY ?? 0, frame.maxY - height)
    frame.size.height = height
    automaticHeight = height
    panel.setFrame(frame, display: true)
  }
  func registerKeys() {
    for key in hotKeys { UnregisterEventHotKey(key) }
    hotKeys = []
    model.keyIssue = ""
    let keys = [kVK_ANSI_D, kVK_ANSI_V, kVK_ANSI_S, kVK_Space, kVK_ANSI_D, kVK_ANSI_V, kVK_Space]
    for (i, index) in [model.state.shortcut, model.state.historyShortcut].enumerated()
    where keys.indices.contains(index) {
      var key: EventHotKeyRef?
      let mods = index < 4 ? controlKey | optionKey : (index == 6 ? cmdKey : controlKey) | shiftKey
      if RegisterEventHotKey(
        UInt32(keys[index]), UInt32(mods), EventHotKeyID(signature: 0x4472_6F70, id: UInt32(i + 1)),
        GetApplicationEventTarget(), 0, &key) == noErr, let key
      {
        hotKeys.append(key)
      } else {
        model.keyIssue = "\(keyNames[index]) is already in use. Choose another shortcut."
      }
    }
    if !model.keyIssue.isEmpty { model.toast("Shortcut already in use") }
  }
  func buildMenu() {
    let main = NSMenu()
    let app = NSMenu()
    let edit = NSMenu()
    main.addItem(withTitle: "Drop", action: nil, keyEquivalent: "").submenu = app
    main.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
    app.addItem(withTitle: "Add files…", action: #selector(addFiles), keyEquivalent: "o").target =
      self
    app.addItem(withTitle: "Settings…", action: #selector(settings), keyEquivalent: ",").target =
      self
    app.addItem(withTitle: "Hide Drop", action: #selector(hide), keyEquivalent: "w").target = self
    app.addItem(
      withTitle: "Quit Drop", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    for (name, sel, key) in [
      ("Undo", "undo:", "z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"),
      ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a"),
    ] {
      edit.addItem(withTitle: name, action: Selector(sel), keyEquivalent: key)
    }
    NSApp.mainMenu = main
  }
  @objc func addFiles() { if model.pane == nil { model.browse() } }
  @objc func undo(_ sender: Any?) { model.undo() }
  @objc func paste(_ sender: Any?) { model.receive(.general) }
  @objc func copy(_ sender: Any?) { model.copySelection() }
  @objc func selectAll(_ sender: Any?) { model.selection = Set(model.visible.map(\.id)) }
  @objc func hide() { panel.orderOut(nil) }
  @objc func settings() {
    show(history: model.history)
    // A menu bar command must not replace an editor, preview or active share.
    guard model.pane == nil else { return }
    model.pane = .settings
  }
  @objc func checkForUpdates() { updates.check() }
  @objc func status() {
    if NSApp.currentEvent?.type == .rightMouseUp {
      let menu = NSMenu()
      menu.addItem(
        withTitle: "Check for updates…", action: #selector(checkForUpdates), keyEquivalent: ""
      ).target = self
      menu.addItem(withTitle: "Settings…", action: #selector(settings), keyEquivalent: ",").target =
        self
      menu.addItem(
        withTitle: "Quit Drop", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
      item.menu = menu
      item.button?.performClick(nil)
      item.menu = nil
    } else {
      toggle(false)
    }
  }
  func toggle(_ history: Bool) {
    if panel.isVisible && model.history == history && model.pane == nil {
      hide()
    } else {
      show(history: history)
    }
  }
  func show(history: Bool = false, drag: Bool = false) {
    guard panel != nil else { return }
    if model.pane != nil {
      panel.makeKeyAndOrderFront(nil)
      return
    }
    if model.history != history { model.toggleHistory() }
    let p = NSEvent.mouseLocation
    if let rect = (NSScreen.screens.first { $0.frame.contains(p) } ?? NSScreen.main)?.visibleFrame {
      let w = panel.frame.width
      let h = panel.frame.height
      let x = min(max(rect.minX + 6, p.x - w * 0.5), rect.maxX - w - 6)
      let y = min(max(rect.minY + 6, p.y - h * 0.6), rect.maxY - h - 6)
      panel.setFrameOrigin(NSPoint(x: x, y: y))
    }
    if drag {
      panel.orderFrontRegardless()
    } else {
      NSApp.activate(ignoringOtherApps: true)
      panel.makeKeyAndOrderFront(nil)
      if !history && panel.firstResponder === panel { panel.focusItems() }
    }
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    show()
    return true
  }
  func application(_ application: NSApplication, open urls: [URL]) {
    DispatchQueue.main.async {
      self.model.add(urls.filter(\.isFileURL).map { Entry(url: $0) })
      self.show()
    }
  }
  @objc func collect(
    _ board: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>
  ) {
    show()
    model.receive(board)
  }
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    recording = nil
    pollClipboard(false)
    let task = model?.task
    // An image copied just before quitting still belongs in history, unless it was cleared.
    let capturing = model?.capturing.flatMap {
      $0.isCancelled || !model.state.capture ? nil : $0
    }
    guard task != nil || capturing != nil else { return .terminateNow }
    model.download.stop()
    task?.cancel()
    Task { @MainActor in
      await task?.value
      await capturing?.value
      sender.reply(toApplicationShouldTerminate: true)
    }
    return .terminateLater
  }
  func applicationWillTerminate(_ notification: Notification) {
    model.task?.cancel()
    model.download.stop()
    model.save()
  }
}
struct AddToShelf: AppIntent {
  static var title: LocalizedStringResource = "Add Files to Drop"
  static var openAppWhenRun = true
  @Parameter(title: "Files") var files: [IntentFile]
  @MainActor func perform() async throws -> some IntentResult {
    guard let m = App.shared?.model else { throw Problem("Open Drop and try again.") }
    let entries = try files.map { file in
      try m.vault.create(file.data, name: URL(fileURLWithPath: file.filename).lastPathComponent)
    }
    m.add(entries)
    m.reveal(false)
    return .result()
  }
}
struct ShowShelf: AppIntent {
  static var title: LocalizedStringResource = "Show Drop"
  static var openAppWhenRun = true
  @MainActor func perform() async throws -> some IntentResult {
    App.shared.show()
    return .result()
  }
}
@main enum Main {
  static func main() {
    let app = NSApplication.shared
    App.shared = App()
    app.delegate = App.shared
    app.setActivationPolicy(.accessory)
    app.run()
  }
}
