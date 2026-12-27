import AVFoundation
import Speech
import SwiftUI
import Translation

func languageName(_ code: String) -> String {
  Locale.current.localizedString(forIdentifier: code) ?? code
}

struct Editor: View {
  @ObservedObject var m: Model
  @State var naming = false
  @FocusState private var nameFocused: Bool
  @State private var height: CGFloat = 0
  var body: some View {
    let steps = m.draft.steps
    VStack(alignment: .leading, spacing: 20) {
      HStack(alignment: .firstTextBaseline) {
        Text(steps.count == 1 ? steps[0].action.title : "Workflow").font(.title2.bold())
          .accessibilityAddTraits(.isHeader)
          .help(steps.count == 1 ? steps[0].action.tip : "")
        Spacer()
        if m.inputs.count > 1 {
          Text("\(m.inputs.count) items").foregroundStyle(.secondary)
        }
      }
      ScrollView {
        VStack(alignment: .leading, spacing: 24) {
          ForEach($m.draft.steps) { $s in
            if steps.count > 1 || s.action.hasOptions {
              VStack(alignment: .leading, spacing: 10) {
                if steps.count > 1 {
                  HStack {
                    Text(s.action.title).font(.headline).help(s.action.tip)
                      .accessibilityAddTraits(.isHeader)
                    Spacer()
                    if let i = steps.firstIndex(where: { $0.id == s.id }) {
                      let step = "step \(i + 1), \(s.action.title)"
                      if i > 0 {
                        Glyph("arrow.up", "Move earlier") { m.draft.steps.swapAt(i - 1, i) }
                          .accessibilityLabel("Move earlier, \(step)")
                      }
                      Glyph("minus.circle", "Remove step") { m.draft.steps.remove(at: i) }
                        .accessibilityLabel("Remove \(step)")
                    }
                  }
                }
                if s.action.hasOptions {
                  Options(
                    step: $s, url: s.id == steps.first?.id ? m.inputs.first : nil,
                    batch: m.inputs.count > 1)
                }
              }
            }
          }
          Menu("Add step") {
            ForEach(["Images", "Media", "PDF", "Text", "Files"], id: \.self) { group in
              let possible = steps.isEmpty ? m.actions : Action.allCases
              let choices = possible.filter { $0.group == group }
              if !choices.isEmpty {
                Menu(group) {
                  ForEach(choices) { a in
                    Button(a.title) { m.draft.steps.append(Step(a)) }.help(a.tip)
                  }
                }
              }
            }
          }.fixedSize().help("Each step uses the result of the one before it.")
        }
        // Leave room for focus rings, which the scroll view would clip.
        .padding(4).frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) {
          $0.size.height
        } action: {
          height = $0
        }
      }.frame(height: min(height, 380)).scrollBounceBehavior(.basedOnSize).padding(-4)
        .disabled(m.task != nil)
      VStack(spacing: 10) {
        OptionRow("Save to") {
          Menu(m.draft.destination?.lastPathComponent ?? "Drop") {
            Button("Drop") { m.draft.destination = nil }
            ForEach(m.state.destinations, id: \.self) { d in
              Button(d.shortPath) { m.draft.destination = d }
            }
            Button("Choose folder…") { m.pickFolder { m.draft.destination = $0 } }
          }.lineLimit(1).truncationMode(.middle)
            .fixedSize(horizontal: m.draft.destination == nil, vertical: true)
            .help(m.draft.destination?.shortPath ?? "")
            .accessibilityLabel("Save to \(m.draft.destination?.shortPath ?? "Drop")")
        }
        if naming {
          OptionRow("Workflow name") {
            TextField("Workflow name", text: $m.draft.name).textFieldStyle(.roundedBorder)
              .focused($nameFocused)
              .task {
                // Wait for the new field to join the sheet's responder chain.
                await Task.yield()
                nameFocused = true
              }
          }
        }
      }.disabled(m.task != nil)
      SheetError(message: m.message)
      HStack {
        Button("Cancel") {
          if let task = m.task {
            task.cancel()
          } else if naming {
            naming = false
            m.message = nil
          } else {
            m.pane = nil
          }
        }.keyboardShortcut(.cancelAction)
        Spacer()
        if m.task != nil {
          ProgressView().controlSize(.small).accessibilityHidden(true)
          Text(m.busy).lineLimit(1)
        } else if naming {
          Button("Save workflow") { m.saveDraft() }
            .keyboardShortcut(.defaultAction)
            .disabled(
              steps.isEmpty || m.draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .buttonStyle(.borderedProminent).tint(ocean)
        } else {
          Button("Save workflow…") {
            if m.draft.name == "New workflow" {
              m.draft.name = steps.map { $0.action.title }.joined(separator: ", ")
            }
            naming = true
          }.disabled(steps.isEmpty)
          Button(steps.count == 1 ? steps[0].action.title : "Run workflow") { m.run(m.draft) }
            .keyboardShortcut(.defaultAction).disabled(steps.isEmpty || m.inputs.isEmpty)
            .buttonStyle(.borderedProminent).tint(ocean)
        }
      }
    }.padding(20).frame(width: 466).tint(.primary)
      .interactiveDismissDisabled(m.task != nil)
  }
}
/// One labelled control, aligned with the rows above and below it.
struct OptionRow<Content: View>: View {
  let title: String
  @ViewBuilder let content: Content
  init(_ title: String, @ViewBuilder content: () -> Content) {
    self.title = title
    self.content = content()
  }
  var body: some View {
    HStack(spacing: 8) {
      Text(title).frame(width: 104, alignment: .leading)
      content
      Spacer(minLength: 0)
    }
  }
}
struct Options: View {
  @Binding var step: Step
  var url: URL?
  var batch = false
  /// What was read from one file. It shows only while that file is still the input.
  private struct Loaded {
    var url: URL?
    var source: CGImage?
    var version: String?
    var preview: CGImage?
    var estimate = ""
    var unavailable = false
    var seconds = 0.0
  }
  private struct Request: Equatable {
    var step: Step
    var url: URL?
  }
  @State private var loaded = Loaded()
  private var file: Loaded { loaded.url == url ? loaded : Loaded(url: url) }
  @State var languages = [String]()
  private var previews: Bool {
    guard let url else { return false }
    return step.action.group == "Images"
      || ([.trim, .gif].contains(step.action) && Action.video.accepts(url))
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      if previews {
        ZStack {
          if let preview = file.preview { picture(preview).accessibilityHidden(true) }
          if file.unavailable { Text("Preview unavailable").foregroundStyle(.secondary) }
        }.frame(maxWidth: .infinity).frame(height: 174)
      }
      controls
      if let caution = step.action.caution(batch: batch) {
        Text(caution).fixedSize(horizontal: false, vertical: true)
      }
    }.textFieldStyle(.roundedBorder)
      .task(id: step.action) { await loadLanguages() }
      .task(id: Request(step: step, url: url)) { await loadPreview() }
  }
  private func picture(_ preview: CGImage) -> some View {
    let aspect = CGFloat(preview.width) / CGFloat(preview.height)
    return Image(decorative: preview, scale: 1).resizable().aspectRatio(contentMode: .fit)
      .frame(width: min(380, 174 * aspect), height: min(174, 380 / aspect))
      .overlay {
        if step.action == .redact {
          GeometryReader { g in
            let w = g.size.width
            let h = g.size.height
            Color.black.frame(width: w * step.box.width, height: h * step.box.height).offset(
              x: w * step.box.minX, y: h * step.box.minY)
            Color.clear.contentShape(Rectangle()).pointerStyle(.rectSelection)
              .help("Drag to choose the area to cover.").gesture(
                DragGesture(minimumDistance: 2).onChanged { e in
                  let rect = CGRect(
                    x: e.startLocation.x / w, y: e.startLocation.y / h,
                    width: e.translation.width / w, height: e.translation.height / h
                  ).standardized.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
                  if rect.width > 0 && rect.height > 0 { step.box = rect }
                })
          }
        }
      }
  }
  @ViewBuilder private var controls: some View {
    if !step.action.choices.isEmpty {
      OptionRow(choiceLabel) {
        Picker(choiceLabel, selection: $step.option) {
          ForEach(step.action.choices, id: \.self) {
            Text(step.action == .rotate ? $0 + "°" : $0).tag($0)
          }
        }.labelsHidden().fixedSize()
      }
    }
    switch step.action {
    case .resize:
      OptionRow("Long edge (px)") {
        TextField("Long edge", text: $step.value).accessibilityLabel("Long edge in pixels")
      }
    case .redact:
      HStack {
        percent("Left (%)", $step.box.origin.x)
        percent("Top (%)", $step.box.origin.y)
        percent("Width (%)", $step.box.size.width)
        percent("Height (%)", $step.box.size.height)
      }
    case .compress, .reduce:
      OptionRow("Quality") {
        let quality = step.quality.formatted(.percent.precision(.fractionLength(0)))
        Slider(value: $step.quality, in: 0.1...1).tint(ocean).accessibilityLabel("Quality")
          .accessibilityValue(quality)
        Text(quality).monospacedDigit().fixedSize().frame(minWidth: 40, alignment: .trailing)
      }
      if step.action == .compress && url != nil {
        OptionRow(batch ? "First image" : "File size") { Text(file.estimate).monospacedDigit() }
      }
    case .trim, .gif:
      OptionRow("Start (s)") {
        TextField("Start", value: $step.start, format: .number).frame(width: 70)
          .accessibilityLabel("Start in seconds")
        if url != nil {
          Slider(value: $step.start, in: 0...max(file.seconds, 0.01)).tint(ocean)
            .disabled(file.seconds == 0)
            .accessibilityLabel("Start")
            .accessibilityValue("\(step.start, format: .number.precision(.fractionLength(0...2))) seconds")
          Text("\(file.seconds, format: .number.precision(.fractionLength(2))) s").monospacedDigit()
            .help("Length of the original")
        }
      }
      OptionRow("Length (s)") {
        TextField("Length", value: $step.duration, format: .number).frame(width: 70)
          .accessibilityLabel("Length in seconds")
      }
    case .rename:
      OptionRow("Name") { TextField("Name", text: $step.value).accessibilityLabel("Name") }
    case .pages:
      OptionRow("Pages") {
        TextField("Pages", text: $step.value, prompt: Text("1-3,5")).accessibilityLabel("Pages")
      }.help("Separate pages and ranges with commas, such as 1-3,5.")
    case .speech: language("Language", $step.value)
    case .translate:
      language("From", $step.value)
      language("To", $step.target)
    default: EmptyView()
    }
  }
  private var choiceLabel: String {
    switch step.action {
    case .backdrop, .frame: return "Background"
    case .rotate: return "Rotation"
    case .format: return "Style"
    default: return "Format"
    }
  }
  private func language(_ title: String, _ value: Binding<String>) -> some View {
    OptionRow(title) {
      Picker(title, selection: value) {
        ForEach(
          Set(languages + [value.wrappedValue]).sorted { languageName($0) < languageName($1) },
          id: \.self
        ) { Text(languageName($0)).tag($0) }
      }.labelsHidden().fixedSize()
    }
  }
  private func loadLanguages() async {
    switch step.action {
    case .speech:
      let installed = await SpeechTranscriber.installedLocales
      languages = installed.map(\.identifier)
      // The Mac's region may have no speech model of its own. Pick the closest installed one.
      let wanted = Locale(identifier: step.value).language
      let code = wanted.languageCode?.identifier ?? ""
      let usual = Locale.Language(identifier: Locale.Language(identifier: code).maximalIdentifier)
        .region
      if let match = installed.first(where: { $0.language == wanted })
        ?? installed.first(where: {
          $0.language.languageCode == wanted.languageCode && $0.region == usual
        })
        ?? installed.first(where: { $0.language.languageCode == wanted.languageCode })
      {
        step.value = match.identifier
      }
    case .translate:
      languages = await LanguageAvailability().supportedLanguages.map(\.minimalIdentifier)
    default: break
    }
  }
  private func loadPreview() async {
    let s = step
    if loaded.url != url { loaded = Loaded(url: url) }
    guard let url else { return }
    if s.action.group == "Images" {
      try? await Task.sleep(nanoseconds: 90_000_000)
      guard !Task.isCancelled else { return }
      let version = url.version
      if loaded.source == nil || version == nil || loaded.version != version {
        let decoded = await Task.detached(priority: .userInitiated) {
          try? sourceImage(url, maxEdge: 760)
        }.value
        guard loaded.url == url else { return }
        loaded.source = decoded
        loaded.version = version
      }
      let source = loaded.source
      let result = await Task.detached(priority: .userInitiated) { () -> (CGImage?, String) in
        guard let image = source else { return (nil, "") }
        if [.frame, .backdrop].contains(s.action) { return (try? decorated(image, s), "") }
        if s.action == .compress,
          let data = NSBitmapImageRep(cgImage: image).representation(
            using: .jpeg, properties: [.compressionFactor: s.quality])
        {
          let original = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
          var scale = 1.0
          if let src = CGImageSourceCreateWithURL(url as CFURL, nil),
            let info = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any],
            let w = info[kCGImagePropertyPixelWidth as String] as? Double,
            let h = info[kCGImagePropertyPixelHeight as String] as? Double
          {
            scale = w * h / Double(image.width * image.height)
          }
          return (
            NSBitmapImageRep(data: data)?.cgImage,
            "About \(size(Int64(Double(data.count) * scale))), was \(size(Int64(original)))"
          )
        }
        return (image, "")
      }.value
      if !Task.isCancelled && loaded.url == url {
        loaded.preview = result.0
        loaded.unavailable = result.0 == nil
        loaded.estimate = result.1
      }
    } else if [.trim, .gif].contains(s.action) {
      let asset = AVURLAsset(url: url)
      if loaded.seconds == 0, let t = try? await asset.load(.duration).seconds, t.isFinite,
        loaded.url == url
      {
        loaded.seconds = t
      }
      try? await Task.sleep(nanoseconds: 120_000_000)
      if !Task.isCancelled && Action.video.accepts(url) && s.start.isFinite {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.maximumSize = CGSize(width: 760, height: 348)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.1, preferredTimescale: 600)
        let frame = try? await generator.image(
          at: CMTime(seconds: s.start, preferredTimescale: 600))
        if !Task.isCancelled && loaded.url == url {
          loaded.preview = frame?.image
          loaded.unavailable = frame == nil
        }
      }
    }
  }
  func percent(_ title: String, _ binding: Binding<CGFloat>) -> some View {
    VStack(alignment: .leading) {
      Text(title).font(.caption)
      TextField(
        title,
        value: Binding<Double>(
          get: { Double(binding.wrappedValue * 100) },
          set: { binding.wrappedValue = CGFloat(min(100, max(0, $0)) / 100) }),
        format: .number.precision(.fractionLength(0...1)))
        .accessibilityLabel(title)
    }
  }
}
