import AppKit
import AppUninstallerCore

@MainActor
final class MainWindowController: NSWindowController {
  private enum TableID {
    static let targets = NSUserInterfaceItemIdentifier("targets")
    static let candidates = NSUserInterfaceItemIdentifier("candidates")
    static let sectionCell = NSUserInterfaceItemIdentifier("sectionCell")
    static let targetItemCell = NSUserInterfaceItemIdentifier("targetItemCell")
    static let candidateCheckboxCell = NSUserInterfaceItemIdentifier("candidateCheckboxCell")
    static let candidateTextCell = NSUserInterfaceItemIdentifier("candidateTextCell")
  }

  private enum TargetRow {
    case section(CleanupTargetSection)
    case target(CleanupTargetModel)

    var isSection: Bool {
      if case .section = self {
        return true
      }
      return false
    }
  }

  private struct TargetVisual {
    let icon: NSImage
    let backgroundColor: NSColor
  }

  private let targetTable = NSTableView()
  private let candidateTable = NSTableView()
  private let searchField = NSSearchField()
  private let categoryControl = NSSegmentedControl(
    labels: CleanupTargetCategory.allCases.map(\.displayName),
    trackingMode: .selectOne,
    target: nil,
    action: nil
  )
  private let scanButton = NSButton(title: "扫描", target: nil, action: nil)
  private let trashButton = NSButton(title: "移到废纸篓", target: nil, action: nil)
  private let progressIndicator = NSProgressIndicator()
  private let progressLabel = NSTextField(labelWithString: "")
  private let statusLabel = NSTextField(labelWithString: "点击扫描开始")
  private let detailTitleLabel = NSTextField(labelWithString: "请选择一个项目")
  private let detailSubtitleLabel = NSTextField(labelWithString: "")
  private let deletionService = TrashDeletionService()
  private let visualQueue = DispatchQueue(label: "AppSweep.visuals", qos: .utility)

  private var allTargets: [CleanupTargetModel] = []
  private var targetSections: [CleanupTargetSection] = []
  private var targetRows: [TargetRow] = []
  private var candidateRows: [CleanupCandidateModel] = []
  private var selectedTargetID: String?
  private var expandedSectionKinds: Set<CleanupTargetKind> = [.installedApp, .orphanResidue]
  private var allResiduesSelected = false
  private var lastSelectedTargetRow: Int?
  private var visualCache: [String: TargetVisual] = [:]
  private var visualLoadingIDs = Set<String>()

