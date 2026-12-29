import AVFoundation
import AppKit
import PDFKit
import Translation
import Vision

extension App {
  @MainActor func verify() async {
    guard let root = tests else { return }
    let m = model!
    let input = root.appendingPathComponent("Input")
    let output = root.appendingPathComponent("Output")
    let vault = Vault(base: root.appendingPathComponent("Scratch"))
    let engine = Engine(vault: vault)
    let img = input.appendingPathComponent("Coast.png")
    let pdf = input.appendingPathComponent("Itinerary.pdf")
    let video = input.appendingPathComponent("Reel.mp4")
    let audio = input.appendingPathComponent("Tone.wav")
    let note = input.appendingPathComponent("Notes.txt")
    var lines = [String]()
    func record(_ text: String) {
      lines.append(text)
      try? (lines.joined(separator: "\n") + "\n").write(
        to: root.appendingPathComponent("results.txt"), atomically: true, encoding: .utf8)
    }
    func check(_ ok: Bool, _ name: String) { record((ok ? "PASS " : "FAIL ") + name) }
    func wait(_ seconds: Double = 0.4) async {
      try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
    }
    func snap(_ name: String) async throws {
      await wait()
      let window = panel.attachedSheet ?? panel!
      if CGPreflightScreenCaptureAccess() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = [
          "-x", "-o", "-l", String(window.windowNumber),
          root.appendingPathComponent(name + ".png").path,
        ]
        try process.run()
        process.waitUntilExit()
        if process.terminationStatus == 0 { return }
      }
      guard let view = window.contentView,
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)
      else { throw Problem("No view") }
      view.cacheDisplay(in: view.bounds, to: rep)
      try rep.representation(using: .png, properties: [:])?.write(
        to: root.appendingPathComponent(name + ".png"))
    }
    func plain(_ color: NSColor, _ name: String) throws -> URL {
      let image = NSImage(size: NSSize(width: 400, height: 300), flipped: false) {
        color.setFill()
        $0.fill()
        return true
      }
      let url = input.appendingPathComponent(name)
      try writeImage(image.cgImage(forProposedRect: nil, context: nil, hints: nil)!, url)
      return url
    }
    func previewed() -> String {
      guard let view = panel.attachedSheet?.contentView,
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)
      else { return "no sheet" }
      view.cacheDisplay(in: view.bounds, to: rep)
      var red = 0
      var green = 0
      for x in stride(from: 0, to: rep.pixelsWide, by: 4) {
        for y in stride(from: 0, to: rep.pixelsHigh, by: 4) {
          guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
          if c.redComponent > c.greenComponent + 0.4 { red += 1 }
          if c.greenComponent > c.redComponent + 0.4 { green += 1 }
        }
      }
      return max(red, green) < 500 ? "nothing" : red > green ? "red" : "green"
    }
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    do {
      panel.appearance = NSAppearance(named: .aqua)
      try await snap("Empty")
      panel.appearance = NSAppearance(named: .darkAqua)
      try await snap("EmptyDark")
      let mov = input.appendingPathComponent("Skating.MOV")
      let before = try Data(contentsOf: mov)
      let old = Vault(base: root.appendingPathComponent("Upgrade"))
      _ = try old.load()
      var legacy = State()
      legacy.shelves = [
        Shelf(name: "Shelf 1", entries: [Entry(url: img)]),
        Shelf(name: "Shelf 2", entries: [Entry(url: mov), Entry(url: img)]),
      ]
      legacy.recipes = [Recipe(name: "Example", steps: [Step(.resize)])]
      try old.save(legacy)
      let upgraded = Model(old)
      upgraded.save()
      let reloaded = try old.load()
      check(
        reloaded.shelves.count == 1 && upgraded.inputs == [img, mov, img]
          && reloaded.recipes == legacy.recipes
          && reloaded.shelves[0].entries == legacy.shelves.flatMap(\.entries),
        "1.0 shelves merge once with order, duplicates and workflows intact")

      func quick(_ file: URL, _ expected: String) async throws -> URL {
        m.add([Entry(url: file)])
        guard let option = Conversion.options(for: m.inputs).first,
          option.formats.first == expected
        else { throw Problem("Unexpected suggestion for " + file.lastPathComponent) }
        if file == mov { try await snap("MOV") }
        if file.ext == "heic" { try await snap("Photo") }
        m.convert(option, to: expected)
        await m.task?.value
        guard let item = m.picked.first, item.convertedFormat == expected,
          item.url.present, item.url != file
        else { throw Problem("Quick conversion failed. " + (m.message ?? file.lastPathComponent)) }
        return item.url
      }
      let mp4 = try await quick(mov, "MP4")
      let asset = AVURLAsset(url: mp4)
      let tracks = try await asset.load(.tracks)
      check(
        mp4.lastPathComponent == "Skating.mp4" && tracks.contains { $0.mediaType == .video }
          && tracks.contains { $0.mediaType == .audio },
        "Quick MOV to MP4 with video and audio tracks")
      check(try Data(contentsOf: mov) == before, "MOV unchanged")
      check(
        m.shelfSelectionSummary == "1 selected" && m.inputs == [mp4],
        "Conversion identifies the selected copy among originals")
      let reopened = Model(m.vault)
      check(
        reopened.shelfSelectionSummary == "All 2 items" && reopened.inputs == [mov, mp4],
        "Reopening identifies the whole shelf as the action target")
      let details = reopened.chosen.map { $0.detail(storedInDrop: $0.url.under(reopened.vault.store)) }
      check(
        details == [size(mov.bytes), "\(size(mp4.bytes)) · In Drop"],
        "Only the working copy has a Drop storage label after relaunch")
      try await snap("Converted")
      let copies = try directory(output.appendingPathComponent("Conversions"))
      m.run(Recipe(destination: copies))
      await m.task?.value
      check(
        try Data(contentsOf: copies.appendingPathComponent("Skating.mp4")) == Data(contentsOf: mp4),
        "Save selected result")
      m.run(Recipe(destination: copies))
      await m.task?.value
      let numbered = copies.appendingPathComponent("Skating 2.mp4")
      check(m.notice?.copies == [numbered] && numbered.present, "Reveal the numbered export")
      m.remove(Set(m.shelf.entries.map(\.id)))
      check(m.notice == nil, "Clear export link on shelf change")
      panel.appearance = NSAppearance(named: .aqua)
      var photo = Step(.image)
      photo.option = "HEIC"
      let heic = try await engine.run(Recipe(steps: [photo]), [img])[0]
      let jpg = try await quick(heic, "JPEG")
      check(try sourceImage(jpg).width == 960 && jpg.ext == "jpg", "Quick HEIC to JPEG")
      let png = try await quick(jpg, "PNG")
      check(try sourceImage(png).height == 540 && png.ext == "png", "Quick JPEG to PNG")
      let mixed = Conversion.options(for: [mov, img, note, heic])
      check(
        mixed.count == 2 && mixed[0].files == [mov] && mixed[1].files == [img, heic],
        "Mixed list groups compatible inputs")
      m.convert(mixed[1], to: "JPEG")
      await m.task?.value
      check(
        m.picked.count == 2
          && m.inputs.allSatisfy { $0.ext == "jpg" && (try? sourceImage($0).width) == 960 },
        "Batch photo conversion")
      m.remove(Set(m.shelf.entries.map(\.id)))
      m.undoShelf = nil
      m.notice = nil
      for format in ["TIFF", "AVIF"] {
        photo.option = format
        let result = try await engine.run(Recipe(steps: [photo]), [img])[0]
        check(try sourceImage(result).width == 960, "Read exported " + format)
      }
      for format in ["WebM", "MKV"] {
        var videoStep = Step(.video)
        videoStep.option = format
        let result = try await engine.run(Recipe(steps: [videoStep]), [mov])[0]
        let roundTrip = try await engine.run(Recipe(steps: [Step(.video)]), [result])[0]
        let duration = try await AVURLAsset(url: roundTrip).load(.duration).seconds
        check(duration > 2.9, "MOV to " + format + " to MP4")
      }
      let doc = PDFDocument()
      for i in 0...2 { doc.insert(PDFPage(image: NSImage(contentsOf: img)!)!, at: i) }
      check(doc.write(to: pdf), "Generated PDF")
      let inputs = [img, pdf, video, note]
      board.writeObjects(inputs.map { $0 as NSURL })
      check(m.receive(board) && m.inputs == inputs, "Multi-file pasteboard intake")
      m.selection = []
      try await snap("Shelf")
      check(panel.firstResponder is ShelfTable, "Focus the shelf after adding files")
      if let table = panel.firstResponder as? ShelfTable {
        func down(_ flags: NSEvent.ModifierFlags) {
          let key = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags.union(.function),
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
            context: nil, characters: "\u{f701}", charactersIgnoringModifiers: "\u{f701}",
            isARepeat: false, keyCode: 125)!
          table.keyDown(with: key)
        }
        down([])
        down(.shift)
        check(m.inputs == [img, pdf], "Select a range without dragging")
        m.copySelection(board)
        let copied = board.readObjects(forClasses: [NSURL.self]) as? [URL]
        check(copied == [img, pdf], "Copy only the keyboard selection")
        m.selection = []
        m.notice = nil
      }
      panel.appearance = NSAppearance(named: .darkAqua)
      try await snap("Dark")
      panel.appearance = NSAppearance(named: .aqua)
      m.selection = [m.shelf.entries.first!.id]
      m.edit(.redact)
      try await snap("Redaction")
      m.pane = nil
      await wait()
      m.quickLook()
      try await snap("QuickLook")
      m.pane = nil
      await wait()
      m.selection = [m.shelf.entries[2].id]
      m.edit(.trim)
      await wait(1.1)
      try await snap("Trim")
      m.pane = nil
      await wait()
      let red = try plain(.systemRed, "Red.png")
      let green = try plain(.systemGreen, "Green.png")
      let shelved = m.shelf
      m.add([Entry(url: red), Entry(url: green)])
      let redID = m.shelf.entries.first { $0.url == red }!.id
      let greenID = m.shelf.entries.first { $0.url == green }!.id
      m.selection = [redID]
      m.edit(.compress)
      await wait(1.2)
      check(previewed() == "red", "Preview of the selected image")
      m.selection = [greenID]
      await wait(0.8)
      check(previewed() == "green", "Preview follows the selection")
      m.selection = [redID]
      await wait(0.11)
      m.selection = [greenID]
      await wait(0.8)
      m.draft.steps[0].quality = 0.5
      await wait(0.8)
      check(previewed() == "green", "A late preview of another image is dropped")
      _ = try plain(.systemRed, "Green.png")
      m.draft.steps[0].quality = 0.6
      await wait(0.8)
      check(previewed() == "red", "Preview of an edited image")
      m.pane = nil
      await wait()
      m.shelf = shelved
      m.selection = [m.shelf.entries.first!.id]
      m.draft = Recipe(
        name: "Deliver clip", steps: [Step(.video), Step(.normalize), Step(.rename)],
        destination: output)
      m.pane = .editor
      try await snap("Chain")
      m.pane = nil
      await wait()
      let original = m.shelf
      m.reorder(m.selection, to: 4)
      check(m.shelf.entries.last?.url == img, "Reorder")
      m.reorder(m.selection, to: 4)
      check(m.undoShelf == original, "Dropping back in place preserves Undo")
      m.undo()
      check(m.shelf == original, "Undo reorder")
      let unsaved = try m.vault.create(Data("Shelf only".utf8), name: "Shelf.txt")
      m.add([unsaved])
      let pendingShelf = m.shelf
      let recent = Entry(url: note)
      let earlier = Entry(url: note, date: recent.date.addingTimeInterval(-86400))
      check(
        recent.historyDetail != earlier.historyDetail
          && recent.historyDetail.contains(size(note.bytes))
          && recent.detail(storedInDrop: false) == earlier.detail(storedInDrop: false),
        "Repeated clipboard files show when they were copied without changing shelf details")
      m.state.history = [recent]
      m.toggleHistory()
      m.remove([recent.id])
      let undoItem = NSMenuItem(title: "Undo", action: #selector(undo(_:)), keyEquivalent: "z")
      check(
        panel.table?.validateUserInterfaceItem(undoItem) == false,
        "History disables the shelf Undo menu item")
      undo(undoItem)
      check(
        m.history && m.state.history.isEmpty && m.shelf == pendingShelf && m.undoShelf == original
          && unsaved.url.present,
        "Undo after deleting history preserves the hidden shelf and its unsaved copy")
      if m.history { m.toggleHistory() }
      check(
        panel.table?.validateUserInterfaceItem(undoItem) == true, "Back to Drop restores shelf Undo")
      panel.table?.undo(undoItem)
      check(m.shelf == original && m.undoShelf == nil, "Undo the pending change after returning")
      m.remove(Set(m.shelf.entries.map(\.id)))
      if let table = panel.table {
        m.add((1...16).map { _ in Entry(url: note) })
        m.selection = []
        await wait()
        table.scroll(NSPoint(x: 0, y: 275))
        let position = table.visibleRect.minY
        m.toggleHistory()
        await wait()
        m.toggleHistory()
        await wait()
        check(
          position > 0 && abs(table.visibleRect.minY - position) < 1 && m.selection.isEmpty,
          "Back from empty history restores shelf scroll without selecting files")
        m.undo()
      }
      m.state.capture = true
      m.monitor(board, source: "Test")
      check(m.state.history.isEmpty, "No retrospective capture")
      board.clearContents()
      board.setString("test", forType: .string)
      board.setString("", forType: .init("org.nspasteboard.ConcealedType"))
      m.monitor(board, source: "Test")
      check(m.state.history.isEmpty, "Skip concealed")
      for value in ["password: sample", "123456", "https://example.invalid", "Shopping list"] {
        board.clearContents()
        board.setString(value, forType: .string)
        m.monitor(board, source: "Test")
      }
      board.clearContents()
      board.setData(try Data(contentsOf: img), forType: .png)
      m.monitor(board, source: "Test")
      check(
        m.capturing != nil && m.state.history.count == 2,
        "Copied image doesn’t block the window")
      await m.capturing?.value
      board.clearContents()
      board.writeObjects([note as NSURL])
      m.monitor(board, source: "Test")
      check(
        m.state.history.map(\.payload) == [.file, .image, .text, .link],
        "History types and sensitive exclusions")
      m.add([Entry(url: img), Entry(url: note)])
      m.selection = [m.shelf.entries[1].id]
      m.toggleHistory()
      m.query = "Shopping"
      check(m.shelfSelectionSummary == nil, "History hides the shelf action target")
      m.selection = Set(m.visible.map(\.id))
      m.copySelection(board)
      check(m.notice?.history == true && m.notice?.text == "Copied", "History copy feedback")
      m.toggleHistory()
      check(m.inputs == [note] && m.query.isEmpty, "Back restores the shelf action target")
      m.remove(Set(m.shelf.entries.map(\.id)))
      m.toggleHistory()
      m.query = "Shopping"
      check(m.visible.count == 1, "Search")
      m.selection = Set(m.visible.map(\.id))
      m.addClipboard()
      m.copySelection(board)
      check(board.string(forType: .string) == "Shopping list", "Restore text")
      m.toggleHistory()
      board.clearContents()
      board.setString("Milk\nBread", forType: .string)
      m.monitor(board, source: "Test")
      m.query = "milk\nb"
      check(m.visible.count == 1, "Search across a line break")
      m.query = "milk b"
      check(m.visible.count == 1, "Search the label’s spacing")
      board.clearContents()
      board.setString(String(repeating: "Packing list ", count: 20) + "sunscreen", forType: .string)
      m.monitor(board, source: "Test")
      m.query = "sunscreen"
      let packing = m.visible
      check(packing.count == 1, "Search past the label")
      try fm.removeItem(at: packing[0].url)
      check(m.visible == packing, "Redrawing doesn’t read saved text again")
      m.remove([packing[0].id])
      check(m.visible.isEmpty, "Search follows history changes")
      m.query = ""
      try await snap("History")
      m.toggleHistory()
      m.state.paused = true
      let n = m.state.history.count
      board.clearContents()
      board.setString("Paused item", forType: .string)
      m.monitor(board, source: "Test")
      check(m.state.history.count == n, "Pause history")
      m.state.paused = false
      m.monitor(board, source: "com.example.1Password")
      check(m.state.history.count == n, "App exclusion")
      m.state.history[0].date = Date.distantPast
      m.trimHistory()
      check(m.state.history.count == n - 1, "Retention")
      m.add([Entry(url: note)])
      let shelfBeforeClearing = m.shelf
      m.clearHistory()
      let cleared = try m.vault.load()
      check(
        cleared.history.isEmpty && cleared.capture && cleared.shelves == [shelfBeforeClearing],
        "Deleting clipboard history preserves the saved shelf and keeps capture enabled")
      check(m.inputs == [note] && m.state.history.isEmpty, "Clearing history keeps shelf selection")
      check(m.shelf.entries.first?.url.present == true, "Clearing history keeps shelf copy")
      board.clearContents()
      board.setData(try Data(contentsOf: img), forType: .png)
      m.monitor(board, source: "Test")
      m.clearHistory()
      await m.capturing?.value
      check(m.state.history.isEmpty, "Clearing history drops an unfinished capture")
      for pause in [true, false] {
        board.clearContents()
        board.setData(try Data(contentsOf: img), forType: .png)
        m.monitor(board, source: "Test")
        let capture = m.capturing
        if pause {
          m.state.paused = true
          m.state.paused = false
        } else {
          m.state.capture = false
          m.state.capture = true
        }
        await capture?.value
        let stored = try m.vault.load()
        check(
          capture != nil && stored.history.isEmpty && m.state.history.isEmpty,
          "Ignore pending capture after " + (pause ? "pause and resume" : "disable and enable"))
      }
      m.state.capture = false

      let edited = input.appendingPathComponent("Edited.png")
      try fm.copyItem(at: img, to: edited)
      let row = NSImageView()
      Thumbnails.show(edited, in: row)?(try sourceImage(edited, maxEdge: 88))
      check(Thumbnails.show(edited, in: row) == nil, "Rebuilt rows keep their preview")
      try writeImage(try sourceImage(img, maxEdge: 200), edited)
      check(
        Thumbnails.show(URL(fileURLWithPath: edited.path), in: row) != nil,
        "Edited file gets a new preview")

      m.save()
      let restored = Model(m.vault)
      check(restored.state.shelves == m.state.shelves, "Relaunch state")
      let originalData = try Data(contentsOf: img)
      var unavailable = Step(.translate)
      unavailable.target = "zxx"
      do {
        _ = try await engine.run(Recipe(steps: [unavailable]), [note])
        check(false, "Unavailable translation pair")
      } catch {
        check(error.localizedDescription.contains("unavailable"), "Unavailable translation pair")
      }
      let invalidDestination = try vault.newFolder()
      do {
        _ = try await engine.run(Recipe(destination: invalidDestination), [note])
        check(false, "Prevent export to temporary directory")
      } catch { check(true, "Prevent export to temporary directory") }
      if await LanguageAvailability().status(
        from: .init(identifier: "en"), to: .init(identifier: "tr")) == .installed
      {
        let result = try await engine.run(Recipe(steps: [Step(.translate)]), [note])
        check(
          try Data(contentsOf: result[0]) != Data(contentsOf: note),
          "Installed English to Turkish translation")
      } else {
        do {
          _ = try await engine.run(Recipe(steps: [Step(.translate)]), [note])
          check(false, "Missing language")
        } catch {
          check(
            error.localizedDescription.contains("unavailable"),
            "Translation requires installed language pair")
        }
      }
      let blocked = try directory(root.appendingPathComponent("Denied"))
      try fm.setAttributes([.posixPermissions: 0o500], ofItemAtPath: blocked.path)
      do {
        _ = try Export.copy(img, to: blocked)
        check(false, "Denied export")
      } catch { check(!blocked.appendingPathComponent("Coast.png").present, "Denied export") }
      try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: blocked.path)
      try await verifyRecovery(root, note, img, check)
      try await verifyWorkflows(root, note, img, check)
      let stale = try m.vault.newFolder()
      try Data([1, 2]).write(to: stale.appendingPathComponent("unfinished.mov"))
      m.save()
      check(!stale.present, "Clean abandoned conversion")
      board.clearContents()
      board.writeObjects([video as NSURL])
      var err: NSString?
      self.collect(board, userData: nil, error: &err)
      check(m.picked.first?.url == video, "Finder service handler")
      m.undo()
      let shareCopy = try await engine.snapshot([img, note])
      let archive = try Data(contentsOf: shareCopy)
      check(archive.prefix(2) == Data([80, 75]), "Multi-file sharing archive")
      let alias = root.appendingPathComponent("Alias")
      try fm.createSymbolicLink(at: alias, withDestinationURL: img)
      do {
        _ = try await engine.snapshot([alias])
        check(false, "Reject share symlinks")
      } catch { check(true, "Reject share symlinks") }
      let pending = Task {
        try await engine.run(Recipe(steps: [Step(.video)]), Array(repeating: video, count: 20))
      }
      await wait(0.15)
      pending.cancel()
      do {
        _ = try await pending.value
        check(false, "Cancel running media batch")
      } catch { check(error is CancellationError, "Cancel running media batch") }
      for a in Action.allCases where a != .translate {
        let files: [URL]
        switch a.group {
        case "Images": files = [a == .cutout ? input.appendingPathComponent("Subject.png") : img]
        case "Media":
          files = [
            a == .speech
              ? input.appendingPathComponent("Voice.aiff")
              : a == .audio || a == .normalize ? audio : video
          ]
        case "PDF": files = a == .merge ? [pdf, pdf] : [pdf]
        case "Text": files = [note]
        default: files = [img, note]
        }
        do {
          var s = Step(a)
          s.duration = 1.2
          if a == .speech { s.value = "en_US" }
          if a == .pages { s.value = "3,1" }
          let urls = try await engine.run(Recipe(steps: [s]), files)
          var ok = !urls.isEmpty
          for url in urls {
            if url.folder {
              ok = ok && ((try? fm.contentsOfDirectory(atPath: url.path).count) == 2)
            } else if url.ext == "pdf" {
              let file = PDFDocument(url: url)
              let expected = a == .merge ? 6 : (a == .pages ? 2 : (a == .split ? 1 : 3))
              ok = ok && file?.pageCount == expected && file?.page(at: 0) != nil
              if a == .rotate { ok = ok && file?.page(at: 0)?.rotation == 90 }
            } else if url.ext == "txt" {
              let value = try String(contentsOf: url, encoding: .utf8)
              ok = ok && !value.isEmpty
              if a == .speech { ok = ok && value.localizedCaseInsensitiveContains("morning") }
              if a == .ocr { ok = ok && value.contains("2026") }
              if a == .clean { ok = ok && value == "Hello\nDrop" }
            } else if url.ext == "zip" {
              try await execute(URL(fileURLWithPath: "/usr/bin/unzip"), ["-tq", url.path])
            } else if url.kind.conforms(to: .image) {
              let image = try sourceImage(url)
              if a == .resize { ok = ok && image.width == 1280 }
              if a == .redact {
                let sample = try canvas(1, 1)
                sample.draw(
                  image.cropping(to: CGRect(x: 480, y: 270, width: 1, height: 1))!,
                  in: CGRect(x: 0, y: 0, width: 1, height: 1))
                let p = sample.data!.assumingMemoryBound(to: UInt8.self)
                ok = ok && p[0] == 0 && p[1] == 0 && p[2] == 0 && p[3] == 255
              }
              if a == .qr {
                let request = VNDetectBarcodesRequest()
                try VNImageRequestHandler(cgImage: image).perform([request])
                ok = ok && request.results?.first?.payloadStringValue?.contains("Hello") == true
              }
            } else {
              let seconds = try await AVURLAsset(url: url).load(.duration).seconds
              ok = ok && seconds > 0 && (a != .trim || abs(seconds - 1.2) < 0.2)
            }
          }
          check(ok && (a != .split || urls.count == 3), a.rawValue)
        } catch {
          record(
            (a == .cutout ? "LIMIT " : "FAIL ") + a.rawValue + " " + error.localizedDescription)
        }
      }
      var conversion = Step(.video)
      conversion.option = "MOV"
      let workflow = Recipe(
        name: "Publish", steps: [conversion, Step(.normalize), Step(.rename)], destination: output)
      m.draft = workflow
      m.saveDraft()
      let recipe = try m.vault.load().recipes.last!
      let first = try await engine.run(recipe, [video])
      let second = try await engine.run(recipe, [video])
      let duration = try await AVURLAsset(url: first[0]).load(.duration).seconds
      check(
        first[0].lastPathComponent == "Batch 001.mp4" && first != second && duration > 2.9,
        "Saved video → normalize → rename → export twice")
      check(try Data(contentsOf: img) == originalData, "Original unchanged")
      for (url, recipe, name) in [
        (input.appendingPathComponent("Gone.txt"), Recipe(steps: [Step(.rename)]), "Missing input"),
        (
          input.appendingPathComponent("Broken.mp4"), Recipe(steps: [Step(.video)]), "Invalid video"
        ), (input, Recipe(destination: input), "Recursive copy"),
        (img, Recipe(destination: note), "Invalid destination"),
      ] {
        do {
          _ = try await engine.run(recipe, [url])
          check(false, name)
        } catch { check(true, name) }
      }
      let work = Task { try await engine.run(workflow, [video]) }
      work.cancel()
      do {
        _ = try await work.value
        check(false, "Cancellation")
      } catch { check(error is CancellationError, "Cancellation") }
      var gesture = Shake()
      var fired = false
      for (i, x) in [10, 100, 30, 120, 10, 100].enumerated() {
        if gesture.sample(CGPoint(x: x, y: 20), time: 10 + Double(i) / 10) { fired = true }
      }
      check(fired, "Shake detection")
      let d = m.download
      d.onError = { record("FAIL listener " + $0) }
      try d.start(snapshot: Export.copy(img, to: output), seconds: 3, loopback: true)
      for _ in 0..<30 where d.link == nil { await wait(0.1) }
      if let link = d.link, let url = URL(string: link) {
        let (wrong, response) = try await URLSession.shared.data(
          from: url.appendingPathComponent("extra"))
        check(
          wrong.isEmpty && (response as? HTTPURLResponse)?.statusCode == 404,
          "Reject invalid share link")
        let (data, _) = try await URLSession.shared.data(from: url)
        check(data == originalData, "Loopback download matches")
        await wait(3.2)
        check(!d.active, "Expiry")
        try d.start(snapshot: Export.copy(img, to: output), seconds: 60, loopback: true)
        await wait()
        let previousLink = d.link
        d.stop()
        check(d.link == nil && !d.active, "Stop listener")
        if let previousLink, let stopped = URL(string: previousLink) {
          do {
            _ = try await URLSession.shared.data(from: stopped)
            check(false, "Stopped port refuses connections")
          } catch { check(true, "Stopped port refuses connections") }
        }
      } else {
        record("FAIL no loopback link")
      }
      // Quit while a copied image is still being encoded. Scripts/check looks for it afterwards.
      m.clearHistory()
      m.state.capture = true
      board.clearContents()
      board.setData(originalData, forType: .png)
      m.monitor(board, source: "Test")
      record("FINISHED")
    } catch { record("FAIL " + String(describing: error)) }
    // Quit from the run loop as the menu does. Inside this task, nothing else could finish first.
    NSApp.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0)
  }

  @MainActor private func verifyWorkflows(
    _ root: URL, _ note: URL, _ image: URL, _ check: (Bool, String) -> Void
  ) async throws {
    func accepts(_ steps: [Action], _ extensions: [String]) -> Bool {
      Recipe(steps: steps.map(Step.init)).accepts(
        Set(extensions.map { FileKind(ext: $0) }), count: extensions.count)
    }
    check(
      accepts([.ocr, .clean, .qr, .resize], ["png"]) && !accepts([.ocr, .resize], ["png"])
        && !accepts([.rename, .resize], ["png", "txt"]) && !accepts([], ["png"]),
      "Workflow shortcuts check each step and every selected type")
    check(
      accepts([.extract, .normalize, .audio], ["mov"]) && !accepts([.extract, .video], ["mov"])
        && accepts([.gif, .resize], ["mov"]) && !accepts([.trim, .audio], ["wav", "mov"]),
      "Workflow shortcuts follow audio, video and GIF outputs")
    check(
      accepts([.merge, .rotate], ["pdf", "pdf"]) && !accepts([.merge], ["pdf"])
        && !accepts([.merge, .merge], ["pdf", "pdf"])
        && accepts([.split, .merge], ["pdf", "pdf"]),
      "Merge requires multiple PDFs at that step")
    check(
      accepts([.organize, .rename, .zip], ["png", "txt"])
        && !accepts([.organize, .rename, .resize], ["png"])
        && !accepts([.zip, .clean], ["txt"]) && accepts([.inspect, .clean], ["png"])
        && !Action.clean.accepts(FileKind(ext: "txt", folder: true)),
      "Folder, archive and report outputs keep their actual types")

    var resize = Step(.resize), trim = Step(.trim), rename = Step(.rename)
    resize.value = "0"
    trim.duration = -1
    rename.value = "../Trip"
    check(
      !Recipe(steps: [resize]).accepts([FileKind(ext: "png")], count: 1)
        && !Recipe(steps: [trim]).accepts([FileKind(ext: "mov")], count: 1)
        && !Recipe(steps: [rename]).accepts([FileKind(ext: "txt")], count: 1),
      "Invalid size, duration and name do not get a shortcut")
    let missing = WorkflowRequest(
      items: [Entry(url: note), Entry(url: root.appendingPathComponent("Gone.txt"))],
      recipes: [Recipe(steps: [Step(.clean)])], all: true)
    check(await missing.matches() == nil, "A missing item hides the entire shortcut")

    let model = Model(Vault(base: root.appendingPathComponent("Workflow shelf")))
    let destination = try directory(root.appendingPathComponent("Workflow exports"))
    let clean = Recipe(name: "Tidy", steps: [Step(.clean)])
    let export = Recipe(name: "Tidy", steps: [Step(.clean)], destination: destination)
    let archive = Recipe(name: "Pack", steps: [Step(.zip)])
    let text = Entry(url: note), photo = Entry(url: image)
    model.state.recipes = [archive, clean, export]
    check(model.workflowRequest == nil, "No shortcut on an empty shelf")
    model.add([text, photo])
    model.selection = []
    let mixed = await model.workflowRequest?.matches()
    check(
      mixed?.first == archive && mixed?.others.isEmpty == true && mixed?.request.all == true,
      "Only whole-list workflows match a mixed shelf without a selection")
    model.selection = [text.id]
    guard let matches = await model.workflowRequest?.matches() else {
      throw Problem("Missing text workflow shortcuts")
    }
    check(
      matches.first == clean && Array(matches.others) == [export, archive],
      "Type-specific workflows come first in saved order, including duplicate names")
    model.selection = [photo.id]
    model.runWorkflow(export, from: matches)
    check(model.task == nil, "A stale shortcut cannot run on a different selection")
    model.selection = [text.id]
    model.toggleHistory()
    model.runWorkflow(export, from: matches)
    check(model.task == nil && model.workflowRequest == nil, "No workflow runs from history")
    model.toggleHistory()
    model.pane = .editor
    model.runWorkflow(export, from: matches)
    check(model.task == nil, "A sheet blocks the shelf shortcut")
    model.pane = nil

    let original = model.shelf
    let undo = model.undoShelf
    model.runWorkflow(export, from: matches)
    model.runWorkflow(export, from: matches)
    await model.task?.value
    let first = model.notice?.copies.first
    model.runWorkflow(export, from: matches)
    await model.task?.value
    check(
      try fm.contentsOfDirectory(atPath: destination.path).count == 2
        && first != model.notice?.copies.first && first?.present == true
        && model.shelf == original && model.undoShelf == undo && model.inputs == [note],
      "Overlapping runs are ignored and intentional reruns export distinct copies without changing Undo")
    model.runWorkflow(clean, from: matches)
    model.task?.cancel()
    await model.task?.value
    check(
      model.shelf == original && model.notice?.text == "Cancelled" && model.task == nil,
      "Cancellation leaves the shelf intact and permits another run")
    model.runWorkflow(clean, from: matches)
    await model.task?.value
    check(
      model.picked.count == 1 && model.picked.first?.url.under(model.vault.store) == true
        && model.picked.first?.convertedFormat == nil,
      "A workflow without a destination selects its result in Drop")
    model.undo()
    check(model.shelf == original && first?.present == true, "Undo keeps previous workflow exports")

    model.selection = [text.id]
    model.draft = export
    model.draft.destination = note
    model.saveDraft()
    model.runWorkflow(export, from: matches)
    check(model.task == nil, "An edited workflow invalidates its old destination")
    guard let edited = await model.workflowRequest?.matches() else {
      throw Problem("Missing edited workflow")
    }
    model.runWorkflow(model.draft, from: edited)
    await model.task?.value
    check(
      model.message?.contains("writable destination") == true && model.task == nil
        && model.shelf == original && model.notice == nil,
      "Invalid workflow destination reports an error without changing the shelf")
    model.message = nil
    model.state.recipes.removeAll()
    model.runWorkflow(clean, from: edited)
    check(model.task == nil && model.workflowRequest == nil, "Deleted shortcuts cannot run")
  }

  @MainActor private func verifyRecovery(
    _ root: URL, _ note: URL, _ image: URL, _ check: (Bool, String) -> Void
  ) async throws {
    let vault = Vault(base: root.appendingPathComponent("Recovery"))
    let model = Model(vault)
    model.add([Entry(url: note)])
    model.edit(.rename)
    model.draft.name = "Trip"
    model.draft.steps[0].value = "Trip/2026"
    let draft = model.draft
    try fm.setAttributes([.posixPermissions: 0o500], ofItemAtPath: vault.base.path)
    for _ in 1...2 { model.saveDraft() }
    try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: vault.base.path)
    check(
      try vault.load().recipes.isEmpty && model.state.recipes.isEmpty && model.notice == nil
        && model.pane == .editor && model.draft == draft && model.message != nil,
      "Rejected workflow save keeps draft and never reports success")
    model.saveDraft()
    check(
      try vault.load().recipes == [draft] && model.pane == nil && model.message == nil,
      "Saving after repair creates one workflow")
    model.pane = .editor
    model.run(draft)
    await model.task?.value
    check(
      model.pane == .editor && model.draft == draft && model.message != nil && model.busy.isEmpty,
      "Failed run keeps the editable workflow")
    model.draft.steps[0].value = "Trip"
    model.run(model.draft)
    model.run(model.draft)
    await model.task?.value
    check(
      try vault.load().shelves[0].entries.map(\.title) == ["Notes.txt", "Trip 001.txt"]
        && model.message == nil && model.pane == nil,
      "Correct and submit twice for one result")

    let dest = try directory(root.appendingPathComponent("Partial"))
    let folder = try directory(root.appendingPathComponent("Folder"))
    let nested = try directory(folder.appendingPathComponent("Nested"))
    try fm.copyItem(at: image, to: nested.appendingPathComponent("Test.png"))
    model.add([Entry(url: note), Entry(url: folder)])
    let recipe = Recipe(destination: dest)
    try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: nested.path)
    defer { try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: nested.path) }
    try fm.setAttributes([.posixPermissions: 0o500], ofItemAtPath: vault.base.path)
    model.run(recipe)
    await model.task?.value
    let partial = model.message
    model.save()  // Sheet dismissal can attempt the same index write again.
    try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: vault.base.path)
    check(
      model.inputs == [folder] && model.message?.contains("Saved 1 of 2") == true
        && model.message?.contains(".drop-") == false,
      "Partial save targets only unsaved rows and hides private staging paths")
    check(
      model.message == partial && partial?.contains("⌘S") == true
        && partial?.components(separatedBy: "couldn’t save its library").count == 2
        && model.notice == nil,
      "Repeated index failures preserve the export count and safe next step")
    check(
      model.save() && model.message?.contains("Saved 1 of 2") == true
        && model.message?.contains("library") == false,
      "Repairing the index clears only the library warning")
    model.run(recipe)
    await model.task?.value
    check(
      try fm.contentsOfDirectory(atPath: dest.path) == ["Notes.txt"] && model.inputs == [folder],
      "Second failure leaves one copy and no staging files")
    try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: nested.path)
    model.run(recipe)
    await model.task?.value
    check(
      try fm.contentsOfDirectory(atPath: dest.path).sorted() == ["Folder", "Notes.txt"]
        && Data(contentsOf: dest.appendingPathComponent("Folder/Nested/Test.png"))
          == Data(contentsOf: image)
        && model.message == nil, "Save remaining files without duplicates")

    let damaged = Vault(base: try directory(root.appendingPathComponent("Unreadable")))
    let corruptIndex = Data("broken".utf8)
    try corruptIndex.write(to: damaged.index)
    let readOnly = Model(damaged)
    readOnly.message = Export.Unconfirmed().localizedDescription
    readOnly.save()
    readOnly.save()
    check(
      try Data(contentsOf: damaged.index) == corruptIndex
        && readOnly.message?.contains("Check the destination") == true
        && readOnly.message?.components(separatedBy: "Couldn’t open the Drop library").count == 2
        && readOnly.message?.contains("⌘S") == false,
      "Unreadable library keeps the unconfirmed-copy warning without suggesting retry")

    let target = try directory(root.appendingPathComponent("Interrupted"))
    let engine = Engine(vault: vault) { progress in
      if progress == "Saving 2 of 2" { withUnsafeCurrentTask { $0?.cancel() } }
    }
    let job = Task {
      try await engine.run(Recipe(steps: [Step(.rename)], destination: target), [note, image])
    }
    do {
      _ = try await job.value
      check(false, "Cancellation after first publish")
    } catch let failure as Export.Interrupted {
      check(
        try fm.contentsOfDirectory(atPath: target.path) == ["Batch 001.txt"]
          && failure.saved == 1 && failure.cause is CancellationError
          && failure.remaining.map(\.lastPathComponent) == ["Batch 002.png"]
          && failure.remaining[0].present, "Cancellation after first publish")
    }
  }
}
