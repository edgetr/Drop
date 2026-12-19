import AVFoundation
import SwiftUI

struct Editor: View {
  @ObservedObject var m: Model
  @State var naming = false
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text(m.draft.steps.count == 1 ? m.draft.steps[0].action.rawValue : "Workflow").font(
          .title2.bold())
        Spacer()
        Text(m.inputs.count == 1 ? "1 item" : "\(m.inputs.count) items").foregroundStyle(.secondary)
      }
      ScrollView {
        VStack(spacing: 12) {
          if m.draft.steps.isEmpty {
            Text("Add a step to start. Each step uses the previous result.").foregroundStyle(
              .secondary
            ).padding()
          }
          ForEach($m.draft.steps) { $s in
            VStack(alignment: .leading, spacing: 10) {
              HStack {
                Text(m.draft.steps.count == 1 ? "Options" : s.action.rawValue).font(.headline)
                Spacer()
                if let i = m.draft.steps.firstIndex(where: { $0.id == s.id }) {
                  if i > 0 { Glyph("arrow.up", "Move earlier") { m.draft.steps.swapAt(i - 1, i) } }
                  Glyph("minus.circle", "Remove step") { m.draft.steps.remove(at: i) }
                }
              }
              Options(step: $s, url: s.id == m.draft.steps.first?.id ? m.inputs.first : nil)
              Text(s.action.tip).font(.callout).foregroundStyle(.secondary).fixedSize(
                horizontal: false, vertical: true)
            }.padding(14).background(.background, in: RoundedRectangle(cornerRadius: 14))
          }
        }.padding(1)
      }
      HStack {
        Menu("Add step") {
          ForEach(["Images", "Media", "PDF", "Text", "Files"], id: \.self) { group in
            let possible = m.draft.steps.isEmpty ? m.actions : Action.allCases
            let choices = possible.filter { $0.group == group }
            if !choices.isEmpty {
              Menu(group) {
                ForEach(choices) { a in Button(a.rawValue) { m.draft.steps.append(Step(a)) } }
              }
            }
          }
        }.fixedSize()
        Spacer()
        Menu(m.draft.destination?.lastPathComponent ?? "Keep in Drop") {
          Button("Keep in Drop") { m.draft.destination = nil }
          ForEach(m.state.destinations, id: \.self) { d in
            Button(d.path) { m.draft.destination = d }
          }
          Button("Choose folder…") { m.pickFolder { m.draft.destination = $0 } }
        }.frame(maxWidth: 220).help(m.draft.destination?.path ?? "Add results to Drop")
      }
      Divider()
      if naming {
        TextField("Workflow name", text: $m.draft.name).textFieldStyle(.roundedBorder)
      }
      HStack {
        Button("Cancel") { m.pane = nil }.keyboardShortcut(.cancelAction)
        Spacer()
        Button(naming ? "Save" : "Save workflow…") {
          if naming {
            m.saveDraft()
          } else {
            if m.draft.name == "New workflow" {
              m.draft.name = m.draft.steps.map { $0.action.rawValue }.joined(separator: " → ")
            }
            naming = true
          }
        }.disabled(
          m.draft.steps.isEmpty
            || (naming && m.draft.name.trimmingCharacters(in: .whitespaces).isEmpty))
        Button(m.draft.destination == nil ? "Run" : "Run & copy") { m.run(m.draft) }
          .keyboardShortcut(.defaultAction).disabled(m.draft.steps.isEmpty || m.inputs.isEmpty)
      }
    }.padding(20).frame(width: 466, height: 555)
  }
}
struct Options: View {
  @Binding var step: Step
  var url: URL?
  @State var preview: CGImage?
  @State var estimate = ""
  @State var seconds = 0.0
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      if let preview {
        let aspect = CGFloat(preview.width) / CGFloat(preview.height)
        Image(decorative: preview, scale: 1).resizable().aspectRatio(contentMode: .fit)
          .frame(width: min(380, 174 * aspect), height: min(174, 380 / aspect))
          .overlay {
            if step.action == .redact {
              GeometryReader { g in
                let w = g.size.width
                let h = g.size.height
                Color.black.frame(width: w * step.box.width, height: h * step.box.height).offset(
                  x: w * step.box.minX, y: h * step.box.minY)
                Color.clear.contentShape(Rectangle()).gesture(
                  DragGesture(minimumDistance: 2).onChanged { e in
                    let rect = CGRect(
                      x: e.startLocation.x / w, y: e.startLocation.y / h,
                      width: e.translation.width / w, height: e.translation.height / h
                    ).standardized.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
                    if rect.width > 0 && rect.height > 0 { step.box = rect }
                  })
              }
            }
          }.frame(maxWidth: .infinity)
      }
      if !estimate.isEmpty { Text(estimate).font(.caption).foregroundStyle(.secondary) }
      if !step.action.choices.isEmpty {
        Picker("Style or format", selection: $step.option) {
          ForEach(step.action.choices, id: \.self) { Text($0) }
        }.labelsHidden()
      }
      switch step.action {
      case .resize: TextField("Long edge (px)", text: $step.value)
      case .redact:
        HStack {
          percent("Left", $step.box.origin.x)
          percent("Top", $step.box.origin.y)
          percent("Width", $step.box.size.width)
          percent("Height", $step.box.size.height)
        }
        Text("Percent of image, measured from top left. Applies to every input.").font(.caption)
      case .compress, .reduce:
        Slider(value: $step.quality, in: 0.1...1) { Text("Quality  \(Int(step.quality*100))%") }
      case .trim, .gif:
        if seconds > 0 {
          Slider(value: $step.start, in: 0...seconds)
          Text("Source • \(seconds,format:.number.precision(.fractionLength(2))) s").font(.caption)
        }
        HStack {
          Text("Start (s)")
          TextField("Start", value: $step.start, format: .number)
          Text("Length (s)")
          TextField("Duration", value: $step.duration, format: .number)
        }
      case .rename:
        TextField("Name prefix", text: $step.value)
        Text("\(step.value) 001, \(step.value) 002, …").font(.caption)
      case .pages: TextField("Page range", text: $step.value)
      case .speech: TextField("Locale, e.g. en-US", text: $step.value)
      case .translate:
        HStack {
          TextField("Source", text: $step.value)
          Image(systemName: "arrow.right")
          TextField("Target", text: $step.target)
        }
      default: EmptyView()
      }
    }.textFieldStyle(.roundedBorder)
      .task(id: step) {
        let s = step
        guard let url else { return }
        if s.action.group == "Images" {
          try? await Task.sleep(nanoseconds: 90_000_000)
          guard !Task.isCancelled else { return }
          let result = await Task.detached(priority: .userInitiated) { () -> (CGImage?, String) in
            guard let image = try? sourceImage(url, maxEdge: 760) else {
              return (nil, "Preview unavailable")
            }
            if [.frame, .backdrop].contains(s.action) { return (try? decorated(image, s), "") }
            if s.action == .compress,
              let data = NSBitmapImageRep(cgImage: image).representation(
                using: .jpeg, properties: [.compressionFactor: s.quality])
            {
              let ratio = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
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
                "\(size(Int64(ratio))) → about \(size(Int64(Double(data.count)*scale))) • first image"
              )
            }
            return (image, "Source • " + url.lastPathComponent)
          }.value
          if !Task.isCancelled {
            preview = result.0
            estimate = result.1
          }
        } else if [.trim, .gif].contains(s.action) {
          let asset = AVURLAsset(url: url)
          if seconds == 0, let t = try? await asset.load(.duration).seconds, t.isFinite {
            seconds = t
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
            if !Task.isCancelled {
              preview = frame?.image
              estimate = frame == nil ? "Frame unavailable at this position." : ""
            }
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
    }
  }
}
