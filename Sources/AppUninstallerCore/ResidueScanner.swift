import Foundation

public enum ResidueKind: String, CaseIterable, Equatable {
  case applicationSupport
  case cache
  case preference
  case container
  case groupContainer
  case savedState
  case log
  case webKit
  case httpStorage
  case cookie

  public var displayName: String {
    switch self {
    case .applicationSupport:
      return "Application Support"
    case .cache:
      return "缓存"
    case .preference:
      return "偏好设置"
    case .container:
      return "沙盒容器"
    case .groupContainer:
      return "共享容器"
    case .savedState:
      return "窗口状态"
    case .log:
      return "日志"
    case .webKit:
      return "WebKit 数据"
    case .httpStorage:
      return "HTTP 缓存"
    case .cookie:
      return "Cookie"
    }
  }
}

public enum ResidueRisk: String, Equatable {
  case low
  case medium

  public var displayName: String {
    switch self {
    case .low:
      return "低风险"
    case .medium:
      return "需确认"
    }
  }
}

public struct ResidueItem: Equatable, Identifiable {
  public var id: String { url.path }

  public let url: URL
  public let kind: ResidueKind
  public let sizeBytes: Int64
  public let matchedIdentity: String
  public let risk: ResidueRisk

  public init(
    url: URL,
    kind: ResidueKind,
    sizeBytes: Int64,
    matchedIdentity: String,
    risk: ResidueRisk
  ) {
    self.url = url
    self.kind = kind
    self.sizeBytes = sizeBytes
    self.matchedIdentity = matchedIdentity
    self.risk = risk
  }
}

public struct OrphanResidueGroup: Equatable, Identifiable {
  public var id: String { identity }

  public let identity: String
  public let items: [ResidueItem]

  public var totalSizeBytes: Int64 {
    items.reduce(0) { $0 + $1.sizeBytes }
  }

  public init(identity: String, items: [ResidueItem]) {
    self.identity = identity
    self.items = items
  }
}

public final class ResidueScanner {
  private let homeDirectory: URL
  private let fileManager: FileManager

  public init(
    homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
    fileManager: FileManager = .default
  ) {
    self.homeDirectory = homeDirectory
    self.fileManager = fileManager
  }

  public func scanResidues(for app: InstalledApplication) -> [ResidueItem] {
    let identity = AppResidueIdentity(app: app)
    var results: [ResidueItem] = []

    for location in ResidueLocation.all {
      for childURL in children(in: location) {
        guard let matchedIdentity = location.matchedIdentity(
          for: childURL.lastPathComponent,
          appIdentity: identity
        ) else {
          continue
        }

        results.append(
          ResidueItem(
            url: childURL,
            kind: location.kind,
            sizeBytes: FileSizeCalculator.size(of: childURL, fileManager: fileManager),
            matchedIdentity: matchedIdentity,
            risk: location.risk
          )
        )
      }
    }

    return uniqueSorted(results)
  }

  public func scanOrphanResidues(
    installedApplications: [InstalledApplication]
  ) -> [OrphanResidueGroup] {
    let installedBundleIDs = Set(
      installedApplications
        .compactMap(\.bundleIdentifier)
        .map { $0.lowercased() }
    )
    var grouped: [String: [ResidueItem]] = [:]

    for location in ResidueLocation.all {
      for childURL in children(in: location) {
        guard let identity = BundleIdentifierParser.parse(fromResidueName: childURL.lastPathComponent) else {
          continue
        }

        guard !installedBundleIDs.contains(identity.lowercased()) else {
          continue
        }

        grouped[identity, default: []].append(
          ResidueItem(
            url: childURL,
            kind: location.kind,
            sizeBytes: FileSizeCalculator.size(of: childURL, fileManager: fileManager),
            matchedIdentity: identity,
            risk: location.risk
          )
        )
      }
    }

    return grouped
      .map { identity, items in
        OrphanResidueGroup(identity: identity, items: uniqueSorted(items))
      }
      .sorted {
        $0.identity.localizedCaseInsensitiveCompare($1.identity) == .orderedAscending
      }
  }

  private func children(in location: ResidueLocation) -> [URL] {
    let baseURL = homeDirectory.appendingPathComponent(location.relativePath, isDirectory: true)
    guard
      let children = try? fileManager.contentsOfDirectory(
        at: baseURL,
        includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .totalFileAllocatedSizeKey],
        options: [.skipsHiddenFiles]
      )
    else {
      return []
    }

    return children
  }
}

private struct ResidueLocation {
  let relativePath: String
  let kind: ResidueKind
  let risk: ResidueRisk
  let matchPolicy: MatchPolicy

