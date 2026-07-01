import Foundation

public enum CleanupTargetKind: Hashable, Sendable {
  case installedApp
  case orphanResidue

  public var sectionTitle: String {
    switch self {
    case .installedApp:
      return "App"
    case .orphanResidue:
      return "残留文件"
    }
  }

  public var subtitlePrefix: String {
    switch self {
    case .installedApp:
      return "已安装 App"
    case .orphanResidue:
      return "已删除 App 残留"
    }
  }
}

public enum CleanupTargetCategory: Int, CaseIterable, Sendable {
  case all
  case installedApps
  case orphanResidues

  public var displayName: String {
    switch self {
    case .all:
      return "全部"
    case .installedApps:
      return "App"
    case .orphanResidues:
      return "残留文件"
    }
  }
}

public struct CleanupCandidateModel: Equatable, Identifiable, Sendable {
  public var id: String { url.path }

  public let url: URL
  public let title: String
  public let kindTitle: String
  public let sizeBytes: Int64
  public let riskTitle: String
  public var isSelected: Bool

  public init(
    url: URL,
    title: String,
    kindTitle: String,
    sizeBytes: Int64,
    riskTitle: String,
    isSelected: Bool
  ) {
    self.url = url
    self.title = title
    self.kindTitle = kindTitle
    self.sizeBytes = sizeBytes
    self.riskTitle = riskTitle
    self.isSelected = isSelected
  }
}

public struct CleanupTargetModel: Equatable, Identifiable, Sendable {
  public var id: String { "\(kind.sectionTitle):\(title):\(subtitle)" }

  public let kind: CleanupTargetKind
  public let title: String
  public let subtitle: String
  public let candidates: [CleanupCandidateModel]

  public var totalSizeBytes: Int64 {
    candidates.reduce(0) { $0 + $1.sizeBytes }
  }

  public init(
    kind: CleanupTargetKind,
    title: String,
    subtitle: String,
    candidates: [CleanupCandidateModel]
  ) {
    self.kind = kind
    self.title = title
    self.subtitle = subtitle
    self.candidates = candidates
  }
}

public struct CleanupTargetSection: Equatable, Sendable {
  public let kind: CleanupTargetKind
  public let sectionTitle: String
  public let targets: [CleanupTargetModel]

  public init(kind: CleanupTargetKind, targets: [CleanupTargetModel]) {
    self.kind = kind
    self.sectionTitle = kind.sectionTitle
    self.targets = targets
  }
}

public enum CleanupTargetFilter {
  public static func filteredRows(
    targets: [CleanupTargetModel],
    category: CleanupTargetCategory,
    searchText: String
  ) -> [CleanupTargetSection] {
    let normalizedSearch = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let filtered = targets.filter { target in
      category.includes(target.kind) && target.matches(normalizedSearch)
    }

    return [
      section(kind: .installedApp, targets: filtered),
      section(kind: .orphanResidue, targets: filtered),
    ].compactMap { $0 }
  }

  private static func section(
    kind: CleanupTargetKind,
    targets: [CleanupTargetModel]
  ) -> CleanupTargetSection? {
    let sectionTargets = targets
      .filter { $0.kind == kind }
      .sorted {
        $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
      }

    guard !sectionTargets.isEmpty else {
      return nil
    }

    return CleanupTargetSection(kind: kind, targets: sectionTargets)
  }
}

private extension CleanupTargetCategory {
  func includes(_ kind: CleanupTargetKind) -> Bool {
    switch self {
    case .all:
      return true
    case .installedApps:
      return kind == .installedApp
    case .orphanResidues:
      return kind == .orphanResidue
    }
  }
}

private extension CleanupTargetModel {
  func matches(_ normalizedSearch: String) -> Bool {
    guard !normalizedSearch.isEmpty else {
      return true
    }

    let haystacks = [
      title,
      subtitle,
    ] + candidates.flatMap { candidate in
      [
        candidate.title,
        candidate.kindTitle,
        candidate.url.path,
      ]
    }

    return haystacks.contains {
      $0.lowercased().contains(normalizedSearch)
    }
  }
}
