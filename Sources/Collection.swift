import AVFoundation
import SwiftUI

/// AppKit uses white labels on an emphasized selection, even with a light accent.
private final class ShelfRow: NSTableRowView {
  override func drawSelection(in dirtyRect: NSRect) {
    guard isEmphasized, let space = CGColorSpace(name: CGColorSpace.linearSRGB),
      let rgb = NSColor.selectedContentBackgroundColor.cgColor.converted(
        to: space, intent: .relativeColorimetric, options: nil)?.components
    else { return super.drawSelection(in: dirtyRect) }
    let luminance = 0.2126 * rgb[0] + 0.7152 * rgb[1] + 0.0722 * rgb[2]
    // Keep the accent hue and allow a little headroom above 4.5:1 against white.
    guard luminance > 0.16 else { return super.drawSelection(in: dirtyRect) }
    let scale = 0.16 / luminance
    let components = [rgb[0] * scale, rgb[1] * scale, rgb[2] * scale, 1]
    guard let fill = CGColor(colorSpace: space, components: components),
      let context = NSGraphicsContext.current?.cgContext
    else { return super.drawSelection(in: dirtyRect) }
    context.setFillColor(fill)
    NSBezierPath(roundedRect: bounds.insetBy(dx: 10, dy: 0), xRadius: 8, yRadius: 8).fill()
  }
}

