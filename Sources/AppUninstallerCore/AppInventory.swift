import Foundation

public struct InstalledApplication: Equatable, Identifiable {
  public var id: String { bundleURL.path }

  public let displayName: String
  public let bundleIdentifier: String?
  public let bundleURL: URL
  public let sizeBytes: Int64

  public init(
    displayName: String,
    bundleIdentifier: String?,
    bundleURL: URL,
    sizeBytes: Int64
  ) {
    self.displayName = displayName
    self.bundleIdentifier = bundleIdentifier
    self.bundleURL = bundleURL
    self.sizeBytes = sizeBytes
  }
}

public final class InstalledApplicationScanner {
  private let applicationDirectories: [URL]
  private let fileManager: FileManager

  public init(
    applicationDirectories: [URL] = InstalledApplicationScanner.defaultApplicationDirectories(),
    fileManager: FileManager = .default
  ) {
    self.applicationDirectories = applicationDirectories
    self.fileManager = fileManager
  }

  public func scan(
    onProgress: ((Int, Int) -> Void)? = nil
  ) -> [InstalledApplication] {
    var appURLs: [URL] = []

    for directory in applicationDirectories {
      guard
        let children = try? fileManager.contentsOfDirectory(
          at: directory,
          includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .totalFileAllocatedSizeKey],
          options: [.skipsHiddenFiles]
        )
      else {
        continue
      }

      appURLs.append(contentsOf: children.filter { $0.pathExtension == "app" })
    }

    var apps: [InstalledApplication] = []
    for (index, appURL) in appURLs.enumerated() {
      if let app = application(at: appURL) {
        apps.append(app)
      }
      onProgress?(index + 1, appURLs.count)
    }

    return apps.sorted {
      $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
    }
  }

  public static func defaultApplicationDirectories() -> [URL] {
    let fileManager = FileManager.default
    var directories = [URL(fileURLWithPath: "/Applications", isDirectory: true)]

    if let home = fileManager.homeDirectoryForCurrentUser as URL? {
      directories.append(home.appendingPathComponent("Applications", isDirectory: true))
    }

    return directories
  }

  private func application(at appURL: URL) -> InstalledApplication? {
    let infoURL = appURL
      .appendingPathComponent("Contents", isDirectory: true)
      .appendingPathComponent("Info.plist")

    guard
      let data = try? Data(contentsOf: infoURL),
      let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
      let dictionary = plist as? [String: Any]
    else {
      return nil
    }

    let displayName =
      dictionary["CFBundleDisplayName"] as? String ??
      dictionary["CFBundleName"] as? String ??
      appURL.deletingPathExtension().lastPathComponent

    let bundleIdentifier = dictionary["CFBundleIdentifier"] as? String
    let sizeBytes = FileSizeCalculator.size(of: appURL, fileManager: fileManager)

    return InstalledApplication(
      displayName: displayName,
      bundleIdentifier: bundleIdentifier,
      bundleURL: appURL,
      sizeBytes: sizeBytes
    )
  }
}

enum FileSizeCalculator {
  static func size(of url: URL, fileManager: FileManager = .default) -> Int64 {
    let keys: Set<URLResourceKey> = [
      .isRegularFileKey,
      .fileSizeKey,
      .totalFileAllocatedSizeKey,
    ]

    if let values = try? url.resourceValues(forKeys: keys),
       values.isRegularFile == true {
      return Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
    }

    guard let enumerator = fileManager.enumerator(
      at: url,
      includingPropertiesForKeys: Array(keys),
      options: [.skipsHiddenFiles]
    ) else {
      return 0
    }

    var total: Int64 = 0
    for case let childURL as URL in enumerator {
      guard
        let values = try? childURL.resourceValues(forKeys: keys),
        values.isRegularFile == true
      else {
        continue
      }
      total += Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
    }

    return total
  }
}
