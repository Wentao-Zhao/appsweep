import AppUninstallerCore
import Darwin
import Foundation

@main
struct TestRunner {
  static func main() {
    let recorder = TestRecorder()

    testInstalledApplicationScannerReadsBundleMetadata(recorder)
    testResidueScannerMatchesInstalledApplicationResidues(recorder)
    testOrphanResidueScannerGroupsDeletedAppResidues(recorder)
    testOrphanResidueScannerExcludesAppleSystemResidues(recorder)
    testOrphanResidueScannerExcludesHighRiskSystemAndDeveloperResidues(recorder)
    testCleanupTargetFilterSeparatesInstalledAppsAndOrphanResidues(recorder)
    testCleanupTargetFilterSearchesTitleSubtitleAndPaths(recorder)
    testCleanupBatchSelectionReturnsOnlyOrphanResidues(recorder)
    testCleanupDeletionReducerRemovesSucceededCandidates(recorder)
    testCleanupDeletionReducerKeepsFailuresAndConvertsDeletedApp(recorder)

    if recorder.failures.isEmpty {
      print("PASS: \(recorder.checkCount) checks")
      exit(0)
    }

    for failure in recorder.failures {
      print("FAIL: \(failure)")
    }
    print("\(recorder.failures.count) failures across \(recorder.checkCount) checks")
    exit(1)
  }

  private static func testInstalledApplicationScannerReadsBundleMetadata(_ recorder: TestRecorder) {
    withTemporaryDirectory { root in
      let applicationsURL = root.appendingPathComponent("Applications", isDirectory: true)
      let appURL = applicationsURL.appendingPathComponent("Demo.app", isDirectory: true)
      createDemoApp(
        at: appURL,
        bundleIdentifier: "com.acme.demo",
        displayName: "Demo App"
      )

      let scanner = InstalledApplicationScanner(applicationDirectories: [applicationsURL])
      let apps = scanner.scan()

      recorder.expect(apps.count == 1, "scanner returns one app bundle")
      recorder.expect(apps.first?.displayName == "Demo App", "scanner reads display name from Info.plist")
      recorder.expect(apps.first?.bundleIdentifier == "com.acme.demo", "scanner reads bundle identifier")
      recorder.expect(
        normalizedPath(apps.first?.bundleURL.path) == normalizedPath(appURL.path),
        "scanner keeps app bundle path"
      )
      recorder.expect((apps.first?.sizeBytes ?? 0) > 0, "scanner calculates app size")
    }
  }

  private static func testResidueScannerMatchesInstalledApplicationResidues(_ recorder: TestRecorder) {
    withTemporaryDirectory { home in
      makeFile(home.appendingPathComponent("Library/Preferences/com.acme.demo.plist"))
      makeFile(home.appendingPathComponent("Library/Caches/com.acme.demo/cache.db"))
      makeFile(home.appendingPathComponent("Library/Application Support/Demo App/state.json"))
      makeFile(home.appendingPathComponent("Library/Caches/com.other.app/cache.db"))

      let app = InstalledApplication(
        displayName: "Demo App",
        bundleIdentifier: "com.acme.demo",
        bundleURL: URL(fileURLWithPath: "/Applications/Demo.app"),
        sizeBytes: 12
      )
      let scanner = ResidueScanner(homeDirectory: home)
      let residues = scanner.scanResidues(for: app)
      let homePath = normalizedPath(home.path)
      let relativePaths = Set(
        residues.map {
          normalizedPath($0.url.path).replacingOccurrences(of: homePath + "/", with: "")
        }
      )

      recorder.expect(relativePaths.contains("Library/Preferences/com.acme.demo.plist"), "residue scanner matches preference plist by bundle id")
      recorder.expect(relativePaths.contains("Library/Caches/com.acme.demo"), "residue scanner matches cache directory by bundle id")
      recorder.expect(relativePaths.contains("Library/Application Support/Demo App"), "residue scanner matches Application Support by display name")
      recorder.expect(!relativePaths.contains("Library/Caches/com.other.app"), "residue scanner excludes unrelated bundle ids")
    }
  }

  private static func testOrphanResidueScannerGroupsDeletedAppResidues(_ recorder: TestRecorder) {
    withTemporaryDirectory { home in
      makeFile(home.appendingPathComponent("Library/Caches/com.deleted.demo/cache.db"))
      makeFile(home.appendingPathComponent("Library/Preferences/com.deleted.demo.plist"))
      makeFile(home.appendingPathComponent("Library/Containers/com.installed.keep/data.db"))

      let installed = InstalledApplication(
        displayName: "Keep",
        bundleIdentifier: "com.installed.keep",
        bundleURL: URL(fileURLWithPath: "/Applications/Keep.app"),
        sizeBytes: 10
      )
      let scanner = ResidueScanner(homeDirectory: home)
      let groups = scanner.scanOrphanResidues(installedApplications: [installed])

      recorder.expect(groups.count == 1, "orphan scanner excludes residues for installed apps")
      recorder.expect(groups.first?.identity == "com.deleted.demo", "orphan scanner groups deleted app residues by bundle id")
      recorder.expect(groups.first?.items.count == 2, "orphan scanner keeps all files for deleted bundle id")
    }
  }

