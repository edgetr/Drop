import Quartz
import SwiftUI

let ocean = Color(red: 0.05, green: 0.46, blue: 0.78)
struct Glyph: View {
  let name: String, title: String, act: () -> Void
  init(_ symbol: String, _ label: String, _ action: @escaping () -> Void) {
    name = symbol
    title = label
    act = action
  }
  var body: some View {
    Button(action: act) {
      Image(systemName: name).frame(width: 23, height: 25).contentShape(Rectangle())
    }.buttonStyle(.borderless).foregroundStyle(.primary).help(title).accessibilityLabel(title)
  }
}
struct DropPrompt: View {
  var body: some View {
    ViewThatFits(in: .vertical) {
      VStack(spacing: 12) {
        ZStack {
          tile("play.fill", 15, Color(red: 0.49, green: 0.37, blue: 0.93), offset: 6)
            .rotationEffect(.degrees(12)).offset(x: 16, y: -3)
          tile("photo.fill", 24, Color(red: 0.08, green: 0.53, blue: 0.94), offset: 0)
            .rotationEffect(.degrees(-10)).offset(x: -14, y: 3)
        }.frame(width: 86, height: 50).accessibilityHidden(true)
        instructions
      }.padding(.vertical, 12)
      instructions
    }
  }
  private var instructions: some View {
    VStack(spacing: 4) {
      Text("Drop files here").font(.system(size: 15, weight: .semibold, design: .rounded))
      Text("Click or press ⌘O to browse, ⌘V to paste")
      Text("Reopen Drop from \(Image(systemName: App.menuBarSymbol)) in the menu bar")
    }.font(.callout)
  }
  private func tile(_ symbol: String, _ size: CGFloat, _ color: Color, offset: CGFloat)
    -> some View
  {
    RoundedRectangle(cornerRadius: 9).fill(color)
      .strokeBorder(.white.opacity(0.45), lineWidth: 1)
      .overlay {
        Image(systemName: symbol).font(.system(size: size)).foregroundStyle(.white)
          .offset(x: offset)
      }.frame(width: 48, height: 42)
  }
}