  init() {
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1280, height: 780),
      styleMask: [.titled, .closable, .miniaturizable, .resizable],
      backing: .buffered,
      defer: false
    )
    window.title = "AppSweep"
    window.minSize = NSSize(width: 1120, height: 660)
    window.center()

    super.init(window: window)
    buildInterface()
    scan()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  private var selectedCategory: CleanupTargetCategory {
    CleanupTargetCategory(rawValue: categoryControl.selectedSegment) ?? .all
  }

  private func buildInterface() {
    guard let contentView = window?.contentView else {
      return
    }

    contentView.wantsLayer = true
    contentView.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor

    let title = NSTextField(labelWithString: "AppSweep")
    title.font = .systemFont(ofSize: 28, weight: .semibold)
    title.textColor = .labelColor

    let subtitle = NSTextField(labelWithString: "卸载 App，并清理当前用户目录下的残留文件")
    subtitle.font = .systemFont(ofSize: 13, weight: .regular)
    subtitle.textColor = .secondaryLabelColor

    searchField.placeholderString = "搜索 App、Bundle ID 或残留路径"
    searchField.delegate = self
    searchField.sendsSearchStringImmediately = true
    searchField.translatesAutoresizingMaskIntoConstraints = false
    searchField.widthAnchor.constraint(equalToConstant: 250).isActive = true

    categoryControl.selectedSegment = CleanupTargetCategory.all.rawValue
    categoryControl.target = self
    categoryControl.action = #selector(categoryChanged)
    categoryControl.segmentStyle = .rounded
    categoryControl.translatesAutoresizingMaskIntoConstraints = false
    categoryControl.widthAnchor.constraint(equalToConstant: 210).isActive = true

    scanButton.target = self
    scanButton.action = #selector(scanButtonClicked)
    scanButton.bezelStyle = .rounded

    trashButton.target = self
    trashButton.action = #selector(trashButtonClicked)
    trashButton.bezelStyle = .rounded
    trashButton.isEnabled = false

    progressIndicator.isIndeterminate = false
    progressIndicator.minValue = 0
    progressIndicator.maxValue = 1
    progressIndicator.doubleValue = 0
    progressIndicator.controlSize = .small
    progressIndicator.isHidden = true

    progressLabel.font = .systemFont(ofSize: 12)
    progressLabel.textColor = .secondaryLabelColor
    progressLabel.isHidden = true

    statusLabel.font = .systemFont(ofSize: 12)
    statusLabel.textColor = .secondaryLabelColor

    let headerStack = NSStackView(views: [title, subtitle])
    headerStack.orientation = .vertical
    headerStack.alignment = .leading
    headerStack.spacing = 4

    let controlsStack = NSStackView(views: [searchField, categoryControl, scanButton, trashButton])
    controlsStack.orientation = .horizontal
    controlsStack.alignment = .centerY
    controlsStack.spacing = 10

    let topBar = NSStackView(views: [headerStack, NSView(), controlsStack])
    topBar.orientation = .horizontal
    topBar.alignment = .centerY
    topBar.spacing = 20

    let progressStack = NSStackView(views: [progressIndicator, progressLabel])
    progressStack.orientation = .horizontal
    progressStack.alignment = .centerY
    progressStack.spacing = 10
    progressIndicator.translatesAutoresizingMaskIntoConstraints = false
    progressIndicator.widthAnchor.constraint(equalToConstant: 220).isActive = true

    configureTargetTable()
    configureCandidateTable()

    let targetScrollView = NSScrollView()
    targetScrollView.documentView = targetTable
    targetScrollView.hasVerticalScroller = true
    targetScrollView.borderType = .noBorder
    targetScrollView.translatesAutoresizingMaskIntoConstraints = false
    targetScrollView.drawsBackground = false

    detailTitleLabel.font = .systemFont(ofSize: 19, weight: .semibold)
    detailTitleLabel.textColor = .labelColor
    detailTitleLabel.lineBreakMode = .byTruncatingTail

    detailSubtitleLabel.font = .systemFont(ofSize: 12)
    detailSubtitleLabel.textColor = .secondaryLabelColor
    detailSubtitleLabel.lineBreakMode = .byTruncatingMiddle

    let candidateScrollView = NSScrollView()
    candidateScrollView.documentView = candidateTable
    candidateScrollView.hasVerticalScroller = true
    candidateScrollView.hasHorizontalScroller = true
    candidateScrollView.borderType = .noBorder
    candidateScrollView.drawsBackground = false

    let detailHeaderStack = NSStackView(views: [detailTitleLabel, detailSubtitleLabel])
    detailHeaderStack.orientation = .vertical
    detailHeaderStack.alignment = .leading
    detailHeaderStack.spacing = 3

    let detailStack = NSStackView(views: [detailHeaderStack, candidateScrollView])
    detailStack.orientation = .vertical
    detailStack.alignment = .width
    detailStack.spacing = 12

    let leftPaneStack = NSStackView(views: [targetScrollView])
    leftPaneStack.orientation = .vertical
    leftPaneStack.alignment = .width
    leftPaneStack.spacing = 0

    let leftPane = NSView()
    leftPane.addSubview(leftPaneStack)
    leftPaneStack.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      leftPaneStack.leadingAnchor.constraint(equalTo: leftPane.leadingAnchor),
      leftPaneStack.trailingAnchor.constraint(equalTo: leftPane.trailingAnchor),
      leftPaneStack.topAnchor.constraint(equalTo: leftPane.topAnchor),
      leftPaneStack.bottomAnchor.constraint(equalTo: leftPane.bottomAnchor),
    ])

    let rightPane = NSView()
    rightPane.addSubview(detailStack)
    detailStack.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      detailStack.leadingAnchor.constraint(equalTo: rightPane.leadingAnchor),
      detailStack.trailingAnchor.constraint(equalTo: rightPane.trailingAnchor),
      detailStack.topAnchor.constraint(equalTo: rightPane.topAnchor),
      detailStack.bottomAnchor.constraint(equalTo: rightPane.bottomAnchor),
      rightPane.widthAnchor.constraint(greaterThanOrEqualToConstant: 620),
    ])

    let contentContainer = NSView()
    contentContainer.addSubview(leftPane)
    contentContainer.addSubview(rightPane)

    contentView.addSubview(topBar)
    contentView.addSubview(progressStack)
    contentView.addSubview(contentContainer)
    contentView.addSubview(statusLabel)

    topBar.translatesAutoresizingMaskIntoConstraints = false
    progressStack.translatesAutoresizingMaskIntoConstraints = false
    contentContainer.translatesAutoresizingMaskIntoConstraints = false
    leftPane.translatesAutoresizingMaskIntoConstraints = false
    rightPane.translatesAutoresizingMaskIntoConstraints = false
    statusLabel.translatesAutoresizingMaskIntoConstraints = false

    NSLayoutConstraint.activate([
      topBar.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 28),
      topBar.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -28),
      topBar.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 24),

      progressStack.leadingAnchor.constraint(equalTo: topBar.leadingAnchor),
      progressStack.trailingAnchor.constraint(lessThanOrEqualTo: topBar.trailingAnchor),
      progressStack.topAnchor.constraint(equalTo: topBar.bottomAnchor, constant: 12),

      contentContainer.leadingAnchor.constraint(equalTo: topBar.leadingAnchor),
      contentContainer.trailingAnchor.constraint(equalTo: topBar.trailingAnchor),
      contentContainer.topAnchor.constraint(equalTo: progressStack.bottomAnchor, constant: 16),
      contentContainer.bottomAnchor.constraint(equalTo: statusLabel.topAnchor, constant: -10),
      contentContainer.heightAnchor.constraint(greaterThanOrEqualToConstant: 520),

      leftPane.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
      leftPane.topAnchor.constraint(equalTo: contentContainer.topAnchor),
      leftPane.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor),
      leftPane.widthAnchor.constraint(equalToConstant: 420),

      rightPane.leadingAnchor.constraint(equalTo: leftPane.trailingAnchor, constant: 18),
      rightPane.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
      rightPane.topAnchor.constraint(equalTo: contentContainer.topAnchor),
      rightPane.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor),

      statusLabel.leadingAnchor.constraint(equalTo: topBar.leadingAnchor),
      statusLabel.trailingAnchor.constraint(equalTo: topBar.trailingAnchor),
      statusLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -18),
    ])
  }

  private func configureTargetTable() {
    targetTable.identifier = TableID.targets
    targetTable.headerView = nil
    targetTable.rowHeight = 64
    targetTable.intercellSpacing = NSSize(width: 0, height: 1)
    targetTable.delegate = self
    targetTable.dataSource = self
    targetTable.allowsMultipleSelection = false
    targetTable.selectionHighlightStyle = .none
    targetTable.columnAutoresizingStyle = .uniformColumnAutoresizingStyle

    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("target"))
    column.title = "项目"
    column.width = 420
    targetTable.addTableColumn(column)
  }

  private func configureCandidateTable() {
    candidateTable.identifier = TableID.candidates
    candidateTable.rowHeight = 42
    candidateTable.delegate = self
    candidateTable.dataSource = self
    candidateTable.allowsMultipleSelection = false
    candidateTable.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle

    addCandidateColumn("selected", title: "", width: 42)
    addCandidateColumn("kind", title: "类型", width: 125)
    addCandidateColumn("path", title: "路径", width: 560)
    addCandidateColumn("size", title: "大小", width: 105)
    addCandidateColumn("risk", title: "风险", width: 90)
  }

  private func addCandidateColumn(_ id: String, title: String, width: CGFloat) {
    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
    column.title = title
    column.width = width
    candidateTable.addTableColumn(column)
  }

  @objc private func scanButtonClicked() {
    scan()
  }

  @objc private func categoryChanged() {
    refreshFilteredTargets(preserveSelection: true)
  }

  @objc private func toggleAllResiduesSelection() {
    let residues = CleanupBatchSelection.orphanResidueCandidates(from: allTargets)
    guard !residues.isEmpty else {
      return
    }

    selectedTargetID = nil
    lastSelectedTargetRow = nil
    targetTable.deselectAll(nil)
    allResiduesSelected.toggle()

    if allResiduesSelected {
      candidateRows = residues.map { candidate in
        var selected = candidate
        selected.isSelected = true
        return selected
      }
      detailTitleLabel.stringValue = "已选择全部残留文件 · \(candidateRows.count) 项"
      detailSubtitleLabel.stringValue = "点击“移到废纸篓”前仍会弹出确认"
    } else {
      candidateRows = []
      detailTitleLabel.stringValue = "已取消选择全部残留文件"
      detailSubtitleLabel.stringValue = "可以重新点击残留文件分组上的“全选”"
    }

    candidateTable.reloadData()
    reloadResidueSectionHeader()
    updateTrashButton()
  }

  @objc private func trashButtonClicked() {
    let selectedRows = candidateRows.filter(\.isSelected)
    guard !selectedRows.isEmpty else {
      return
    }

    let alert = NSAlert()
    alert.messageText = "移动 \(selectedRows.count) 项到废纸篓？"
    alert.informativeText = "第一版不会永久删除文件。你可以从系统废纸篓恢复这些内容。"
    alert.alertStyle = .warning
    alert.addButton(withTitle: "移到废纸篓")
    alert.addButton(withTitle: "取消")

    guard alert.runModal() == .alertFirstButtonReturn else {
      return
    }

    let results = deletionService.moveToTrash(selectedRows.map(\.url))
    let succeededURLs = results.filter(\.succeeded).map(\.url)
    let failures = results.filter { !$0.succeeded }

    applyDeletionResults(succeededURLs)

    if failures.isEmpty {
      presentMessage("已移动到废纸篓", informativeText: "当前列表已更新，无需重新扫描。")
    } else {
      presentMessage(
        "部分项目无法移动",
        informativeText: failures.map { "\($0.url.path): \($0.error?.localizedDescription ?? "未知错误")" }.joined(separator: "\n")
      )
    }
  }

  private func applyDeletionResults(_ succeededURLs: [URL]) {
    guard !succeededURLs.isEmpty else {
      return
    }

    let previousTargetIDs = Set(allTargets.map(\.id))
    allTargets = CleanupDeletionReducer.applying(
      succeededURLs: succeededURLs,
      to: allTargets
    )
    let remainingTargetIDs = Set(allTargets.map(\.id))
    for removedID in previousTargetIDs.subtracting(remainingTargetIDs) {
      visualCache.removeValue(forKey: removedID)
      visualLoadingIDs.remove(removedID)
    }

    allResiduesSelected = false
    refreshFilteredTargets(preserveSelection: true)
  }

  @objc private func candidateCheckboxChanged(_ sender: NSButton) {
    let row = sender.tag
    guard candidateRows.indices.contains(row) else {
      return
    }

    candidateRows[row].isSelected = sender.state == .on
    updateTrashButton()
  }

  private func scan() {
    scanButton.isEnabled = false
    trashButton.isEnabled = false
    searchField.isEnabled = false
    categoryControl.isEnabled = false
    setScanProgress(message: "准备扫描...", fraction: 0.02, isVisible: true)
    statusLabel.stringValue = "正在扫描应用和残留文件..."
    detailTitleLabel.stringValue = "扫描中"
    detailSubtitleLabel.stringValue = ""
    candidateRows = []
    allTargets = []
    targetSections = []
    targetRows = []
    selectedTargetID = nil
    allResiduesSelected = false
    lastSelectedTargetRow = nil
    visualCache = [:]
    visualLoadingIDs = []
    targetTable.reloadData()
    candidateTable.reloadData()

    DispatchQueue.global(qos: .userInitiated).async {
      let appScanner = InstalledApplicationScanner()
      let residueScanner = ResidueScanner()
      let apps = appScanner.scan { scanned, total in
        let fraction = total == 0 ? 0.18 : 0.05 + (Double(scanned) / Double(total)) * 0.25
        DispatchQueue.main.async {
          self.setScanProgress(
            message: "扫描应用 \(scanned)/\(max(total, 1))",
            fraction: fraction,
            isVisible: true
          )
        }
      }

      var scannedTargets: [CleanupTargetModel] = []
      scannedTargets.reserveCapacity(apps.count)

      for (index, app) in apps.enumerated() {
        let residues = residueScanner.scanResidues(for: app)
        let appCandidate = CleanupCandidateModel(
          url: app.bundleURL,
          title: app.displayName,
          kindTitle: "App 本体",
          sizeBytes: app.sizeBytes,
          riskTitle: "需确认",
          isSelected: true
        )
        let residueCandidates = residues.map {
          CleanupCandidateModel(
            url: $0.url,
            title: $0.url.lastPathComponent,
            kindTitle: $0.kind.displayName,
            sizeBytes: $0.sizeBytes,
            riskTitle: $0.risk.displayName,
            isSelected: true
          )
        }

        scannedTargets.append(CleanupTargetModel(
          kind: .installedApp,
          title: app.displayName,
          subtitle: app.bundleIdentifier ?? app.bundleURL.path,
          candidates: [appCandidate] + residueCandidates
        ))

        let fraction = apps.isEmpty ? 0.55 : 0.30 + (Double(index + 1) / Double(apps.count)) * 0.45
        DispatchQueue.main.async {
          self.setScanProgress(
            message: "扫描残留 \(index + 1)/\(apps.count)",
            fraction: fraction,
            isVisible: true
          )
        }
      }

      DispatchQueue.main.async {
        self.setScanProgress(message: "识别已删除 App 残留...", fraction: 0.82, isVisible: true)
      }

      let orphanTargets = residueScanner.scanOrphanResidues(installedApplications: apps).map { group in
        CleanupTargetModel(
          kind: .orphanResidue,
          title: group.identity,
          subtitle: "已删除 App 残留",
          candidates: group.items.map {
            CleanupCandidateModel(
              url: $0.url,
              title: $0.url.lastPathComponent,
              kindTitle: $0.kind.displayName,
              sizeBytes: $0.sizeBytes,
              riskTitle: $0.risk.displayName,
              isSelected: true
            )
          }
        )
      }

      scannedTargets.append(contentsOf: orphanTargets)

      DispatchQueue.main.async {
        self.setScanProgress(message: "整理扫描结果...", fraction: 0.96, isVisible: true)
        self.applyScanResults(scannedTargets)
      }
    }
  }

  private func applyScanResults(_ scannedTargets: [CleanupTargetModel]) {
    allTargets = scannedTargets
    scanButton.isEnabled = true
    searchField.isEnabled = true
    categoryControl.isEnabled = true
    setScanProgress(message: "扫描完成", fraction: 1, isVisible: false)
    refreshFilteredTargets(preserveSelection: false)
  }

  private func refreshFilteredTargets(preserveSelection: Bool) {
    let previousSelection = preserveSelection ? selectedTargetID : nil
    targetSections = CleanupTargetFilter.filteredRows(
      targets: allTargets,
      category: selectedCategory,
      searchText: searchField.stringValue
    )
    targetRows = targetSections.flatMap { section in
      let children = expandedSectionKinds.contains(section.kind)
        ? section.targets.map(TargetRow.target)
        : []
      return [TargetRow.section(section)] + children
    }
    lastSelectedTargetRow = nil

    targetTable.reloadData()

    if targetRows.isEmpty {
      selectedTargetID = nil
      detailTitleLabel.stringValue = "没有匹配结果"
      detailSubtitleLabel.stringValue = "可以清空搜索或切换分类"
      candidateRows = []
      candidateTable.reloadData()
      updateTrashButton()
      updateStatus()
      return
    }

    let preferredRow = rowIndex(forTargetID: previousSelection) ?? firstTargetRowIndex()
    if let preferredRow {
      targetTable.selectRowIndexes(IndexSet(integer: preferredRow), byExtendingSelection: false)
      showTarget(at: preferredRow)
    }

    updateStatus()
  }

  private func rowIndex(forTargetID targetID: String?) -> Int? {
    guard let targetID else {
      return nil
    }
    return targetRows.firstIndex {
      if case let .target(target) = $0 {
        return target.id == targetID
      }
      return false
    }
  }

  private func firstTargetRowIndex() -> Int? {
    targetRows.firstIndex {
      if case .target = $0 {
        return true
      }
      return false
    }
  }

  private func toggleSection(_ kind: CleanupTargetKind) {
    if expandedSectionKinds.contains(kind) {
      expandedSectionKinds.remove(kind)
    } else {
      expandedSectionKinds.insert(kind)
    }
    refreshFilteredTargets(preserveSelection: true)
  }

  private func reloadResidueSectionHeader() {
    guard
      let row = targetRows.firstIndex(where: {
        if case let .section(section) = $0 {
          return section.kind == .orphanResidue
        }
        return false
      })
    else {
      return
    }

    targetTable.reloadData(
      forRowIndexes: IndexSet(integer: row),
      columnIndexes: IndexSet(integer: 0)
    )
  }

  private func showTarget(at row: Int) {
    guard
      targetRows.indices.contains(row),
      case let .target(target) = targetRows[row]
    else {
      return
    }

    selectedTargetID = target.id
    if allResiduesSelected {
      allResiduesSelected = false
      reloadResidueSectionHeader()
    }
    detailTitleLabel.stringValue = "\(target.title) · \(ByteCountFormatter.appSweepString(from: target.totalSizeBytes))"
    detailSubtitleLabel.stringValue = target.subtitle
    candidateRows = target.candidates
    candidateTable.reloadData()
    updateTrashButton()
  }

  private func updateTrashButton() {
    trashButton.isEnabled = candidateRows.contains(where: \.isSelected)
  }

  private func updateStatus() {
    let installedCount = allTargets.filter { $0.kind == .installedApp }.count
    let orphanCount = allTargets.filter { $0.kind == .orphanResidue }.count
    let visibleTargetCount = targetSections.reduce(0) { $0 + $1.targets.count }

    if allTargets.isEmpty {
      statusLabel.stringValue = "扫描完成，未发现应用或残留文件"
    } else {
      statusLabel.stringValue = "扫描完成：\(installedCount) 个已安装 App，\(orphanCount) 组已删除 App 残留；当前显示 \(visibleTargetCount) 项"
    }
  }

  private func setScanProgress(message: String, fraction: Double, isVisible: Bool) {
    progressIndicator.doubleValue = min(1, max(0, fraction))
    progressIndicator.isHidden = !isVisible
    progressLabel.stringValue = message
    progressLabel.isHidden = !isVisible
  }

  private func presentMessage(_ message: String, informativeText: String) {
    let alert = NSAlert()
    alert.messageText = message
    alert.informativeText = informativeText
    alert.alertStyle = .informational
    alert.runModal()
  }
}