  private static func testOrphanResidueScannerExcludesAppleSystemResidues(_ recorder: TestRecorder) {
    withTemporaryDirectory { home in
      makeFile(home.appendingPathComponent("Library/Preferences/com.apple.appstored.plist"))
      makeFile(home.appendingPathComponent("Library/Containers/com.apple.archiveutility/cache.db"))
      makeFile(home.appendingPathComponent("Library/Group Containers/group.com.apple.ArchiveUtility.PKSignedContainer/state.db"))
      makeFile(home.appendingPathComponent("Library/Caches/com.deleted.thirdparty/cache.db"))

      let scanner = ResidueScanner(homeDirectory: home)
      let groups = scanner.scanOrphanResidues(installedApplications: [])

      recorder.expect(groups.map(\.identity) == ["com.deleted.thirdparty"], "orphan scanner excludes Apple system bundle ids")
    }
  }

  private static func testOrphanResidueScannerExcludesHighRiskSystemAndDeveloperResidues(_ recorder: TestRecorder) {
    withTemporaryDirectory { home in
      makeFile(home.appendingPathComponent("Library/Caches/com.apple.dt.Xcode/cache.db"))
      makeFile(home.appendingPathComponent("Library/Preferences/org.swift.swiftpm.plist"))
      makeFile(home.appendingPathComponent("Library/Caches/org.cocoapods.CocoaPods/cache.db"))
      makeFile(home.appendingPathComponent("Library/Caches/homebrew.cache/cache.db"))
      makeFile(home.appendingPathComponent("Library/Caches/com.microsoft.teams2/cache.db"))

      let scanner = ResidueScanner(homeDirectory: home)
      let groups = scanner.scanOrphanResidues(installedApplications: [])

      recorder.expect(groups.map(\.identity) == ["com.microsoft.teams2"], "orphan scanner keeps third-party app residues and excludes high-risk system/developer caches")
    }
  }

  private static func testCleanupTargetFilterSeparatesInstalledAppsAndOrphanResidues(_ recorder: TestRecorder) {
    let targets = sampleCleanupTargets()

    recorder.expect(
      CleanupTargetFilter.filteredRows(targets: targets, category: .all, searchText: "").map(\.sectionTitle) == ["App", "残留文件"],
      "filter keeps app and residue sections when both categories exist"
    )
    recorder.expect(
      CleanupTargetFilter.filteredRows(targets: targets, category: .installedApps, searchText: "").map(\.sectionTitle) == ["App"],
      "filter can show only installed apps"
    )
    recorder.expect(
      CleanupTargetFilter.filteredRows(targets: targets, category: .orphanResidues, searchText: "").map(\.sectionTitle) == ["残留文件"],
      "filter can show only orphan residues"
    )
  }

  private static func testCleanupTargetFilterSearchesTitleSubtitleAndPaths(_ recorder: TestRecorder) {
    let targets = sampleCleanupTargets()

    let subtitleResult = CleanupTargetFilter.filteredRows(
      targets: targets,
      category: .all,
      searchText: "com.acme"
    )
    recorder.expect(
      subtitleResult.flatMap(\.targets).map(\.title) == ["Demo App"],
      "search matches bundle id subtitles"
    )

    let pathResult = CleanupTargetFilter.filteredRows(
      targets: targets,
      category: .all,
      searchText: "deleted.cache"
    )
    recorder.expect(
      pathResult.flatMap(\.targets).map(\.title) == ["com.deleted.demo"],
      "search matches residue paths"
    )
  }

  private static func testCleanupBatchSelectionReturnsOnlyOrphanResidues(_ recorder: TestRecorder) {
    let targets = sampleCleanupTargets()
    let candidates = CleanupBatchSelection.orphanResidueCandidates(from: targets)

    recorder.expect(candidates.count == 1, "batch selection only returns orphan residue candidates")
    recorder.expect(candidates.first?.url.path.contains("com.deleted.demo") == true, "batch selection keeps orphan residue paths")
  }

