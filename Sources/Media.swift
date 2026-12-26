import AVFoundation
import Foundation
import Speech

func execute(_ binary: URL, _ args: [String], cwd: URL? = nil) async throws {
  try Task.checkCancellation()
  let p = Process()
  let pipe = Pipe()
  p.executableURL = binary
  p.arguments = args
  p.currentDirectoryURL = cwd
  p.standardInput = FileHandle.nullDevice
  p.standardOutput = FileHandle.nullDevice
  p.standardError = pipe
  let (exit, exited) = AsyncStream.makeStream(of: Void.self)
  p.terminationHandler = { _ in exited.finish() }
  try p.run()
  let reader = Task.detached { pipe.fileHandleForReading.readDataToEndOfFile() }
  await withTaskCancellationHandler {
    for await _ in exit {}
  } onCancel: {
    // Unfinished output stays in Drop's own storage, where it is deleted.
    if p.isRunning { kill(p.processIdentifier, SIGKILL) }
  }
  p.waitUntilExit()
  try Task.checkCancellation()
  let message = String(decoding: await reader.value, as: UTF8.self)
  if p.terminationStatus != 0 {
    NSLog("%@ failed: %@", binary.lastPathComponent, String(message.suffix(460)))
    throw Problem("Couldn’t process this file. Check its format and your free disk space.")
  }
}
func recognize(_ url: URL, _ locale: String) async throws -> String {
  let requested = Locale(identifier: locale)
  let installed = await SpeechTranscriber.installedLocales
  guard
    let language = installed.first(where: { $0.language == requested.language })
      ?? installed.first(where: {
        requested.region == nil && $0.language.languageCode == requested.language.languageCode
      })
  else {
    throw Problem("Transcription in \(languageName(locale)) isn’t installed on this Mac.")
  }
  let module = SpeechTranscriber(locale: language, preset: .transcription)
  let analyzer = SpeechAnalyzer(modules: [module])
  let file = try AVAudioFile(forReading: url)
  let reader = Task {
    var transcript = ""
    for try await part in module.results { transcript += String(part.text.characters) }
    return transcript.trimmingCharacters(in: .whitespacesAndNewlines)
  }
  defer { reader.cancel() }
  return try await withTaskCancellationHandler {
    try await analyzer.start(inputAudioFile: file, finishAfterFile: true)
    let text = try await reader.value
    guard !text.isEmpty else { throw Problem("No speech detected in this recording.") }
    return text
  } onCancel: {
    reader.cancel()
    Task { await analyzer.cancelAndFinishNow() }
  }
}
extension Engine {
  func media(_ s: Step, _ file: URL, _ dir: URL) async throws -> URL {
    let isAudio = Action.audio.accepts(file)
    if s.action == .speech {
      let text = try await recognize(file, s.value)
      let out = dir.appendingPathComponent(file.stem + " Transcript.txt")
      try text.write(to: out, atomically: true, encoding: .utf8)
      return out
    }
    var ext = isAudio ? "m4a" : "mp4"
    var a = [
      "-nostdin", "-v", "error", "-xerror", "-protocol_whitelist", "file", "-format_whitelist",
      "mov,matroska,webm,avi,wav,aac,mp3,flac,ogg,aiff,caf,mpeg,mpegts,asf,ac3",
    ]
    let segment = s.action == .trim || s.action == .gif
    if segment {
      guard s.start >= 0, s.start.isFinite, s.duration > 0, s.duration.isFinite else {
        throw Problem("Choose a positive duration and a valid start.")
      }
      a += ["-ss", String(s.start)]
    }
    a += [
      "-i", file.path, "-map_metadata", "-1", "-map_chapters", "-1", "-abort_on", "empty_output",
    ]
    if segment { a += ["-t", String(s.duration)] }
    if [.audio, .video, .extract].contains(s.action) { ext = s.option.lowercased() }
    if s.action == .normalize { a += ["-af", "loudnorm=I=-16:TP=-1.5:LRA=11", "-ar", "48000"] }
    if s.action == .gif {
      ext = "gif"
      a += [
        "-an", "-vf",
        "fps=12,scale=480:-1:flags=lanczos,split[a][b];[a]palettegen[p];[b][p]paletteuse",
      ]
    } else if isAudio || s.action == .extract {
      a += ["-map", "0:a:0", "-vn"]
      if ext == "m4a" { a += ["-c:a", "aac", "-b:a", "192k"] }
    } else {
      a += ["-map", "0:v:0", "-map", s.action == .normalize ? "0:a:0" : "0:a:0?"]
      if s.action == .normalize {
        a += ["-c:v", "copy"]
      } else if ext == "webm" {
        a += [
          "-c:v", "libvpx-vp9", "-crf", "31", "-b:v", "0", "-row-mt", "1", "-cpu-used", "4",
          "-pix_fmt", "yuv420p",
        ]
      } else {
        a += [
          "-vf", "scale=ceil(iw/2)*2:ceil(ih/2)*2", "-c:v", "libx264", "-pix_fmt", "yuv420p",
          "-crf", s.action == .shrink ? "30" : "20", "-preset", "fast",
        ]
      }
      a += ["-c:a", ext == "webm" ? "libopus" : "aac"]
      if ext == "mov" || ext == "mp4" { a += ["-movflags", "+faststart"] }
    }
    let suffix = [.video, .audio, .extract].contains(s.action) ? "" : " " + s.action.rawValue
    let out = dir.appendingPathComponent(file.stem + suffix + "." + ext)
    #if DEBUG
      let tool = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
    #else
      guard let tool = Bundle.main.url(forAuxiliaryExecutable: "ffmpeg") else {
        throw Problem("Part of Drop is missing. Download Drop again.")
      }
    #endif
    try await execute(tool, a + [out.path])
    return out
  }
}