extension MainWindowController: NSTableViewDataSource, NSTableViewDelegate {
  func numberOfRows(in tableView: NSTableView) -> Int {
    tableView === targetTable ? targetRows.count : candidateRows.count
  }

  func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
    false
  }

  func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
    if tableView === targetTable, targetRows.indices.contains(row), targetRows[row].isSection {
      return 32
    }
    return tableView === targetTable ? 70 : 42
  }

  func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
    true
  }

  func tableViewSelectionDidChange(_ notification: Notification) {
    guard notification.object as? NSTableView === targetTable else {
      return
    }

    let previousRow = lastSelectedTargetRow
    let currentRow = targetTable.selectedRow

    if targetRows.indices.contains(currentRow),
       case let .section(section) = targetRows[currentRow] {
      toggleSection(section.kind)
      if let previousRow, previousRow < targetRows.count {
        targetTable.selectRowIndexes(IndexSet(integer: previousRow), byExtendingSelection: false)
      } else {
        targetTable.deselectAll(nil)
      }
      return
    }

    showTarget(at: currentRow)

    var rowsToReload = IndexSet()
    if let previousRow, previousRow >= 0, previousRow < targetRows.count {
      rowsToReload.insert(previousRow)
    }
    if currentRow >= 0, currentRow < targetRows.count {
      rowsToReload.insert(currentRow)
    }
    if !rowsToReload.isEmpty {
      targetTable.reloadData(
        forRowIndexes: rowsToReload,
        columnIndexes: IndexSet(integer: 0)
      )
    }
    lastSelectedTargetRow = currentRow
  }

  func tableView(
    _ tableView: NSTableView,
    viewFor tableColumn: NSTableColumn?,
    row: Int
  ) -> NSView? {
    if tableView === targetTable {
      return targetCell(for: row)
    }
    return candidateCell(for: tableColumn, row: row)
  }

  private func targetCell(for row: Int) -> NSView? {
    guard targetRows.indices.contains(row) else {
      return nil
    }

    switch targetRows[row] {
    case let .section(section):
      return sectionCell(section)
    case let .target(target):
      return targetItemCell(target, row: row)
    }
  }

  private func sectionCell(_ section: CleanupTargetSection) -> NSView {
    let cell = targetTable.makeView(
      withIdentifier: TableID.sectionCell,
      owner: self
    ) as? TargetSectionCell ?? TargetSectionCell()
    cell.identifier = TableID.sectionCell
    cell.configure(
      title: section.sectionTitle,
      count: section.targets.count,
      isExpanded: expandedSectionKinds.contains(section.kind),
      showsSelectAll: section.kind == .orphanResidue,
      isAllSelected: allResiduesSelected,
      selectAllTarget: self,
      selectAllAction: #selector(toggleAllResiduesSelection)
    )
    return cell
  }

  private func targetItemCell(_ target: CleanupTargetModel, row: Int) -> NSView {
    let cell = targetTable.makeView(
      withIdentifier: TableID.targetItemCell,
      owner: self
    ) as? TargetItemCell ?? TargetItemCell()
    let visual = visual(for: target)
    cell.identifier = TableID.targetItemCell
    cell.configure(
      icon: visual.icon,
      title: target.title,
      subtitle: "\(target.kind.subtitlePrefix) · \(ByteCountFormatter.appSweepString(from: target.totalSizeBytes))",
      backgroundColor: visual.backgroundColor,
      isSelected: row == targetTable.selectedRow
    )
    return cell
  }

  private func candidateCell(for tableColumn: NSTableColumn?, row: Int) -> NSView? {
    guard
      candidateRows.indices.contains(row),
      let columnID = tableColumn?.identifier.rawValue
    else {
      return nil
    }

    let candidate = candidateRows[row]

    if columnID == "selected" {
      let cell = candidateTable.makeView(
        withIdentifier: TableID.candidateCheckboxCell,
        owner: self
      ) as? CandidateCheckboxCell ?? CandidateCheckboxCell()
      cell.identifier = TableID.candidateCheckboxCell
      cell.configure(
        row: row,
        isSelected: candidate.isSelected,
        target: self,
        action: #selector(candidateCheckboxChanged(_:))
      )
      return cell
    }

    let value: String
    switch columnID {
    case "kind":
      value = candidate.kindTitle
    case "path":
      value = candidate.url.path
    case "size":
      value = ByteCountFormatter.appSweepString(from: candidate.sizeBytes)
    case "risk":
      value = candidate.riskTitle
    default:
      value = candidate.title
    }

    let cell = candidateTable.makeView(
      withIdentifier: TableID.candidateTextCell,
      owner: self
    ) as? CandidateTextCell ?? CandidateTextCell()
    cell.identifier = TableID.candidateTextCell
    cell.configure(value)
    return cell
  }
}