  enum MatchPolicy {
    case exactNameOrBundle
    case bundleID
    case bundleIDSuffix(String)
    case bundleIDContains
  }

  static let all: [ResidueLocation] = [
    ResidueLocation(relativePath: "Library/Application Support", kind: .applicationSupport, risk: .medium, matchPolicy: .exactNameOrBundle),
    ResidueLocation(relativePath: "Library/Caches", kind: .cache, risk: .low, matchPolicy: .exactNameOrBundle),
    ResidueLocation(relativePath: "Library/Preferences", kind: .preference, risk: .low, matchPolicy: .bundleIDSuffix(".plist")),
    ResidueLocation(relativePath: "Library/Containers", kind: .container, risk: .medium, matchPolicy: .bundleID),
    ResidueLocation(relativePath: "Library/Group Containers", kind: .groupContainer, risk: .medium, matchPolicy: .bundleIDContains),
    ResidueLocation(relativePath: "Library/Saved Application State", kind: .savedState, risk: .low, matchPolicy: .bundleIDSuffix(".savedState")),
    ResidueLocation(relativePath: "Library/Logs", kind: .log, risk: .low, matchPolicy: .exactNameOrBundle),
    ResidueLocation(relativePath: "Library/WebKit", kind: .webKit, risk: .low, matchPolicy: .bundleID),
    ResidueLocation(relativePath: "Library/HTTPStorages", kind: .httpStorage, risk: .low, matchPolicy: .bundleIDContains),
    ResidueLocation(relativePath: "Library/Cookies", kind: .cookie, risk: .low, matchPolicy: .bundleIDSuffix(".binarycookies")),
  ]

  func matchedIdentity(for itemName: String, appIdentity: AppResidueIdentity) -> String? {
    switch matchPolicy {
    case .exactNameOrBundle:
      if let bundleID = appIdentity.bundleIdentifier, itemName == bundleID {
        return bundleID
      }
      if appIdentity.nameCandidates.contains(itemName) {
        return itemName
      }
      return nil

    case .bundleID:
      guard let bundleID = appIdentity.bundleIdentifier else {
        return nil
      }
      return itemName == bundleID ? bundleID : nil

    case let .bundleIDSuffix(suffix):
      guard let bundleID = appIdentity.bundleIdentifier else {
        return nil
      }
      return itemName == "\(bundleID)\(suffix)" ? bundleID : nil

    case .bundleIDContains:
      guard let bundleID = appIdentity.bundleIdentifier else {
        return nil
      }
      return itemName.contains(bundleID) ? bundleID : nil
    }
  }
}

private struct AppResidueIdentity {
  let bundleIdentifier: String?
  let nameCandidates: Set<String>

  init(app: InstalledApplication) {
    self.bundleIdentifier = app.bundleIdentifier
    self.nameCandidates = [
      app.displayName,
      app.bundleURL.deletingPathExtension().lastPathComponent,
    ].filter { !$0.isEmpty }.reduce(into: Set<String>()) { result, name in
      result.insert(name)
    }
  }
}

private enum BundleIdentifierParser {
  private static let commonReverseDNSPrefixes: Set<String> = [
    "app", "com", "dev", "io", "me", "net", "org", "tv",
  ]
  private static let reservedSystemPrefixes = [
    "com.apple.",
    "group.com.apple.",
    "org.swift.",
    "org.cocoapods.",
    "org.rust-lang.",
    "org.golang.",
  ]

  static func parse(fromResidueName name: String) -> String? {
    var candidate = name
    for suffix in [".plist", ".savedState", ".binarycookies", ".lockfile"] {
      if candidate.hasSuffix(suffix) {
        candidate.removeLast(suffix.count)
        break
      }
    }

    if candidate.hasPrefix("group.") {
      candidate.removeFirst("group.".count)
    }

    guard !isReservedSystemIdentity(candidate) else {
      return nil
    }

    let parts = candidate.split(separator: ".")
    guard
      parts.count >= 3,
      let first = parts.first,
      commonReverseDNSPrefixes.contains(String(first).lowercased())
    else {
      return nil
    }

    return candidate
  }

  private static func isReservedSystemIdentity(_ candidate: String) -> Bool {
    let lowercased = candidate.lowercased()
    return reservedSystemPrefixes.contains { prefix in
      lowercased.hasPrefix(prefix)
    }
  }
}

private func uniqueSorted(_ items: [ResidueItem]) -> [ResidueItem] {
  var seen = Set<String>()
  return items
    .filter { item in
      guard !seen.contains(item.url.path) else {
        return false
      }
      seen.insert(item.url.path)
      return true
    }
    .sorted {
      $0.url.path.localizedCaseInsensitiveCompare($1.url.path) == .orderedAscending
    }
}