  private static func testCleanupDeletionReducerRemovesSucceededCandidates(_ recorder: TestRecorder) {
    let targets = sampleCleanupTargets()
    let deletedURL = URL(fileURLWithPath: "/Users/test/Library/Caches/com.deleted.demo/deleted.cache")

    let updated = CleanupDeletionReducer.applying(
      succeededURLs: [deletedURL],
      to: targets
    )

    recorder.expect(updated.count == 1, "deletion reducer removes a target when all candidates succeeded")
    recorder.expect(updated.first?.kind == .installedApp, "deletion reducer keeps unrelated installed apps")
  }

  private static func testCleanupDeletionReducerKeepsFailuresAndConvertsDeletedApp(_ recorder: TestRecorder) {
    let appURL = URL(fileURLWithPath: "/Applications/Demo.app")
    let cacheURL = URL(fileURLWithPath: "/Users/test/Library/Caches/com.acme.demo")
    let target = CleanupTargetModel(
      kind: .installedApp,
      title: "Demo App",
      subtitle: "com.acme.demo",
      candidates: [
        CleanupCandidateModel(
          url: appURL,
          title: "Demo App",
          kindTitle: "App 本体",
          sizeBytes: 10,
          riskTitle: "需确认",
          isSelected: true
        ),
        CleanupCandidateModel(
          url: cacheURL,
          title: "com.acme.demo",
          kindTitle: "缓存",
          sizeBytes: 20,
          riskTitle: "低风险",
          isSelected: true
        ),
      ]
    )

    let updated = CleanupDeletionReducer.applying(
      succeededURLs: [appURL],
      to: [target]
    )

    recorder.expect(updated.count == 1, "deletion reducer keeps candidates that were not deleted")
    recorder.expect(updated.first?.kind == .orphanResidue, "deletion reducer moves leftovers to the residue section after app deletion")
    recorder.expect(updated.first?.candidates.map(\.url) == [cacheURL], "deletion reducer preserves failed or unselected candidates")
  }

  private static func createDemoApp(
    at appURL: URL,
    bundleIdentifier: String,
    displayName: String
  ) {
    let contentsURL = appURL.appendingPathComponent("Contents", isDirectory: true)
    let macOSURL = contentsURL.appendingPathComponent("MacOS", isDirectory: true)
    makeDirectory(macOSURL)
    makeFile(macOSURL.appendingPathComponent("DemoExecutable"), contents: "binary")

    let plist: [String: Any] = [
      "CFBundleIdentifier": bundleIdentifier,
      "CFBundleDisplayName": displayName,
      "CFBundleExecutable": "DemoExecutable",
    ]
    let data = try! PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    makeFile(contentsURL.appendingPathComponent("Info.plist"), data: data)
  }

  private static func sampleCleanupTargets() -> [CleanupTargetModel] {
    [
      CleanupTargetModel(
        kind: .installedApp,
        title: "Demo App",
        subtitle: "com.acme.demo",
        candidates: [
          CleanupCandidateModel(
            url: URL(fileURLWithPath: "/Applications/Demo.app"),
            title: "Demo App",
            kindTitle: "App 本体",
            sizeBytes: 10,
            riskTitle: "需确认",
            isSelected: true
          )
        ]
      ),
      CleanupTargetModel(
        kind: .orphanResidue,
        title: "com.deleted.demo",
        subtitle: "已删除 App 残留",
        candidates: [
          CleanupCandidateModel(
            url: URL(fileURLWithPath: "/Users/test/Library/Caches/com.deleted.demo/deleted.cache"),
            title: "deleted.cache",
            kindTitle: "缓存",
            sizeBytes: 20,
            riskTitle: "低风险",
            isSelected: true
          )
        ]
      ),
    ]
  }

  private static func withTemporaryDirectory(_ body: (URL) -> Void) {
    let root = URL(fileURLWithPath: NSTemporaryDirectory())
      .resolvingSymlinksInPath()
      .appendingPathComponent("AppUninstallerTests-\(UUID().uuidString)", isDirectory: true)
    makeDirectory(root)
    defer { try? FileManager.default.removeItem(at: root) }
    body(root)
  }

  private static func makeDirectory(_ url: URL) {
    try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
  }

  private static func makeFile(_ url: URL, contents: String = "data") {
    makeFile(url, data: Data(contents.utf8))
  }

  private static func makeFile(_ url: URL, data: Data) {
    try! FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! data.write(to: url)
  }

  private static func normalizedPath(_ path: String?) -> String {
    guard let path else {
      return ""
    }
    if path.hasPrefix("/var/") {
      return "/private" + path
    }
    return path
  }
}

private final class TestRecorder {
  private(set) var checkCount = 0
  private(set) var failures: [String] = []

  func expect(_ condition: Bool, _ message: String) {
    checkCount += 1
    if !condition {
      failures.append(message)
    }
  }
}