extension MainWindowController: NSSearchFieldDelegate {
  func controlTextDidChange(_ obj: Notification) {
    guard obj.object as? NSSearchField === searchField else {
      return
    }
    refreshFilteredTargets(preserveSelection: true)
  }
}

private extension MainWindowController {
  private func visual(for target: CleanupTargetModel) -> TargetVisual {
    if let cached = visualCache[target.id] {
      return cached
    }

    loadVisualIfNeeded(for: target)
    return placeholderVisual(for: target)
  }

  private func loadVisualIfNeeded(for target: CleanupTargetModel) {
    guard !visualLoadingIDs.contains(target.id) else {
      return
    }

    visualLoadingIDs.insert(target.id)
    let targetID = target.id
    let kind = target.kind
    let appURL = appBundleURL(for: target)

    visualQueue.async {
      let visual = Self.createVisual(kind: kind, appURL: appURL)

      DispatchQueue.main.async {
        self.visualCache[targetID] = visual
        self.visualLoadingIDs.remove(targetID)
        if let row = self.rowIndex(forTargetID: targetID) {
          self.targetTable.reloadData(
            forRowIndexes: IndexSet(integer: row),
            columnIndexes: IndexSet(integer: 0)
          )
        }
      }
    }
  }

  private func placeholderVisual(for target: CleanupTargetModel) -> TargetVisual {
    let symbolName = target.kind == .installedApp ? "app.dashed" : "folder.fill"
    let icon = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) ?? NSImage()
    icon.size = NSSize(width: 42, height: 42)
    let baseColor = target.kind == .installedApp ? NSColor.controlAccentColor : NSColor.systemGray
    let backgroundColor = baseColor.blended(withFraction: 0.82, of: .controlBackgroundColor)?
      .withAlphaComponent(0.42) ?? baseColor.withAlphaComponent(0.14)
    return TargetVisual(icon: icon, backgroundColor: backgroundColor)
  }

  nonisolated private static func createVisual(kind: CleanupTargetKind, appURL: URL?) -> TargetVisual {
    let icon: NSImage
    let baseColor: NSColor

    if kind == .installedApp, let appURL {
      icon = NSWorkspace.shared.icon(forFile: appURL.path)
      icon.size = NSSize(width: 48, height: 48)
      baseColor = NSColor.dominantColor(from: icon) ?? NSColor.controlAccentColor
    } else {
      icon = NSImage(systemSymbolName: "folder.fill", accessibilityDescription: nil) ?? NSImage()
      icon.size = NSSize(width: 48, height: 48)
      baseColor = NSColor.systemGray
    }

    let backgroundColor = baseColor.blended(withFraction: 0.78, of: .controlBackgroundColor)?
      .withAlphaComponent(0.48) ?? baseColor.withAlphaComponent(0.16)
    return TargetVisual(icon: icon, backgroundColor: backgroundColor)
  }

  func appBundleURL(for target: CleanupTargetModel) -> URL? {
    guard target.kind == .installedApp else {
      return nil
    }
    return target.candidates.first { $0.kindTitle == "App 本体" }?.url
  }
}

