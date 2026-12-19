import SwiftUI

struct Preferences: View {
  @ObservedObject var m: Model
  @State var confirm = false
  var body: some View {
    VStack {
      Form {
        Section("Drop") {
          Toggle("Shake horizontally while dragging to show Drop", isOn: $m.state.shake)
          Picker("Show Drop", selection: $m.state.shortcut) {
            ForEach(keyNames.indices, id: \.self) { Text(keyNames[$0]) }
          }
          Picker("Show clipboard", selection: $m.state.historyShortcut) {
            ForEach(keyNames.indices, id: \.self) { Text(keyNames[$0]) }
          }
          if !m.keyIssue.isEmpty { Text(m.keyIssue).foregroundStyle(.red) }
          Text(
            "Removing an item leaves the original untouched. Export generated files before clearing Drop."
          ).font(.caption).foregroundStyle(.secondary)
        }
        if App.shared.updates.isEnabled {
          Section("Updates") {
            UpdateSettings(updates: App.shared.updates)
          }
        }
        Section("Clipboard history") {
          Toggle("Save future copies on this Mac", isOn: $m.state.capture)
          Text(
            "Keeps up to 200 items on disk. Drop skips concealed and transient copies, but can’t detect every secret. Pause before copying sensitive data."
          ).font(.callout).foregroundStyle(.secondary)
          Picker("Keep for", selection: $m.state.retention) {
            ForEach([1, 3, 7, 14, 30], id: \.self) { n in Text(n == 1 ? "1 day" : "\(n) days") }
          }
          TextField(
            "Skip frontmost apps", text: $m.state.exclusions, prompt: Text("Passwords, 1Password"))
          Button("Clear history…", role: .destructive) { confirm = true }.disabled(
            m.state.history.isEmpty)
        }
        Section("Favorite destinations") {
          ForEach(m.state.destinations, id: \.self) { url in
            HStack {
              Text(url.path).lineLimit(1).truncationMode(.middle)
              Spacer()
              Glyph("minus.circle", "Forget folder") {
                m.state.destinations.removeAll { $0 == url }
              }
            }
          }
          Button("Add folder…") {
            m.pickFolder {
              if !m.state.destinations.contains($0) { m.state.destinations.append($0) }
            }
          }
        }
      }.formStyle(.grouped)
      HStack {
        Text(
          "Drop "
            + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
              ?? "")
        ).foregroundStyle(.secondary)
        Spacer()
        Button("Done") { m.pane = nil }.keyboardShortcut(.defaultAction)
      }.padding([.horizontal, .bottom])
    }.frame(width: 465, height: 565)
      .onChange(of: m.state.capture) {
        m.change = -1
        m.state.paused = false
      }
      .onChange(of: m.state.shortcut) { m.refreshKeys() }
      .onChange(of: m.state.historyShortcut) { m.refreshKeys() }
      .onChange(of: m.state.retention) { m.trimHistory() }
      .confirmationDialog("Clear clipboard history?", isPresented: $confirm) {
        Button("Clear history", role: .destructive) {
          m.state.history = []
          m.selection = []
          m.save()
        }
      }
  }
}
struct ShareSheet: View {
  @ObservedObject var m: Model
  @ObservedObject var d: Download
  @State var minutes = 5
  var body: some View {
    VStack(spacing: 16) {
      Text("Local download").font(.title2.bold())
      if let link = d.link {
        if let code = try? qrImage(link) {
          Image(decorative: code, scale: 1).resizable().interpolation(.none).frame(
            width: 216, height: 216)
        }
        Text(link).font(.caption.monospaced()).textSelection(.enabled)
        HStack {
          Text("Expires in")
          Text(d.expires, style: .timer).monospacedDigit().fixedSize()
        }
      } else if d.active || m.task != nil {
        ProgressView("Preparing download…")
      } else {
        Text(m.picked.map { $0.title }.joined(separator: ", ")).lineLimit(4)
        Text(
          "Anyone with this link on your network can download the selected files over unencrypted HTTP. Use trusted networks only. Multiple files download as a ZIP."
        ).foregroundStyle(.secondary)
        Picker("Expires after", selection: $minutes) {
          ForEach([1, 5, 10, 30], id: \.self) { n in Text("\(n) min") }
        }
      }
      HStack {
        Button(d.active ? "Stop sharing" : "Close") {
          if !d.active { m.task?.cancel() }
          d.stop()
          m.pane = nil
        }.keyboardShortcut(.cancelAction)
        if let link = d.link {
          Button("Copy link") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(link, forType: .string)
            m.change = NSPasteboard.general.changeCount
          }
        } else if !d.active && m.task == nil {
          Button("Start sharing") { m.run(Recipe(), shareSeconds: Double(minutes * 60)) }
            .buttonStyle(.borderedProminent)
        }
      }
    }.padding(24).frame(width: 376)
  }
}
