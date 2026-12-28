import Foundation

/// Match the whole ordered selection, never just a convertible subset. Keep row
/// identities too, since the same file can appear on the shelf more than once.
struct WorkflowRequest: Equatable {
  let items: [Entry]
  let recipes: [Recipe]
  let all: Bool

  var scope: String {
    if items.count == 1 { return items[0].title }
    return all ? "All \(items.count) items" : "\(items.count) selected"
  }

  // File metadata can live on a slow volume. Run outside the shelf's main actor
  // and classify once per input, regardless of the number of saved workflows.
  @concurrent func matches() async -> WorkflowMatches? {
    var kinds = Set<FileKind>()
    for item in items {
      var folder: ObjCBool = false
      guard !Task.isCancelled, fm.fileExists(atPath: item.url.path, isDirectory: &folder)
      else { return nil }
      kinds.insert(FileKind(ext: item.url.ext, folder: folder.boolValue))
    }
    var specific = [Recipe](), general = [Recipe]()
    for recipe in recipes {
      guard !Task.isCancelled else { return nil }
      guard recipe.accepts(kinds, count: items.count) else { continue }
      if recipe.steps.contains(where: { $0.action.group != "Files" }) {
        specific.append(recipe)
      } else {
        general.append(recipe)
      }
    }
    let matches = specific + general
    guard let first = matches.first else { return nil }
    return WorkflowMatches(request: self, first: first, others: matches.dropFirst())
  }
}

/// Give a refreshed shortcut a new control identity. A press that started on
/// an earlier row must not finish on a different workflow or selection.
struct WorkflowMatches: Identifiable {
  let id = UUID()
  let request: WorkflowRequest
  let first: Recipe
  let others: ArraySlice<Recipe>
}

extension Recipe {
  /// Predict types without opening or transforming the files. The engine still
  /// validates actual contents, permissions and destinations at execution time.
  func accepts(_ inputs: Set<FileKind>, count: Int) -> Bool {
    guard count > 0, !steps.isEmpty else { return false }
    var kinds = inputs
    var minimumCount = count
    for step in steps {
      let action = step.action
      guard kinds.allSatisfy(action.accepts),
        action.choices.isEmpty || action.choices.contains(step.option)
      else { return false }
      switch action {
      case .rename:
        guard step.renamePrefix != nil else { return false }
      case .merge:
        guard minimumCount > 1 else { return false }
        minimumCount = 1
      case .split, .rotate, .reduce, .pages:
        // Splitting produces at least one PDF per input. Don't read page counts here.
        break
      case .zip, .organize, .inspect:
        minimumCount = 1
        if action == .organize {
          kinds = [FileKind(ext: "", folder: true)]
        } else {
          kinds = [FileKind(ext: action == .zip ? "zip" : "txt")]
        }
      case .ocr, .speech, .format, .clean, .translate:
        kinds = [FileKind(ext: "txt")]
      case .trim, .normalize:
        if action == .trim && !step.validSegment { return false }
        kinds = Set(kinds.map { FileKind(ext: Action.audio.accepts($0) ? "m4a" : "mp4") })
      case .audio, .extract, .video, .image:
        kinds = [FileKind(ext: step.option.lowercased())]
      case .shrink:
        kinds = [FileKind(ext: "mp4")]
      case .gif:
        guard step.validSegment else { return false }
        kinds = [FileKind(ext: "gif")]
      case .compress:
        kinds = [FileKind(ext: "jpg")]
      case .resize, .cutout, .redact, .backdrop, .frame, .qr:
        if action == .resize && step.resizeEdge == nil { return false }
        kinds = [FileKind(ext: "png")]
      }
    }
    return true
  }
}

extension Model {
  var workflowRequest: WorkflowRequest? {
    guard !history, !state.recipes.isEmpty, !shelf.entries.isEmpty else { return nil }
    let items = chosen
    guard !items.isEmpty else { return nil }
    return WorkflowRequest(items: items, recipes: state.recipes, all: selection.isEmpty)
  }

  func runWorkflow(_ recipe: Recipe, from matches: WorkflowMatches) {
    guard task == nil, pane == nil, message == nil, workflowRequest == matches.request,
      recipe == matches.first || matches.others.contains(recipe) else { return }
    run(recipe)
  }
}