private final class TargetSectionCell: NSTableCellView {
  private let background = RoundedBackgroundView()
  private let label = NSTextField(labelWithString: "")
  private let selectAllButton = NSButton(title: "全选", target: nil, action: nil)

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)

    label.font = .systemFont(ofSize: 12, weight: .semibold)
    label.textColor = .secondaryLabelColor
    label.lineBreakMode = .byTruncatingTail
    background.fillColor = NSColor.separatorColor.withAlphaComponent(0.16)
    background.cornerRadius = 9

    selectAllButton.bezelStyle = .rounded
    selectAllButton.controlSize = .small
    selectAllButton.font = .systemFont(ofSize: 11, weight: .medium)

    addSubview(background)
    addSubview(label)
    addSubview(selectAllButton)

    background.translatesAutoresizingMaskIntoConstraints = false
    label.translatesAutoresizingMaskIntoConstraints = false
    selectAllButton.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      background.leadingAnchor.constraint(equalTo: leadingAnchor),
      background.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -24),
      background.topAnchor.constraint(equalTo: topAnchor, constant: 2),
      background.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
      label.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 10),
      label.trailingAnchor.constraint(lessThanOrEqualTo: selectAllButton.leadingAnchor, constant: -8),
      label.centerYAnchor.constraint(equalTo: centerYAnchor),
      selectAllButton.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -8),
      selectAllButton.centerYAnchor.constraint(equalTo: background.centerYAnchor),
      selectAllButton.widthAnchor.constraint(equalToConstant: 48),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func configure(
    title: String,
    count: Int,
    isExpanded: Bool,
    showsSelectAll: Bool,
    isAllSelected: Bool,
    selectAllTarget: AnyObject?,
    selectAllAction: Selector
  ) {
    label.stringValue = "\(isExpanded ? "▾" : "▸")  \(title)  \(count)"
    selectAllButton.isHidden = !showsSelectAll || count == 0
    selectAllButton.title = isAllSelected ? "取消" : "全选"
    selectAllButton.target = selectAllTarget
    selectAllButton.action = selectAllAction
  }
}