final class ShelfTable: NSTableView {
  weak var model: Model?
  var focusChanged: (Bool) -> Void = { _ in }
  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    guard let panel = window as? Floating else { return }
    panel.table = self
    if model?.history == false && panel.firstResponder === panel { panel.focusItems() }
  }
  override func becomeFirstResponder() -> Bool {
    guard super.becomeFirstResponder() else { return false }
    focusChanged(true)
    return true
  }
  override func resignFirstResponder() -> Bool {
    guard super.resignFirstResponder() else { return false }
    focusChanged(false)
    return true
  }
  // Handle Edit → Undo before the window's text undo manager when the table has focus.
  @objc func undo(_ sender: Any?) { model?.undo() }
  override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
    if item.action == #selector(undo(_:)) { return model?.availableShelfUndo != nil }
    return super.validateUserInterfaceItem(item)
  }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
    if numberOfRows == 0 && model?.history == false { return true }
    return super.acceptsFirstMouse(for: event)
  }
  override func mouseDown(with event: NSEvent) {
    if numberOfRows == 0 && model?.history == false {
      model?.browse()
      return
    }
    super.mouseDown(with: event)
  }
  override func keyDown(with event: NSEvent) {
    guard let model else { return }
    guard event.modifierFlags.intersection([.command, .control]).isEmpty else {
      return super.keyDown(with: event)
    }
    switch event.keyCode {
    case 49, 36:
      if numberOfRows == 0 && !model.history { model.browse() } else { model.quickLook() }
    case 51, 117: model.remove(model.selection)
    case 125 where event.modifierFlags.contains(.option),
      126 where event.modifierFlags.contains(.option):
      if let first = selectedRowIndexes.first, let last = selectedRowIndexes.last {
        model.reorder(model.selection, to: event.keyCode == 126 ? first - 1 : last + 2)
      }
    default: super.keyDown(with: event)
    }
  }
  override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    if numberOfRows == 0 && model?.history == false { return .copy }
    return super.draggingEntered(sender)
  }
  override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
    if numberOfRows == 0 && model?.history == false { return .copy }
    return super.draggingUpdated(sender)
  }
  override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
    if numberOfRows == 0 && model?.history == false { return true }
    return super.prepareForDragOperation(sender)
  }
  override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    if numberOfRows == 0 && model?.history == false {
      return model?.receive(sender.draggingPasteboard) ?? false
    }
    return super.performDragOperation(sender)
  }
}
/// Rows are rebuilt on every list change. Keep their small previews so that only new or edited
/// files are decoded again.
enum Thumbnails {
  private static let cache: NSCache<NSString, NSImage> = {
    let cache = NSCache<NSString, NSImage>()
    cache.countLimit = 200
    return cache
  }()
  /// Shows a kept preview at once. Otherwise returns how to show and keep a new one.
  static func show(_ url: URL, in view: NSImageView) -> ((CGImage) -> Void)? {
    let key = url.version as NSString?
    if let key, let image = cache.object(forKey: key) {
      view.image = image
      return nil
    }
    return { [weak view] thumb in
      let image = NSImage(cgImage: thumb, size: .zero)
      if let key { cache.setObject(image, forKey: key) }
      view?.image = image
    }
  }
}
struct CollectionList: NSViewRepresentable {
  @ObservedObject var model: Model
  let focusChanged: (Bool) -> Void
  func makeCoordinator() -> Delegate { Delegate(model) }
  func makeNSView(context: Context) -> NSScrollView {
    let scroll = NSScrollView()
    let table = ShelfTable()
    table.model = model
    table.focusChanged = focusChanged
    table.headerView = nil
    table.backgroundColor = .clear
    table.rowHeight = 52
    table.intercellSpacing = NSSize(width: 0, height: 3)
    table.style = .inset
    table.allowsMultipleSelection = true
    table.verticalMotionCanBeginDrag = true
    let col = NSTableColumn(identifier: .init("Entries"))
    col.resizingMask = .autoresizingMask
    table.addTableColumn(col)
    table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
    table.delegate = context.coordinator
    table.dataSource = context.coordinator
    table.doubleAction = #selector(Delegate.preview)
    table.target = context.coordinator
    table.registerForDraggedTypes(Vault.types)
    table.setDraggingSourceOperationMask(.copy, forLocal: false)
    table.setDraggingSourceOperationMask([.copy, .move], forLocal: true)
    table.setAccessibilityLabel("Drop items")
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.documentView = table
    table.autoresizingMask = [.width, .height]
    return scroll
  }
  func updateNSView(_ scroll: NSScrollView, context: Context) {
    guard let table = scroll.documentView as? ShelfTable else { return }
    let d = context.coordinator
    let entries = model.visible
    d.syncing = true
    defer { d.syncing = false }
    let prompt = entries.isEmpty && !model.history
    table.toolTip = prompt ? "Click to choose files or paste with ⌘V" : nil
    table.setAccessibilityLabel(
      prompt
        ? "Drop files here. Press Command O to choose files or Command V to paste. Reopen Drop from the stack in the menu bar."
        : model.history ? "Clipboard history" : "Drop items")
    // The same table shows both lists. A fresh search starts at its first result,
    // while Back should return to the exact part of the shelf we left.
    let query = model.history ? model.query : nil
    let switching = (query == nil) != (d.query == nil)
    let resetHistory = model.history && query != d.query
    if switching && model.history {
      d.shelfPosition = (d.entries, table.visibleRect.origin)
    }
    d.query = query
    let updated = switching || d.entries != entries
    if updated {
      d.entries = entries
      table.reloadData()
    }
    let index = IndexSet(entries.indices.filter { model.selection.contains(entries[$0].id) })
    if index != table.selectedRowIndexes {
      table.selectRowIndexes(index, byExtendingSelection: false)
    }
    if resetHistory {
      table.scroll(.zero)
    } else if !model.history, let previous = d.shelfPosition, previous.entries == entries {
      table.scroll(previous.origin)
    } else if updated, let first = index.first, let last = index.last {
      // Keep the whole converted batch in view when it fits.
      let batch = table.rect(ofRow: first).union(table.rect(ofRow: last))
      if batch.height <= table.visibleRect.height {
        table.scrollToVisible(batch)
      } else {
        table.scrollRowToVisible(first)
      }
    }
    // Adding from history changes the shelf. Keep the new selection in view instead.
    if !model.history { d.shelfPosition = nil }
  }
  final class Delegate: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    var entries = [Entry](), syncing = false
    var query: String?
    var shelfPosition: (entries: [Entry], origin: NSPoint)?
    let model: Model
    init(_ model: Model) { self.model = model }
    @objc func preview() { model.quickLook() }
    func numberOfRows(in tableView: NSTableView) -> Int { entries.count }
    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
      ShelfRow()
    }
    func tableViewSelectionDidChange(_ notification: Notification) {
      guard !syncing, let t = notification.object as? NSTableView else { return }
      model.selection = Set(
        t.selectedRowIndexes.compactMap { $0 < entries.count ? entries[$0].id : nil })
    }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int)
      -> NSView?
    {
      let e = entries[row]
      let cell = NSTableCellView()
      let image = NSImageView()
      let title = NSTextField(labelWithString: e.title)
      let storedInDrop = !model.history && e.url.under(model.vault.store)
      let detail = NSTextField(
        labelWithString: model.history ? e.historyDetail : e.detail(storedInDrop: storedInDrop))
      let remove = NSButton(
        image: NSImage(
          systemSymbolName: "xmark.circle", accessibilityDescription: "Remove \(e.title)")!,
        target: self, action: #selector(deleteRow(_:)))
      remove.setAccessibilityLabel("Remove \(e.title)")
      remove.isBordered = false
      remove.tag = row
      remove.contentTintColor = .secondaryLabelColor
      remove.toolTip =
        model.history
        ? "Remove from clipboard history"
        : storedInDrop
          ? "Remove. This copy is deleted unless you save it first."
          : "Remove. The original stays in place."
      image.image = NSWorkspace.shared.icon(forFile: e.url.path)
      image.imageScaling = .scaleProportionallyUpOrDown
      if e.payload == .link {
        image.image = NSImage(
          systemSymbolName: "link.circle.fill", accessibilityDescription: "Link")
        image.contentTintColor = .systemBlue
      } else if e.url.kind.conforms(to: .image) {
        if let show = Thumbnails.show(e.url, in: image) {
          DispatchQueue.global(qos: .userInitiated).async {
            if let thumb = try? sourceImage(e.url, maxEdge: 88) {
              DispatchQueue.main.async { show(thumb) }
            }
          }
        }
      } else if Action.video.accepts(e.url) && e.url.present,
        let show = Thumbnails.show(e.url, in: image)
      {
        Task { @MainActor in
          let generator = AVAssetImageGenerator(asset: AVURLAsset(url: e.url))
          generator.appliesPreferredTrackTransform = true
          generator.maximumSize = CGSize(width: 88, height: 88)
          if let frame = try? await generator.image(at: .zero) { show(frame.image) }
        }
      }
      title.font = .systemFont(ofSize: 13, weight: .medium)
      title.lineBreakMode = .byTruncatingMiddle
      detail.font = .systemFont(ofSize: 11)
      if !e.url.present { detail.textColor = .systemRed }
      for v in [image, title, detail, remove] as [NSView] {
        cell.addSubview(v)
        v.translatesAutoresizingMaskIntoConstraints = false
      }
      cell.textField = title
      cell.imageView = image
      cell.toolTip = e.url.path
      NSLayoutConstraint.activate([
        image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 7),
        image.widthAnchor.constraint(equalToConstant: 36),
        image.heightAnchor.constraint(equalToConstant: 36),
        image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        title.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 11),
        title.topAnchor.constraint(equalTo: cell.topAnchor, constant: 8),
        title.trailingAnchor.constraint(equalTo: remove.leadingAnchor, constant: -6),
        detail.leadingAnchor.constraint(equalTo: title.leadingAnchor),
        detail.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 2),
        detail.trailingAnchor.constraint(equalTo: title.trailingAnchor),
        remove.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -7),
        remove.widthAnchor.constraint(equalToConstant: 24),
        remove.heightAnchor.constraint(equalToConstant: 24),
        remove.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
      ])
      return cell
    }
    @objc func deleteRow(_ button: NSButton) {
      if button.tag < entries.count { model.remove([entries[button.tag].id]) }
    }
    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int)
      -> NSPasteboardWriting?
    {
      let e = entries[row]
      guard e.url.present else { return nil }
      let item = NSPasteboardItem()
      item.setString(e.url.absoluteString, forType: .fileURL)
      if e.payload == .link || e.payload == .text,
        let text = try? String(contentsOf: e.url, encoding: .utf8)
      {
        item.setString(text, forType: .string)
        if e.payload == .link { item.setString(text, forType: .URL) }
      }
      return item
    }
    func tableView(
      _ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int,
      proposedDropOperation op: NSTableView.DropOperation
    ) -> NSDragOperation {
      guard !model.history else { return [] }
      tableView.setDropRow(max(0, row), dropOperation: .above)
      return (info.draggingSource as? NSTableView) === tableView ? .move : .copy
    }
    func tableView(
      _ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int,
      dropOperation: NSTableView.DropOperation
    ) -> Bool {
      if (info.draggingSource as? NSTableView) === tableView {
        model.reorder(model.selection, to: row)
        return true
      }
      return model.receive(info.draggingPasteboard, at: row)
    }
  }
}
