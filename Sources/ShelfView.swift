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
    VStack(spacing: 12) {
      ZStack {
        RoundedRectangle(cornerRadius: 9)
          .fill(
            LinearGradient(
              colors: [
                Color(red: 0.69, green: 0.61, blue: 1), Color(red: 0.45, green: 0.32, blue: 0.90),
              ], startPoint: .top, endPoint: .bottom)
          )
          .overlay {
            Image(systemName: "play.fill").font(.system(size: 15)).foregroundStyle(.white).offset(
              x: 6)
          }
          .frame(width: 46, height: 42).rotationEffect(.degrees(12)).offset(x: 16, y: -3)
        RoundedRectangle(cornerRadius: 9)
          .fill(
            LinearGradient(
              colors: [
                Color(red: 0.26, green: 0.84, blue: 1), Color(red: 0.03, green: 0.42, blue: 0.92),
              ], startPoint: .topLeading, endPoint: .bottomTrailing)
          )
          .overlay {
            Image(systemName: "photo.fill").font(.system(size: 24)).foregroundStyle(.white)
          }
          .overlay {
            RoundedRectangle(cornerRadius: 9).strokeBorder(.white.opacity(0.45), lineWidth: 1)
          }
          .shadow(color: .black.opacity(0.16), radius: 3, y: 2)
          .frame(width: 48, height: 42).rotationEffect(.degrees(-10)).offset(x: -14, y: 3)
      }.frame(width: 86, height: 58).accessibilityHidden(true)
      Text("Drop files here").font(.system(size: 15, weight: .semibold, design: .rounded))
    }
  }
}