private final class TargetItemCell: NSTableCellView {
  private let background = RoundedBackgroundView()
  private let iconView = NSImageView()
  private let titleLabel = NSTextField(labelWithString: "")
  private let subtitleLabel = NSTextField(labelWithString: "")
  private var backgroundTopConstraint: NSLayoutConstraint!
  private var backgroundBottomConstraint: NSLayoutConstraint!

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)

    iconView.imageScaling = .scaleProportionallyUpOrDown
    iconView.wantsLayer = true
    iconView.layer?.cornerRadius = 10
    iconView.layer?.masksToBounds = true

    titleLabel.font = .systemFont(ofSize: 14, weight: .semibold)
    titleLabel.lineBreakMode = .byTruncatingTail

    subtitleLabel.font = .systemFont(ofSize: 12)
    subtitleLabel.textColor = .secondaryLabelColor
    subtitleLabel.lineBreakMode = .byTruncatingTail

    let textStack = NSStackView(views: [titleLabel, subtitleLabel])
    textStack.orientation = .vertical
    textStack.alignment = .leading
    textStack.spacing = 4

    let rowStack = NSStackView(views: [iconView, textStack])
    rowStack.orientation = .horizontal
    rowStack.alignment = .centerY
    rowStack.spacing = 12

    addSubview(background)
    addSubview(rowStack)
    background.translatesAutoresizingMaskIntoConstraints = false
    rowStack.translatesAutoresizingMaskIntoConstraints = false
    iconView.translatesAutoresizingMaskIntoConstraints = false

    backgroundTopConstraint = background.topAnchor.constraint(equalTo: topAnchor, constant: 4)
    backgroundBottomConstraint = background.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4)

    NSLayoutConstraint.activate([
      background.leadingAnchor.constraint(equalTo: leadingAnchor),
      background.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -24),
      backgroundTopConstraint,
      backgroundBottomConstraint,
      rowStack.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 14),
      rowStack.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -14),
      rowStack.centerYAnchor.constraint(equalTo: background.centerYAnchor),
      iconView.widthAnchor.constraint(equalToConstant: 42),
      iconView.heightAnchor.constraint(equalToConstant: 42),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func configure(
    icon: NSImage,
    title: String,
    subtitle: String,
    backgroundColor: NSColor,
    isSelected: Bool
  ) {
    iconView.image = icon
    titleLabel.stringValue = title
    subtitleLabel.stringValue = subtitle
    titleLabel.font = .systemFont(ofSize: isSelected ? 15 : 14, weight: .semibold)
    background.fillColor = isSelected
      ? backgroundColor.withAlphaComponent(0.66)
      : backgroundColor.withAlphaComponent(0.48)
    background.borderColor = isSelected
      ? NSColor.labelColor.withAlphaComponent(0.12)
      : NSColor.clear
    backgroundTopConstraint.constant = isSelected ? 2 : 5
    backgroundBottomConstraint.constant = isSelected ? -2 : -5
  }
}

