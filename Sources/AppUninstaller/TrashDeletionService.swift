import Foundation

struct TrashDeletionResult {
  let url: URL
  let resultingURL: URL?
  let error: Error?

  var succeeded: Bool {
    error == nil
  }
}

final class TrashDeletionService {
  private let fileManager: FileManager

  init(fileManager: FileManager = .default) {
    self.fileManager = fileManager
  }

  func moveToTrash(_ urls: [URL]) -> [TrashDeletionResult] {
    urls.map { url in
      do {
        var resultingURL: NSURL?
        try fileManager.trashItem(at: url, resultingItemURL: &resultingURL)
        return TrashDeletionResult(url: url, resultingURL: resultingURL as URL?, error: nil)
      } catch {
        return TrashDeletionResult(url: url, resultingURL: nil, error: error)
      }
    }
  }
}

