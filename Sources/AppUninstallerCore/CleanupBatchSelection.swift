import Foundation

public enum CleanupBatchSelection {
  public static func orphanResidueCandidates(
    from targets: [CleanupTargetModel]
  ) -> [CleanupCandidateModel] {
    targets
      .filter { $0.kind == .orphanResidue }
      .flatMap(\.candidates)
  }
}

