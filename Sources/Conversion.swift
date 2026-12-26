import Foundation

/// One menu section per media type. A mixed selection can target just its videos
/// or photos without sending unrelated documents through a converter.
struct Conversion: Identifiable {
  let action: Action
  let files: [URL]
  let formats: [String]
  var id: Action { action }
  var title: String {
    switch action {
    case .video: return "Videos"
    case .image: return "Photos"
    default: return "Audio"
    }
  }

  static func options(for selection: [URL]) -> [Conversion] {
    let kinds = selection.map(FileKind.init)
    let distinct = Set(kinds)
    return [Action.video, .image, .audio].compactMap { action in
      let accepted = distinct.filter(action.accepts)
      guard !accepted.isEmpty else { return nil }
      let files = zip(selection, kinds).filter { accepted.contains($1) }.map(\.0)
      let originals = Set(
        accepted.map { kind in
          switch kind.ext {
          case "jpg", "jpe": return "jpeg"
          case "tif": return "tiff"
          case "heif": return "heic"
          default: return kind.ext
          }
        })
      var choices = action.choices
      if action == .image && !originals.contains("jpeg") {
        choices = ["JPEG"] + choices.filter { $0 != "JPEG" }
      }
      if action == .audio { choices = ["MP3", "M4A", "WAV", "FLAC"] }
      // Avoid re-encoding to the same format by default.
      let other = choices.filter { !originals.contains($0.lowercased()) }
      if originals.count == 1 {
        choices = other
      } else {
        choices = other + choices.filter { originals.contains($0.lowercased()) }
      }
      return Conversion(action: action, files: files, formats: choices)
    }
  }
}