private final class CandidateCheckboxCell: NSTableCellView {
  private let button = NSButton(checkboxWithTitle: "", target: nil, action: nil)

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)

    addSubview(button)
    button.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      button.centerXAnchor.constraint(equalTo: centerXAnchor),
      button.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func configure(row: Int, isSelected: Bool, target: AnyObject?, action: Selector) {
    button.tag = row
    button.state = isSelected ? .on : .off
    button.target = target
    button.action = action
  }
}

private final class CandidateTextCell: NSTableCellView {
  private let label = NSTextField(labelWithString: "")

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)

    label.font = .systemFont(ofSize: 12)
    label.lineBreakMode = .byTruncatingMiddle
    label.maximumNumberOfLines = 1
    addSubview(label)

    label.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
      label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
      label.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func configure(_ value: String) {
    label.stringValue = value
  }
}

private final class RoundedBackgroundView: NSView {
  var fillColor: NSColor = .clear {
    didSet {
      layer?.backgroundColor = fillColor.cgColor
    }
  }
  var borderColor: NSColor = .clear {
    didSet {
      layer?.borderColor = borderColor.cgColor
    }
  }
  var cornerRadius: CGFloat = 12 {
    didSet {
      layer?.cornerRadius = cornerRadius
    }
  }

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.cornerRadius = cornerRadius
    layer?.borderWidth = 1
    layer?.borderColor = borderColor.cgColor
    layer?.backgroundColor = fillColor.cgColor
    layer?.masksToBounds = true
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }
}

