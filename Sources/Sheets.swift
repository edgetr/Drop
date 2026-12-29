import Accessibility
import SwiftUI

struct Preferences: View {
  @ObservedObject var m: Model
  @State var confirm = false
  @State private var height: CGFloat = 400
  var body: some View {
    VStack(spacing: 0) {
      Form {
        Section {
          Toggle("Show Drop when I shake a dragged file", isOn: $m.state.shake).tint(ocean)
          Picker("Show Drop with", selection: $m.state.shortcut) {
            ForEach(keyNames.indices, id: \.self) { Text(keyNames[$0]) }
          }
          Picker("Show clipboard history with", selection: $m.state.historyShortcut) {
            ForEach(keyNames.indices, id: \.self) { Text(keyNames[$0]) }
          }
          if !m.keyIssue.isEmpty { Text(m.keyIssue).foregroundStyle(.red) }
          if App.shared.updates.isEnabled { UpdateSettings(updates: App.shared.updates) }
        }
        Section("Clipboard history") {
          Toggle("Save copied items on this Mac", isOn: $m.state.capture).tint(ocean)
          Text(
            "Drop skips passwords it recognizes, but can miss some. Pause clipboard history before copying sensitive data."
          ).foregroundStyle(.secondary)
          if m.state.capture || !m.state.history.isEmpty {
            Picker("Keep for", selection: $m.state.retention) {
              ForEach([1, 3, 7, 14, 30], id: \.self) { n in Text(n == 1 ? "1 day" : "\(n) days") }
            }.help("Drop keeps up to 200 items.")
          }
          if m.state.capture {
            TextField("Skip these apps", text: $m.state.exclusions, axis: .vertical)
              .help(
                "Separate app names or bundle IDs with commas. Drop skips a copy if a listed app is in front when it checks the clipboard."
              )
          }
          if !m.state.history.isEmpty {
            HStack {
              if confirm {
                Text("Delete all clipboard history?")
                Spacer()
                Button("Cancel") { confirm = false }
                Button("Delete", role: .destructive) {
                  confirm = false
                  m.clearHistory()
                }
              } else {
                Button("Delete clipboard history…", role: .destructive) { confirm = true }
              }
            }
          }
        }
        Section("Favorite folders") {
          ForEach(m.state.destinations, id: \.self) { url in
            HStack {
              Text(url.shortPath).lineLimit(1).truncationMode(.middle)
              Spacer()
              Glyph("minus.circle", "Remove folder") {
                m.state.destinations.removeAll { $0 == url }
              }.accessibilityLabel("Remove folder \(url.shortPath)")
            }
          }
          Button("Add folder…") {
            m.pickFolder {
              if !m.state.destinations.contains($0) { m.state.destinations.append($0) }
            }
          }
        }
      }.formStyle(.grouped).tint(.primary)
        .onScrollGeometryChange(for: CGFloat.self) {
          $0.contentSize.height + $0.contentInsets.top + $0.contentInsets.bottom
        } action: { _, new in
          height = new
        }.frame(height: min(height, 560))
      SheetError(message: m.message).padding(.horizontal)
      HStack {
        Text(
          "Drop "
            + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
              ?? "")
        ).foregroundStyle(.secondary)
        Spacer()
        Button("Done") { m.pane = nil }.keyboardShortcut(.defaultAction)
          .buttonStyle(.borderedProminent)
      }.padding()
    }.frame(width: 465)
      .onChange(of: m.state.capture) {
        m.change = -1
        m.state.paused = false
      }
      .onChange(of: m.state.shortcut) { m.refreshKeys() }
      .onChange(of: m.state.historyShortcut) { m.refreshKeys() }
      .onChange(of: m.state.retention) { m.trimHistory() }
  }
}
/// Errors raised while a sheet is open appear inside it instead of in a second dialog.
struct SheetError: View {
  let message: String?
  var body: some View {
    if let message {
      Text(message).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: message, initial: true) { AccessibilityNotification.Announcement(message).post() }
    }
  }
}
struct ShareSheet: View {
  @ObservedObject var m: Model
  @ObservedObject var d: Download
  @State var minutes = 5
  @State private var copiedLink: String?
  @State private var copyError: String?
  @State private var expired = false
  @State private var listHeight: CGFloat = 120
  var body: some View {
    VStack(spacing: 16) {
      Text("Share with QR code").font(.title2.bold()).accessibilityAddTraits(.isHeader)
      if let link = d.link {
        if let code = try? qrImage(link) {
          Image(code, scale: 1, label: Text("QR code")).resizable().interpolation(.none).frame(
            width: 216, height: 216)
        }
        Text(link).font(.caption.monospaced()).textSelection(.enabled)
          .fixedSize(horizontal: false, vertical: true)
        HStack {
          Text("Expires in")
          Text(d.expires, style: .timer).monospacedDigit().fixedSize()
        }
        SheetError(message: copyError)
      } else if d.active || m.task != nil {
        ProgressView("Preparing download…")
      } else {
        if expired { Text("Sharing expired.").font(.headline) }
        let items = m.picked
        if items.count == 1, let item = items.first {
          Text(item.title).fixedSize(horizontal: false, vertical: true)
        } else {
          VStack(alignment: .leading, spacing: 6) {
            Text("\(items.count) selected").font(.headline)
            ScrollView {
              VStack(alignment: .leading, spacing: 5) {
                ForEach(items) { item in
                  Text(item.title).fixedSize(horizontal: false, vertical: true)
                }
              }.frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
            }.frame(height: min(listHeight, 120)).scrollBounceBehavior(.basedOnSize)
          }
        }
        Text(
          "Anyone on your network who has the link can download \(items.count == 1 ? "this file" : "these files"). The connection isn’t encrypted, so only share on a network you trust."
        ).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Picker("Expires after", selection: $minutes) {
          ForEach([1, 5, 10, 30], id: \.self) { n in Text("\(n) min") }
        }.fixedSize().tint(.primary)
      }
      SheetError(message: m.message)
      HStack {
        Button(d.active ? "Stop sharing" : "Close") {
          if !d.active { m.task?.cancel() }
          d.stop()
          m.pane = nil
        }.keyboardShortcut(.cancelAction).tint(.primary)
        if let link = d.link {
          Button(copiedLink == link ? "Copied" : "Copy link") {
            let board = NSPasteboard.general
            board.clearContents()
            guard board.setString(link, forType: .string) else {
              copiedLink = nil
              copyError = "Couldn’t copy the link. Select the address above and try again."
              return
            }
            m.change = board.changeCount
            copyError = nil
            copiedLink = link
            AccessibilityNotification.Announcement("Link copied").post()
          }.buttonStyle(.borderedProminent)
            .task(id: copiedLink) {
              guard copiedLink != nil else { return }
              try? await Task.sleep(for: .seconds(2))
              if !Task.isCancelled { copiedLink = nil }
            }
        } else if !d.active && m.task == nil {
          Button("Start sharing") {
            expired = false
            m.run(Recipe(), shareSeconds: Double(minutes * 60))
          }.buttonStyle(.borderedProminent)
        }
      }
    }.padding(24).frame(width: 376)
      .onChange(of: d.link) { previous, link in
        copyError = nil
        copiedLink = nil
        if link != nil {
          AccessibilityNotification.Announcement("Sharing started. Copy link is available.").post()
        } else if previous != nil && m.pane == .share && d.expires <= Date() {
          expired = true
          AccessibilityNotification.Announcement("Sharing expired.").post()
        }
      }
  }
}