struct ShelfView: View {
  @ObservedObject var m: Model
  @Environment(\.accessibilityReduceMotion) var reduce
  @FocusState var search: Bool
  @State private var tableFocused = false
  @State private var workflows: WorkflowMatches?
  var body: some View {
    let request = m.workflowRequest
    let showWorkflow = request != nil && workflows != nil
    let options = m.history ? [] : Conversion.options(for: m.inputs)
    VStack(spacing: 0) {
      HStack(spacing: 10) {
        if m.history {
          Glyph("chevron.left", "Back to Drop") { m.toggleHistory() }
        } else {
          Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 27, height: 27)
            .accessibilityHidden(true)
        }
        Text(m.history ? "Clipboard history" : "Drop").font(.system(size: 15, weight: .semibold))
        if let notice = m.notice, notice.history == m.history {
          if notice.copies.isEmpty {
            Text(notice.text).foregroundStyle(.secondary).font(.caption).lineLimit(1)
          } else {
            savedStatus(notice)
          }
        } else if let summary = m.shelfSelectionSummary {
          Text(summary).font(.caption).foregroundStyle(.secondary)
        }
        Spacer(minLength: 2)
        if !m.history && !m.shelf.entries.isEmpty {
          Glyph("plus", "Add files") { m.browse() }
        }
        menu(options)
        Glyph("xmark", "Hide Drop") { App.shared.hide() }
          .help("Hide Drop. Click the stack in the menu bar to show it again.")
      }.padding(.horizontal, 13).frame(height: showWorkflow ? 42 : 46)
      if m.history && (m.state.capture || !m.state.history.isEmpty) {
        HStack {
          TextField("Search clipboard history", text: $m.query).textFieldStyle(.roundedBorder)
            .accessibilityLabel("Search clipboard history")
            .accessibilityHint("Press Down Arrow to select the first result.")
            .focused($search).onChange(of: m.query) {
              guard m.history else { return }
              m.selection = []
              if m.query.isEmpty { search = true }
            }
          if m.state.capture {
            Button {
              m.state.paused.toggle()
              m.change = -1
              m.save()
            } label: {
              Text(m.state.paused ? "Resume" : "Pause").frame(width: 56)
            }.tint(.primary)
          }
        }.padding([.horizontal, .bottom], 10)
          .task {
            await Task.yield()
            search = true
          }
      }
      ZStack {
        let empty = m.visible.isEmpty
        RoundedRectangle(cornerRadius: 14).fill(.background.opacity(0.40))
        CollectionList(model: m) { focused in
          // AppKit may assign focus while SwiftUI is installing the table.
          DispatchQueue.main.async { tableFocused = focused }
        }
        if empty {
          if m.history {
            VStack(spacing: 12) {
              Text(
                m.state.capture || !m.state.history.isEmpty
                  ? (m.query.isEmpty ? "No recent copies" : "No matches")
                  : "Clipboard history is off"
              ).foregroundStyle(.secondary)
              if !m.state.capture {
                Button("Open settings") { m.pane = .settings }.buttonStyle(.borderedProminent)
                  .controlSize(.large)
              }
            }
          } else {
            DropPrompt().allowsHitTesting(false).accessibilityHidden(true)
          }
        }
      }
      .clipShape(RoundedRectangle(cornerRadius: 14))
      .overlay {
        if tableFocused && m.pane == nil {
          RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.75), lineWidth: 2)
            .allowsHitTesting(false).accessibilityHidden(true)
        } else if m.visible.isEmpty && !m.history {
          RoundedRectangle(cornerRadius: 14).strokeBorder(
            .secondary.opacity(0.32), style: StrokeStyle(lineWidth: 1, dash: [5, 4])
          ).allowsHitTesting(false)
        }
      }
      .padding(.horizontal, 10)
      if showWorkflow, let workflows {
        workflowRow(workflows)
          .id(workflows.id)
          .padding(.horizontal, 14).padding(.top, 4)
          .disabled(
            workflows.request != request || m.task != nil || m.pane != nil || m.message != nil)
      }
      footer(options).padding(.horizontal, 12).padding(.top, showWorkflow ? 4 : 10)
        .controlSize(.large)
    }.padding(.bottom, 10).background(.ultraThinMaterial).tint(ocean)
      .task(id: request) {
        let results = await request?.matches()
        guard !Task.isCancelled else { return }
        workflows = results
      }
      .onChange(of: showWorkflow) { App.shared.fitContent(workflow: showWorkflow) }
      .onChange(of: m.shelf.entries.count) { old, new in
        App.shared.fitContent(workflow: showWorkflow)
        if new > old && !m.history && m.pane == nil { App.shared.panel.focusItems() }
      }
      .onChange(of: m.history) {
        App.shared.fitContent(workflow: showWorkflow)
        if !m.history { App.shared.panel.focusItems() }
      }
      .animation(reduce ? nil : .easeOut(duration: 0.15), value: m.history)
      .animation(reduce ? nil : .easeOut(duration: 0.15), value: m.visible.isEmpty)
      .sheet(
        item: $m.pane,
        onDismiss: {
          m.download.stop()
          m.save()
        }
      ) { pane in
        Group {
          switch pane {
          case .editor: Editor(m: m)
          case .settings: Preferences(m: m)
          case .share: ShareSheet(m: m, d: m.download)
          case .preview: PreviewSheet(m: m)
          }
        }.tint(ocean)
      }
      .alert(
        m.message ?? "",
        isPresented: Binding(
          get: { m.message != nil && m.pane == nil }, set: { if !$0 { m.message = nil } })
      ) {
        Button("OK") { m.message = nil }
      }
  }

  private func workflowRow(_ workflows: WorkflowMatches) -> some View {
    let request = workflows.request
    let recipe = workflows.first
    let destination = recipe.destination?.shortPath ?? "Drop"
    let summary = "Run \(recipe.name) on \(request.scope). Save to \(destination)"
    let steps = recipe.steps.map { $0.action.title }.joined(separator: " → ")
    let cautions = recipe.steps.compactMap { $0.action.caution(batch: request.items.count > 1) }
    return HStack(spacing: 6) {
      Button {
        if let event = NSApp.currentEvent {
          if event.type == .keyDown && event.isARepeat { return }
          if event.type == .leftMouseUp && event.clickCount > 1 { return }
        }
        m.runWorkflow(recipe, from: workflows)
      } label: {
        HStack(spacing: 8) {
          Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(.tint)
          VStack(alignment: .leading, spacing: 1) {
            Text(recipe.name).font(.system(size: 13, weight: .medium))
            HStack(spacing: 4) {
              Text(request.scope)
              Image(systemName: "arrow.right")
              if recipe.destination != nil { Image(systemName: "folder") }
              Text(recipe.destination?.lastPathComponent ?? "Drop")
            }.font(.caption).foregroundStyle(.secondary)
          }.lineLimit(1).truncationMode(.middle)
          Spacer(minLength: 0)
          Text("⌘1").font(.callout).foregroundStyle(.secondary).fixedSize()
        }.frame(height: 36).contentShape(Rectangle())
      }
      .buttonStyle(.borderless).foregroundStyle(.primary)
      .keyboardShortcut("1")
      .help(([summary + " (⌘1)", steps] + cautions).joined(separator: "\n"))
      .accessibilityLabel(summary)
      if !workflows.others.isEmpty {
        Menu {
          Section("Run on \(request.scope)") {
            ForEach(workflows.others) { other in
              Button("\(other.name) → \(other.destination?.shortPath ?? "Drop")") {
                m.runWorkflow(other, from: workflows)
              }
            }
          }
        } label: {
          Image(systemName: "chevron.down").frame(width: 24, height: 28).contentShape(Rectangle())
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tint(.primary)
          .help("More matching workflows").accessibilityLabel("More matching workflows")
      }
    }
  }

  private func savedStatus(_ notice: Model.Notice) -> some View {
    let copies = notice.copies
    let name = copies.count == 1 ? copies[0].lastPathComponent : "\(copies.count) items"
    return HStack(spacing: 4) {
      ViewThatFits(in: .horizontal) {
        Text(notice.text).fixedSize()
        Text("Saved")
      }.foregroundStyle(.secondary)
      Button {
        NSWorkspace.shared.activateFileViewerSelecting(copies)
      } label: {
        Image(systemName: "magnifyingglass").frame(width: 24, height: 24).contentShape(Rectangle())
      }.buttonStyle(.borderless)
        .help("\(notice.text). Show \(name) in Finder")
        .accessibilityLabel("Show \(name) in Finder")
    }.font(.callout).lineLimit(1)
  }

  private func saveFiles() {
    let files = m.inputs
    m.pickFolder(saving: files) { url in m.run(Recipe(destination: url), sources: files) }
  }

  @ViewBuilder private func footer(_ options: [Conversion]) -> some View {
    if !m.busy.isEmpty {
      HStack {
        ProgressView().controlSize(.small).accessibilityHidden(true)
        Text(m.busy).lineLimit(1)
        Spacer()
        Button("Cancel") { m.task?.cancel() }.keyboardShortcut(".").tint(.primary)
      }
    } else if m.history {
      if !m.state.history.isEmpty {
        HStack {
          Button("Copy") { m.copySelection() }.tint(.primary)
          Spacer()
          Button("Add to Drop") { m.addClipboard() }.buttonStyle(.borderedProminent)
            .keyboardShortcut(.return, modifiers: .command)
        }.disabled(m.picked.isEmpty)
      }
    } else if !m.shelf.entries.isEmpty {
      controls(options)
    }
  }

  @ViewBuilder private func controls(_ options: [Conversion]) -> some View {
    HStack {
      if let option = options.first, options.count == 1, option.files.count == m.inputs.count,
        let format = option.formats.first
      {
        if let saved = m.chosen.first?.convertedFormat,
          m.chosen.allSatisfy({ $0.convertedFormat == saved })
        {
          Menu("Convert") { formats(option) }.fixedSize().menuStyle(.button).tint(.primary)
          Spacer()
          Button("Save \(saved)…", action: saveFiles).keyboardShortcut("s")
            .buttonStyle(.borderedProminent).help("Save copies to a folder")
        } else {
          saveButton
          Spacer()
          Button("Convert to \(format)") { m.convert(option, to: format) }
            .keyboardShortcut(.return, modifiers: .command)
            .buttonStyle(.borderedProminent)
          if option.formats.count > 1 {
            Menu {
              formats(option)
            } label: {
              // The hidden text gives this the same height as the buttons beside it.
              Text(" ").overlay { Image(systemName: "chevron.down") }
            }.fixedSize().menuStyle(.button).menuIndicator(.hidden).tint(.primary)
              .help("Choose another format").accessibilityLabel("Choose another format")
          }
        }
      } else if !options.isEmpty {
        saveButton
        Spacer()
        Menu("Convert") {
          ForEach(options) { option in
            Section(option.title) { formats(option) }
          }
        }.fixedSize().menuStyle(.button).buttonStyle(.borderedProminent)
      } else {
        saveButton
        Spacer()
        Menu("Actions") { tools }.fixedSize().menuStyle(.button).buttonStyle(.borderedProminent)
      }
    }
  }

  private var saveButton: some View {
    Button(m.selection.isEmpty && m.shelf.entries.count > 1 ? "Save all…" : "Save…", action: saveFiles)
      .help("Save copies to a folder")
      .keyboardShortcut("s").tint(.primary)
  }

  private func formats(_ option: Conversion) -> some View {
    ForEach(option.formats, id: \.self) { format in
      Button(format) { m.convert(option, to: format) }
    }
  }

  @ViewBuilder var tools: some View {
    let applicable = m.actions
    ForEach(["Images", "Media", "PDF", "Text", "Files"], id: \.self) { group in
      let actions = applicable.filter { $0.group == group }
      if !actions.isEmpty {
        Section(group) {
          ForEach(actions) { a in Button(a.title) { m.edit(a) }.help(a.tip) }
        }
      }
    }
  }

  private func menu(_ options: [Conversion]) -> some View {
    Menu {
      if !m.history {
        Button("Add files…") { m.browse() }.keyboardShortcut("o")
        Button("Paste") { m.receive(.general) }
        Button("Clipboard history") { m.toggleHistory() }
        if !m.shelf.entries.isEmpty {
          Divider()
          if !options.isEmpty {
            Menu("Actions") { tools }.disabled(m.task != nil)
          }
          Menu("Workflows") {
            ForEach(m.state.recipes) { recipe in
              Menu(recipe.name) {
                Button("Run") { m.run(recipe) }
                Button("Edit…") {
                  m.draft = recipe
                  m.pane = .editor
                }
                Button("Delete", role: .destructive) {
                  m.state.recipes.removeAll { $0.id == recipe.id }
                  m.save()
                }
              }
            }
            Button("New workflow…") { m.edit() }
          }.disabled(m.task != nil)
          if !m.state.destinations.isEmpty {
            Menu("Save to") {
              ForEach(m.state.destinations, id: \.self) { url in
                Button(url.shortPath) { m.run(Recipe(destination: url)) }
              }
            }.disabled(m.task != nil)
          }
          Button("Quick Look") { m.quickLook() }
          Button("Copy") { m.copySelection() }
          Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(m.inputs) }
          Button("Share with QR code…") { m.pane = .share }.disabled(
            m.picked.isEmpty || m.task != nil)
          Divider()
          Button("Remove all") { m.remove(Set(m.shelf.entries.map(\.id))) }
            .help("Originals stay in place. Copies you haven’t saved are deleted.")
        }
        if m.undoShelf != nil { Button("Undo last change") { m.undo() } }
        Divider()
      }
      Button("Settings…") { m.pane = .settings }
      if App.shared.updates.isEnabled {
        Button("Check for updates…") { App.shared.updates.check() }
      }
      Button("Quit Drop") { NSApp.terminate(nil) }
    } label: {
      Image(systemName: "ellipsis").frame(width: 24, height: 24).contentShape(Rectangle())
    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tint(.primary)
      .accessibilityLabel("More options").help("More options")
  }
}
struct Quick: NSViewRepresentable {
  var url: URL
  func makeNSView(context: Context) -> QLPreviewView {
    QLPreviewView(frame: .zero, style: .normal)!
  }
  func updateNSView(_ view: QLPreviewView, context: Context) { view.previewItem = url as NSURL }
}
struct PreviewSheet: View {
  @ObservedObject var m: Model
  var body: some View {
    VStack {
      if m.chosen.indices.contains(m.previewIndex) {
        let e = m.chosen[m.previewIndex]
        HStack {
          Text(e.title).lineLimit(1).font(.headline)
          Spacer()
          if m.chosen.count > 1 {
            Glyph("chevron.left", "Previous") { m.previewIndex -= 1 }.disabled(m.previewIndex == 0)
              .keyboardShortcut(.leftArrow, modifiers: [])
            Glyph("chevron.right", "Next") { m.previewIndex += 1 }.disabled(
              m.previewIndex >= m.chosen.count - 1
            ).keyboardShortcut(.rightArrow, modifiers: [])
          }
          Button("Done") { m.pane = nil }.keyboardShortcut(.cancelAction).tint(.primary)
        }
        if e.url.present {
          Quick(url: e.url)
        } else {
          Text("The original is missing. Remove it and add it again.").frame(
            maxWidth: .infinity, maxHeight: .infinity)
        }
      } else {
        Button("Close") { m.pane = nil }.keyboardShortcut(.cancelAction)
      }
      SheetError(message: m.message)
    }.padding().frame(width: 620, height: 500)
  }
}