private extension NSColor {
  static func dominantColor(from image: NSImage) -> NSColor? {
    guard
      let tiffData = image.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiffData)
    else {
      return nil
    }

    var red: CGFloat = 0
    var green: CGFloat = 0
    var blue: CGFloat = 0
    var samples: CGFloat = 0
    let stepX = max(1, bitmap.pixelsWide / 12)
    let stepY = max(1, bitmap.pixelsHigh / 12)

    for x in stride(from: 0, to: bitmap.pixelsWide, by: stepX) {
      for y in stride(from: 0, to: bitmap.pixelsHigh, by: stepY) {
        guard
          let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)
        else {
          continue
        }

        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)

        guard a > 0.45 else {
          continue
        }

        red += r
        green += g
        blue += b
        samples += 1
      }
    }

    guard samples > 0 else {
      return nil
    }

    return NSColor(
      calibratedRed: min(1, max(0, red / samples)),
      green: min(1, max(0, green / samples)),
      blue: min(1, max(0, blue / samples)),
      alpha: 1
    )
  }
}

private extension ByteCountFormatter {
  static func appSweepString(from byteCount: Int64) -> String {
    let formatter = ByteCountFormatter()
    formatter.countStyle = .file
    formatter.allowedUnits = [.useKB, .useMB, .useGB]
    return formatter.string(fromByteCount: byteCount)
  }
}
