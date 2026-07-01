import Foundation

public enum CleanupDeletionReducer {
  public static func applying(
    succeededURLs: [URL],
    to targets: [CleanupTargetModel]
  ) -> [CleanupTargetModel] {
    let succeededPaths = Set(succeededURLs.map(\.standardizedFileURL.path))
    guard !succeededPaths.isEmpty else {
      return targets
    }

    return targets.compactMap { target in
      let remainingCandidates = target.candidates.filter {
        !succeededPaths.contains($0.url.standardizedFileURL.path)
      }
      guard !remainingCandidates.isEmpty else {
        return nil
      }

      let appStillExists = remainingCandidates.contains { $0.kindTitle == "App 本体" }
      let updatedKind: CleanupTargetKind = target.kind == .installedApp && !appStillExists
        ? .orphanResidue
        : target.kind
      let updatedSubtitle = updatedKind == .orphanResidue
        ? "已删除 App 残留"
        : target.subtitle

      return CleanupTargetModel(
        kind: updatedKind,
        title: target.title,
        subtitle: updatedSubtitle,
        candidates: remainingCandidates
      )
    }
  }
}