struct ShelfView: View {
  @ObservedObject var m: Model
  @Environment(\.accessibilityReduceMotion) var reduce
  @FocusState var search: Bool
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 10) {
        if m.history {
          Glyph("chevron.left", "Back to Drop") { m.toggleHistory() }
        } else {
          Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 27, height: 27)
            .accessibilityHidden(true)
        }
        Text(m.history ? "Clipboard" : "Drop").font(.system(size: 15, weight: .semibold))
        if !m.note.isEmpty && !m.history {
          Text(m.note).foregroundStyle(.secondary).font(.caption).lineLimit(1)
        } else if m.chosen.count > 1 && !m.history {
          Text(m.selection.isEmpty ? "\(m.chosen.count) files" : "\(m.chosen.count) selected").font(
            .caption
          ).foregroundStyle(.secondary)
        }
        Spacer(minLength: 2)
        if !m.history && !m.shelf.entries.isEmpty {
          Glyph("plus", "Add files") { m.browse() }
        }
        menu
        Glyph("xmark", "Hide Drop") { App.shared.hide() }
      }.padding(.horizontal, 13).frame(height: 46)
      if m.history && m.state.capture {
        HStack {
          TextField("Search clipboard", text: $m.query).textFieldStyle(.roundedBorder)
            .focused($search).onChange(of: m.query) { m.selection = [] }
          Button(m.state.paused ? "Resume" : "Pause") {
            m.state.paused.toggle()
            m.change = -1
            m.save()
          }
        }.padding([.horizontal, .bottom], 10).onAppear { search = true }
      }
      ZStack {
        let empty = m.visible.isEmpty
        RoundedRectangle(cornerRadius: 14).fill(.background.opacity(0.40))
        CollectionList(model: m)
        if empty {
          if m.history {
            Text(
              m.state.capture
                ? (m.query.isEmpty ? "No recent copies" : "No matches") : "Clipboard history is off"
            )
            .foregroundStyle(.secondary)
          } else {
            DropPrompt().allowsHitTesting(false)
          }
        }
      }
      .clipShape(RoundedRectangle(cornerRadius: 14))
      .overlay {
        if m.visible.isEmpty && !m.history {
          RoundedRectangle(cornerRadius: 14).strokeBorder(
            .secondary.opacity(0.32), style: StrokeStyle(lineWidth: 1, dash: [5, 4])
          ).allowsHitTesting(false)
        }
      }
      .padding(.horizontal, 10)
      if !m.busy.isEmpty {
        HStack {
          ProgressView().controlSize(.small)
          Text(m.busy).lineLimit(1)
          Spacer()
          Button("Cancel") { m.task?.cancel() }
        }.padding(.horizontal, 12).padding(.top, 10)
      } else if m.history {
        HStack {
          if !m.picked.isEmpty {
            Button("Copy") { m.copySelection() }
            Spacer()
            Button("Add to Drop") { m.addClipboard() }.buttonStyle(.borderedProminent)
          } else if !m.state.capture {
            Button("Clipboard settings") { m.pane = .settings }
          }
        }.padding(.horizontal, 12).padding(.top, 10)
      } else if !m.shelf.entries.isEmpty {
        controls.padding(.horizontal, 12).padding(.top, 10).controlSize(.large)
      }
    }.padding(.bottom, 10).background(.ultraThinMaterial).tint(ocean)
      .onChange(of: m.shelf.entries.count) { App.shared.fitContent() }
      .onChange(of: m.history) { App.shared.fitContent() }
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
        }.tint(ocean).alert("Drop", isPresented: errorBinding) {
          Button("OK") { m.message = nil }
        } message: {
          Text(m.message ?? "")
        }
      }
      .alert(
        "Drop",
        isPresented: Binding(
          get: { m.message != nil && m.pane == nil }, set: { if !$0 { m.message = nil } })
      ) {
        Button("OK") { m.message = nil }
      } message: {
        Text(m.message ?? "")
      }
  }
  var errorBinding: Binding<Bool> {
    Binding(get: { m.message != nil && m.pane != nil }, set: { if !$0 { m.message = nil } })
  }
  private func saveFiles() {
    m.pickFolder { url in m.run(Recipe(destination: url)) }
  }

  @ViewBuilder private var controls: some View {
    let inputs = m.inputs
    let options = Conversion.options(for: inputs)
    HStack {
      if let option = options.first, options.count == 1, option.files.count == inputs.count,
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
          Menu {
            formats(option)
          } label: {
            Text("Convert to \(format)")
          } primaryAction: {
            m.convert(option, to: format)
          }
          .fixedSize().menuStyle(.button).buttonStyle(.borderedProminent)
          .help("Convert a copy or use the arrow to choose another format")
        }
      } else if !options.isEmpty {
        saveButton
        Spacer()
        Menu("Convert") {
          ForEach(options) { option in
            Section("\(option.title) (\(option.files.count))") { formats(option) }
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
    Button("Save…", action: saveFiles).help("Save copies to a folder")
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
        Section(group) { ForEach(actions) { a in Button(a.rawValue) { m.edit(a) } } }
      }
    }
  }

  var menu: some View {
    Menu {
      if !m.history {
        Button("Add files…") { m.browse() }.keyboardShortcut("o")
        Button("Paste") { m.receive(.general) }
        Button("Clipboard history") { m.toggleHistory() }
        if !m.shelf.entries.isEmpty {
          Divider()
          if !Conversion.options(for: m.inputs).isEmpty {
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
                Button(url.path) { m.run(Recipe(destination: url)) }
              }
            }.disabled(m.task != nil)
          }
          Button("Quick Look") { m.quickLook() }
          Button("Copy") { m.copySelection() }
          Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(m.inputs) }
          Button("Share with QR code…") { m.pane = .share }.disabled(
            m.picked.isEmpty || m.task != nil)
          Divider()
          Button("Clear all") { m.remove(Set(m.shelf.entries.map(\.id))) }
        }
        if m.undoShelf != nil { Button("Undo last change") { m.undo() } }
        Divider()
      }
      Button("Settings…") { m.pane = .settings }
      if App.shared.updates.isEnabled {
        Button("Check for Updates…") { App.shared.updates.check() }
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
          Glyph("chevron.left", "Previous") { m.previewIndex -= 1 }.disabled(m.previewIndex == 0)
            .keyboardShortcut(.leftArrow, modifiers: [])
          Glyph("chevron.right", "Next") { m.previewIndex += 1 }.disabled(
            m.previewIndex >= m.chosen.count - 1
          ).keyboardShortcut(.rightArrow, modifiers: [])
          Button("Done") { m.pane = nil }.keyboardShortcut(.cancelAction)
        }
        if e.url.present {
          Quick(url: e.url)
        } else {
          Text("The original is missing. Remove it and add it again.")
        }
      } else {
        Button("Close") { m.pane = nil }
      }
    }.padding().frame(width: 620, height: 500)
  }
}
