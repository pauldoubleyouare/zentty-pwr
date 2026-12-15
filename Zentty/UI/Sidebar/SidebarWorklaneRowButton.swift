import AppKit
import QuartzCore

@MainActor
final class SidebarWorklaneRowButton: NSButton {
    private enum Layout {
        static let contentInset = min(
            ShellMetrics.sidebarPaneRowHorizontalInset,
            ShellMetrics.sidebarWorklaneTextHorizontalInset
        )
        static let textContentInset = ShellMetrics.sidebarWorklaneTextHorizontalInset
        static let textWrapperInset = max(0, textContentInset - contentInset)
        static let paneWrapperInset = max(0, ShellMetrics.sidebarPaneRowHorizontalInset - contentInset)
        static let primaryTextLeadingInset: CGFloat = 0
    }

    let worklaneID: WorklaneID?

    private let topLabel = SidebarStaticLabel()
    private let topLabelHeaderView = NSView()
    private let headerTitleStack = NSStackView()
    private let collapseControl = SidebarWorklaneCollapseControl()
    private let attentionBadge = SidebarWorklaneAttentionBadge(kind: .needsYou)
    private let unreadBadge = SidebarWorklaneAttentionBadge(kind: .unreadReply)
    private let paneCountLabel = SidebarStaticLabel()
    /// `pin.fill` after the title on a pinned lane.
    private let pinGlyphView = NSImageView()
    private let collapsedSummaryLabel = SidebarStaticLabel()
    private let collapsedSummaryContainer = NSView()
    private let primaryTextContainer = SidebarPrimaryTextContainerView()
    private let primaryBaseLabel = SidebarStaticLabel()
    private let primaryLabel = SidebarShimmerTextView()
    private let contextPrefixLabel = SidebarStaticLabel()
    private let statusIconView = NSImageView()
    private let statusProgressIndicator = SidebarTaskProgressIndicatorView()
    private let statusProgressRevealView = SidebarTaskProgressRevealView()
    private let statusTextContainer = SidebarPrimaryTextContainerView()
    private let statusBaseLabel = SidebarStaticLabel()
    private let statusLabel = SidebarShimmerTextView()
    private let statusContentStack = SidebarTaskProgressRevealLineView()
    private let overflowLabel = SidebarStaticLabel()
    private let textStack = NSStackView()

    private var detailLabels: [SidebarStaticLabel] = []
    private let paneRowRenderer = SidebarPaneRowRenderer(paneWrapperInset: Layout.paneWrapperInset)
    private lazy var contentRenderer = SidebarWorklaneRowContentRenderer(
        textStack: textStack,
        textWrapperInset: Layout.textWrapperInset
    )
    private var panePrimaryRows: [SidebarPanePrimaryRowView] { paneRowRenderer.panePrimaryRows }
    private var paneDetailLabels: [SidebarStaticLabel] { paneRowRenderer.paneDetailLabels }
    private var paneStatusRows: [SidebarPaneTextRowView] { paneRowRenderer.paneStatusRows }
    private var paneServerRows: [SidebarPaneServerRowView] { paneRowRenderer.paneServerRows }
    private var paneTaskListRows: [SidebarPaneTaskListView] { paneRowRenderer.paneTaskListRows }
    private var paneSubagentRows: [SidebarPaneSubagentListView] { paneRowRenderer.paneSubagentRows }
    /// Panes whose subagent list has been clicked under the status line.
    /// UI-only state: it lives with the row, is keyed by pane id so a recycled
    /// row cannot inherit another worklane's choice, and is pruned once the
    /// pane has no running subagents left. With
    /// `AppConfig.AgentLists.alwaysShowSubagentLists` the polarity flips: a
    /// membership here means the pane is collapsed for the session.
    private var toggledSubagentPaneIDs: Set<PaneID> = []
    /// Same toggled-set semantics for the task list revealed from the pane's
    /// progress ring; only meaningful for item-bearing task progress.
    private var toggledTaskListPaneIDs: Set<PaneID> = []
    /// Live read of the always-show list flags; set by the sidebar so the row
    /// re-resolves them on every render.
    var agentListsProvider: (() -> AppConfig.AgentLists)?
    private var paneRowButtons: [SidebarPaneRowButton] { paneRowRenderer.paneRowButtons }
    private var paneRowContainers: [SidebarInsetContainerView] { paneRowRenderer.paneRowContainers }
    private let chrome = SidebarWorklaneRowChrome()
    private let menuController = SidebarWorklaneRowMenuController()
    private var currentSummary: WorklaneSidebarSummary?
    private var currentRenderPlan: SidebarWorklaneRowRenderPlan?
    private var currentTheme = ZenttyTheme.fallback(for: nil)
    private var lastAppliedBoundsWidth: CGFloat = -1
    private var lastConfiguredAgentLists: AppConfig.AgentLists?
#if DEBUG
    private(set) var configureApplyCountForTesting: Int = 0
#endif
    private var currentStatusSymbolName = ""
    private var isHovered = false
    private var isPaneRowHovered = false
    private var trackingArea: NSTrackingArea?
    private var heightConstraint: NSLayoutConstraint?
    private var needsSuperviewLayoutForHeightChange = false
    private var topLabelLeadingConstraint: NSLayoutConstraint?
    private var textStackTopConstraint: NSLayoutConstraint?
    private var textStackBottomConstraint: NSLayoutConstraint?
    private var primaryTextHeightConstraint: NSLayoutConstraint?
    private var statusTextHeightConstraint: NSLayoutConstraint?
    private var statusContentHeightConstraint: NSLayoutConstraint?
    private var isWorking = false
    private var isApplyingResolvedSummary = false
    private var shimmerCoordinator: SidebarShimmerCoordinator?
    private var isReorderDragActive = false
    private var worklaneMoveAvailability: SidebarWorklaneMoveAvailability = .none
    private let reducedMotionProvider: () -> Bool

    var onPaneSelected: ((PaneID) -> Void)?
    var onCloseWorklaneRequested: (() -> Void)?
    var onRenameWorklaneRequested: (() -> Void)?
    var onRenamePaneRequested: ((PaneID) -> Void)?
    var onClosePaneRequested: ((PaneID) -> Void)?
    var onSplitHorizontalRequested: ((PaneID) -> Void)?
    var onSplitVerticalRequested: ((PaneID) -> Void)?
    var onAddPaneLeftRequested: ((PaneID) -> Void)?
    var onForceSplitRightRequested: ((PaneID) -> Void)?
    var onForceAddPaneRightRequested: ((PaneID) -> Void)?
    var onMovePaneToNewWindowRequested: ((PaneID) -> Void)?
    var onServerPortSelected: ((String) -> Void)?
    var onRunRestoredCommand: ((PaneID) -> Void)?
    var onToggleUnreadRequested: ((PaneID) -> Void)?
    var onWorklaneColorChanged: ((WorklaneID, WorklaneColor?) -> Void)?
    var onWorklaneDragRequested: ((SidebarWorklaneRowButton, NSEvent) -> Bool)?
    /// A drag that starts on one of this row's pane rows moves that pane, not
    /// this worklane. Dragging the worklane itself starts on the row's header.
    var onPaneDragRequested: ((SidebarPaneRowButton, NSEvent) -> Bool)?
    var onWorklaneMoveRequested: ((WorklaneID, SidebarWorklaneMoveDirection) -> Void)?
    var onBookmarkAction: ((WorklaneID, SidebarBookmarkRowAction) -> Void)?
    var onAgentHistoryRequested: ((WorklaneID) -> Void)?
    /// Chevron, badge or context-menu toggle of the card's collapsed state.
    var onToggleCollapsedRequested: ((WorklaneID) -> Void)?
    /// Context-menu Pin to Top / Unpin, from the header or a pane row.
    var onTogglePinRequested: ((WorklaneID) -> Void)?
    var bookmarkNameLookup: ((UUID) -> String?)?
    var rightPaneCommandPresentationProvider: (() -> PaneRightCommandPresentation)?
    var moveToWorklaneCatalogProvider: ((PaneID) -> WorklaneDestinationCatalog?)?
    var restoredRerunnableCommandProvider: ((PaneID) -> String?)?
    var unreadToggleProvider: ((PaneID) -> PaneUnreadToggle?)?
    var isOnlyWorklane = false {
        didSet {
            paneRowRenderer.setOnlyWorklane(isOnlyWorklane)
        }
    }

    init(
        worklaneID: WorklaneID?,
        reducedMotionProvider: @escaping () -> Bool = {
            NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        }
    ) {
        self.worklaneID = worklaneID
        self.reducedMotionProvider = reducedMotionProvider
        super.init(frame: .zero)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var allowsVibrancy: Bool {
        false
    }

    override var intrinsicContentSize: NSSize {
        NSSize(
            width: NSView.noIntrinsicMetric,
            height: heightConstraint?.constant ?? NSView.noIntrinsicMetric
        )
    }

    override func setFrameSize(_ newSize: NSSize) {
        let previousWidth = frame.size.width
        super.setFrameSize(newSize)

        guard abs(previousWidth - newSize.width) > .ulpOfOne else {
            return
        }

        applyResolvedSummary(animated: false)
    }

    override func layout() {
        super.layout()

        guard bounds.width > 0 else {
            return
        }

        chrome.updateTintFrame(bounds)

        applyResolvedSummary(animated: false)

        // The row height depends on the row's own width (a pane whose title
        // no longer fits beside its branch moves the branch to an extra
        // line). That width is only known once the superview has placed us,
        // so a new height computed here or in `setFrameSize` lands after the
        // superview already finished its pass and would otherwise stay
        // unapplied: the row keeps its old frame and its content spills into
        // the next row. Ask the superview for one more pass; it converges
        // because the width does not change again.
        if needsSuperviewLayoutForHeightChange {
            needsSuperviewLayoutForHeightChange = false
            superview?.needsLayout = true
        }
    }

    // MARK: - Setup

    private func setup() {
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        image = nil
        chrome.install(in: self)
        translatesAutoresizingMaskIntoConstraints = false
        setButtonType(.momentaryChange)

        configureLabel(
            topLabel,
            font: ShellMetrics.sidebarTitleFont(),
            lineBreakMode: .byTruncatingTail
        )
        configureTopLabelHeader()
        configureCollapsedSummaryLabel()
        configureLabel(
            primaryBaseLabel,
            font: ShellMetrics.sidebarPrimaryFont(),
            lineBreakMode: .byTruncatingTail
        )
        primaryLabel.font = ShellMetrics.sidebarPrimaryFont()
        primaryLabel.lineHeight = ShellMetrics.sidebarPrimaryLineHeight
        primaryLabel.lineBreakMode = .byTruncatingTail
        primaryLabel.translatesAutoresizingMaskIntoConstraints = false
        primaryLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        primaryLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        primaryTextContainer.translatesAutoresizingMaskIntoConstraints = false
        primaryTextContainer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        primaryTextContainer.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        primaryTextContainer.addSubview(primaryBaseLabel)
        primaryTextContainer.addSubview(primaryLabel)
        configureLabel(
            statusBaseLabel,
            font: ShellMetrics.sidebarStatusFont(),
            lineBreakMode: .byTruncatingTail
        )
        statusIconView.translatesAutoresizingMaskIntoConstraints = false
        statusIconView.imageScaling = .scaleProportionallyDown
        statusLabel.font = ShellMetrics.sidebarStatusFont()
        statusLabel.lineHeight = ShellMetrics.sidebarStatusLineHeight
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusTextContainer.translatesAutoresizingMaskIntoConstraints = false
        statusTextContainer.addSubview(statusBaseLabel)
        statusTextContainer.addSubview(statusLabel)
        statusContentStack.translatesAutoresizingMaskIntoConstraints = false
        statusContentStack.configureSubviews(
            iconView: statusIconView,
            progressIndicator: statusProgressIndicator,
            progressRevealView: statusProgressRevealView,
            textContainer: statusTextContainer
        )
        statusProgressIndicator.onHoverEntered = { [weak self] in
            self?.setStatusProgressRevealVisible(true, animated: true)
        }
        statusContentStack.onMouseEnteredLine = { [weak self] in
            self?.setStatusProgressRevealVisible(true, animated: true)
        }
        statusContentStack.onMouseExitedLine = { [weak self] in
            self?.setStatusProgressRevealVisible(false, animated: true)
        }
        configureLabel(
            overflowLabel,
            font: ShellMetrics.sidebarOverflowFont(),
            lineBreakMode: .byTruncatingTail
        )
        configureLabel(
            contextPrefixLabel,
            font: ShellMetrics.sidebarDetailFont(),
            lineBreakMode: .byTruncatingTail
        )

        NSLayoutConstraint.activate([
            primaryBaseLabel.topAnchor.constraint(equalTo: primaryTextContainer.topAnchor),
            primaryBaseLabel.leadingAnchor.constraint(
                equalTo: primaryTextContainer.leadingAnchor,
                constant: Layout.primaryTextLeadingInset),
            primaryBaseLabel.trailingAnchor.constraint(
                equalTo: primaryTextContainer.trailingAnchor),
            primaryBaseLabel.bottomAnchor.constraint(equalTo: primaryTextContainer.bottomAnchor),
            primaryLabel.topAnchor.constraint(equalTo: primaryTextContainer.topAnchor),
            primaryLabel.leadingAnchor.constraint(equalTo: primaryTextContainer.leadingAnchor),
            primaryLabel.trailingAnchor.constraint(equalTo: primaryTextContainer.trailingAnchor),
            primaryLabel.bottomAnchor.constraint(equalTo: primaryTextContainer.bottomAnchor),
            statusBaseLabel.topAnchor.constraint(equalTo: statusTextContainer.topAnchor),
            statusBaseLabel.leadingAnchor.constraint(equalTo: statusTextContainer.leadingAnchor),
            statusBaseLabel.trailingAnchor.constraint(equalTo: statusTextContainer.trailingAnchor),
            statusBaseLabel.bottomAnchor.constraint(equalTo: statusTextContainer.bottomAnchor),
            statusLabel.topAnchor.constraint(equalTo: statusTextContainer.topAnchor),
            statusLabel.leadingAnchor.constraint(equalTo: statusTextContainer.leadingAnchor),
            statusLabel.trailingAnchor.constraint(equalTo: statusTextContainer.trailingAnchor),
            statusLabel.bottomAnchor.constraint(equalTo: statusTextContainer.bottomAnchor),
        ])

        textStack.orientation = .vertical
        textStack.spacing = ShellMetrics.sidebarRowInterlineSpacing
        textStack.alignment = .leading
        textStack.translatesAutoresizingMaskIntoConstraints = false
        textStack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        addSubview(textStack)

        let heightConstraint = heightAnchor.constraint(
            equalToConstant: ShellMetrics.sidebarCompactRowHeight)
        self.heightConstraint = heightConstraint
        let textStackTopConstraint = textStack.topAnchor.constraint(
            equalTo: topAnchor,
            constant: ShellMetrics.sidebarRowTopInset
        )
        self.textStackTopConstraint = textStackTopConstraint
        let textStackBottomConstraint = textStack.bottomAnchor.constraint(
            equalTo: bottomAnchor,
            constant: -ShellMetrics.sidebarRowBottomInset
        )
        self.textStackBottomConstraint = textStackBottomConstraint
        let primaryTextHeightConstraint = primaryTextContainer.heightAnchor.constraint(
            equalToConstant: ShellMetrics.sidebarPrimaryLineHeight
        )
        self.primaryTextHeightConstraint = primaryTextHeightConstraint
        let statusTextHeightConstraint = statusTextContainer.heightAnchor.constraint(
            equalToConstant: ShellMetrics.sidebarStatusLineHeight
        )
        self.statusTextHeightConstraint = statusTextHeightConstraint
        let statusContentHeightConstraint = statusContentStack.heightAnchor.constraint(
            equalToConstant: ShellMetrics.sidebarStatusLineHeight
        )
        self.statusContentHeightConstraint = statusContentHeightConstraint

        NSLayoutConstraint.activate([
            heightConstraint,
            textStackTopConstraint,
            textStack.leadingAnchor.constraint(
                equalTo: leadingAnchor, constant: Layout.contentInset),
            textStack.trailingAnchor.constraint(
                equalTo: trailingAnchor, constant: -Layout.contentInset),
            textStackBottomConstraint,
            primaryTextHeightConstraint,
            statusTextHeightConstraint,
            statusContentHeightConstraint,
        ])
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        syncMenuControllerCallbacks()
        return menuController.makeMenu(
            worklaneID: worklaneID,
            summary: currentSummary,
            moveAvailability: worklaneMoveAvailability
        )
    }

    private func syncMenuControllerCallbacks() {
        menuController.onCloseWorklaneRequested = onCloseWorklaneRequested
        menuController.onRenameWorklaneRequested = onRenameWorklaneRequested
        menuController.onWorklaneColorChanged = onWorklaneColorChanged
        menuController.onWorklaneMoveRequested = onWorklaneMoveRequested
        menuController.onBookmarkAction = onBookmarkAction
        menuController.onAgentHistoryRequested = onAgentHistoryRequested
        menuController.onToggleCollapsedRequested = onToggleCollapsedRequested
        menuController.onTogglePinRequested = onTogglePinRequested
        menuController.bookmarkNameLookup = bookmarkNameLookup
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let superview else { return nil }

        let pointInSelf = convert(point, from: superview)
        guard bounds.contains(pointInSelf), !isHidden, alphaValue > 0 else {
            return nil
        }

        // The chevron and badges toggle the card; they must never select the
        // worklane or start a row drag, so they win before the row itself.
        if collapseControl.isDescendant(of: self), !collapseControl.isHiddenOrHasHiddenAncestor,
           let hit = collapseControl.hitTest(topLabelHeaderView.convert(point, from: superview)) {
            return hit
        }
        for badge in [attentionBadge, unreadBadge]
        where badge.isDescendant(of: self) && !badge.isHiddenOrHasHiddenAncestor {
            if let hit = badge.hitTest(headerTitleStack.convert(point, from: superview)) {
                return hit
            }
        }

        let activePaneCount = renderedPaneRowCount
        for paneButton in paneRowButtons.prefix(activePaneCount)
        where paneButton.superview != nil && !paneButton.isHidden {
            let pointInPane = paneButton.convert(point, from: superview)
            if paneButton.bounds.contains(pointInPane) {
                return paneButton
            }
        }

        return self
    }

    /// Pane rows actually on screen: none while the card is collapsed (the
    /// detached pane buttons keep stale frames and must not take hits).
    private var renderedPaneRowCount: Int {
        guard let summary = currentSummary, !summary.showsCollapsedCard else { return 0 }
        return summary.displayPaneRows.count
    }

    func paneRowHoverChanged(isHovered: Bool) {
        setPaneRowHovered(isHovered, animated: true)
    }

    @discardableResult
    func reconcileHover(atWindowPoint windowPoint: NSPoint?, animated: Bool = false) -> Bool {
        let rowHovered = contains(windowPoint: windowPoint)
        setWorklaneHovered(rowHovered, animated: animated)

        let activePaneCount = renderedPaneRowCount
        var anyPaneRowHovered = false
        for (index, paneButton) in paneRowButtons.enumerated() {
            if index < activePaneCount,
               paneButton.superview != nil,
               !paneButton.isHidden,
               paneButton.alphaValue > 0 {
                anyPaneRowHovered = paneButton.reconcileHover(atWindowPoint: windowPoint) || anyPaneRowHovered
            } else {
                paneButton.reconcileHover(atWindowPoint: nil)
            }
        }
        setPaneRowHovered(anyPaneRowHovered, animated: animated)

        return rowHovered || anyPaneRowHovered
    }

    func setShimmerCoordinator(_ coordinator: SidebarShimmerCoordinator?) {
        shimmerCoordinator = coordinator
        primaryLabel.shimmerCoordinator = coordinator
        statusLabel.shimmerCoordinator = coordinator
        paneRowRenderer.setShimmerCoordinator(coordinator)
    }

    func setShimmerVisibility(_ isVisible: Bool) {
        primaryLabel.isVisibleForSharedAnimation = isVisible
        statusLabel.isVisibleForSharedAnimation = isVisible
        paneRowRenderer.setShimmerVisibility(isVisible)
    }

    /// Returns Y positions of pane insertion boundaries within this worklane row,
    /// in the given target view's coordinate space. Boundaries sit at the midpoint
    /// of each gap between pane rows (first/last at the top/bottom of the row).
    /// Only containers currently in the view hierarchy are considered, so stale
    /// containers from previous configurations never produce phantom boundaries.
    func paneRowInsertionBoundaries(in targetView: NSView) -> [PaneInsertionBoundary] {
        guard let summary = currentSummary,
              summary.paneRows.isEmpty == false,
              summary.showsCollapsedCard == false else {
            return []
        }

        let paneCount = summary.paneRows.count
        guard paneRowContainers.count >= paneCount else {
            return []
        }

        let activeContainers = paneRowContainers.prefix(paneCount)
        guard activeContainers.allSatisfy({ container in
            textStack.arrangedSubviews.contains(container)
                && container.superview != nil
                && !container.isHidden
                && container.bounds.width > 0
                && container.bounds.height > 0
        }) else {
            return []
        }

        let frames: [CGRect] = activeContainers.map { $0.convert($0.bounds, to: targetView) }
        guard frames.allSatisfy({ $0.minY.isFinite && $0.maxY.isFinite && $0.height > 0 }) else {
            return []
        }

        var boundaries: [PaneInsertionBoundary] = []
        let tolerance: CGFloat = 0.5

        if targetView.isFlipped {
            boundaries.append(PaneInsertionBoundary(y: frames[0].minY))

            for i in 1..<frames.count {
                guard frames[i - 1].maxY <= frames[i].minY + tolerance else {
                    return []
                }
                let gapMid = (frames[i - 1].maxY + frames[i].minY) / 2
                boundaries.append(PaneInsertionBoundary(y: gapMid))
            }

            boundaries.append(PaneInsertionBoundary(y: frames.last!.maxY))
        } else {
            boundaries.append(PaneInsertionBoundary(y: frames[0].maxY))

            for i in 1..<frames.count {
                guard frames[i - 1].minY + tolerance >= frames[i].maxY else {
                    return []
                }
                let gapMid = (frames[i - 1].minY + frames[i].maxY) / 2
                boundaries.append(PaneInsertionBoundary(y: gapMid))
            }

            boundaries.append(PaneInsertionBoundary(y: frames.last!.minY))
        }

        return boundaries
    }

    func setDropTargetHighlighted(_ highlighted: Bool) {
        chrome.setDropTargetHighlighted(
            highlighted,
            layer: layer,
            reducedMotion: reducedMotionProvider()
        )
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()

        if let trackingArea {
            removeTrackingArea(trackingArea)
        }

        let trackingArea = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(trackingArea)
        self.trackingArea = trackingArea
    }

    override func mouseEntered(with event: NSEvent) {
        setWorklaneHovered(true, animated: true)
    }

    override func mouseExited(with event: NSEvent) {
        setWorklaneHovered(false, animated: true)
    }

    override func mouseDown(with event: NSEvent) {
        guard event.type == .leftMouseDown, onWorklaneDragRequested != nil else {
            super.mouseDown(with: event)
            return
        }

        SidebarRowDragGestureTracker.track(
            from: self,
            event: event,
            beginDrag: { [weak self] dragEvent in
                guard let self else { return false }
                return self.onWorklaneDragRequested?(self, dragEvent) ?? false
            },
            click: { [weak self] in
                self?.performClick(nil)
            }
        )
    }

    private func contains(windowPoint: NSPoint?) -> Bool {
        guard let windowPoint,
              window != nil,
              !isHidden,
              alphaValue > 0
        else {
            return false
        }

        return bounds.contains(convert(windowPoint, from: nil))
    }

    private func setWorklaneHovered(_ hovered: Bool, animated: Bool) {
        guard isHovered != hovered else {
            return
        }

        isHovered = hovered
        applyCurrentAppearance(animated: animated)
    }

    private func setPaneRowHovered(_ hovered: Bool, animated: Bool) {
        guard isPaneRowHovered != hovered else {
            return
        }

        isPaneRowHovered = hovered
        applyCurrentAppearance(animated: animated)
    }

    // MARK: - Public API

    func setReorderDragActive(_ isActive: Bool) {
        guard isReorderDragActive != isActive else {
            return
        }

        isReorderDragActive = isActive
        applyCurrentAppearance(animated: false)
    }

    func setWorklaneMoveAvailability(_ availability: SidebarWorklaneMoveAvailability) {
        worklaneMoveAvailability = availability
        paneRowRenderer.setWorklaneMoveAvailability(availability)
    }

    func configure(
        with summary: WorklaneSidebarSummary,
        theme: ZenttyTheme,
        animated: Bool
    ) {
        let agentLists = agentListsProvider?() ?? .default
        if summary == currentSummary,
           theme == currentTheme,
           agentLists == lastConfiguredAgentLists,
           bounds.width == lastAppliedBoundsWidth {
            return
        }
        currentSummary = summary
        currentTheme = theme
        isWorking = summary.isWorking
        let worklanePhaseOffset = SidebarShimmerPhaseOffset.forIdentifier(summary.worklaneID.rawValue)
        primaryLabel.shimmerPhaseOffset = worklanePhaseOffset
        statusLabel.shimmerPhaseOffset = worklanePhaseOffset
        lastAppliedBoundsWidth = bounds.width
#if DEBUG
        configureApplyCountForTesting &+= 1
#endif
        applyResolvedSummary(animated: animated)
    }

    /// Surgical label update for sub-100ms agent title ticks (spinner frames,
    /// elapsed-time counters). Writes the new text directly to the affected
    /// primary labels without reconfiguring the row, rebuilding the layout,
    /// or invalidating autolayout.
    ///
    /// This is a **deliberate 60Hz optimization**, not a workaround for a
    /// slow `configure(with:)` path. The slow path is fast enough for ordinary
    /// render updates, but spinner ticks at 20+ Hz still benefit from surgical
    /// label mutation to avoid per-tick summary construction + diff + layout passes.
    ///
    /// Does not mutate `currentSummary` — the next full-path configure will
    /// reconcile from the authoritative summary if a structural change arrives.
    func setVolatilePaneTitle(paneID: PaneID, text: String) {
        guard let summary = currentSummary else {
            return
        }

        if summary.displayPaneRows.isEmpty {
            // Single-pane worklane — the volatile title lives in the worklane row's
            // top-level primary labels.
            guard primaryBaseLabel.stringValue != text else { return }
            primaryBaseLabel.stringValue = text
            primaryLabel.stringValue = text
            return
        }

        paneRowRenderer.setVolatilePaneTitle(
            paneID: paneID,
            text: text,
            paneRows: summary.displayPaneRows
        )
    }

    // MARK: - Rendering

    private func applyResolvedSummary(animated: Bool) {
        guard let summary = currentSummary, isApplyingResolvedSummary == false else {
            return
        }

        isApplyingResolvedSummary = true
        defer { isApplyingResolvedSummary = false }

        // A changed always-show flag flips the meaning of the toggled sets
        // (shown = alwaysShow != toggled). Reset them so every pane snaps to
        // the new default instead of inverting panes the user had toggled.
        let agentLists = agentListsProvider?() ?? .default
        if let previous = lastConfiguredAgentLists {
            if previous.alwaysShowTaskLists != agentLists.alwaysShowTaskLists {
                toggledTaskListPaneIDs.removeAll()
            }
            if previous.alwaysShowSubagentLists != agentLists.alwaysShowSubagentLists {
                toggledSubagentPaneIDs.removeAll()
            }
        }
        lastConfiguredAgentLists = agentLists

        toggledSubagentPaneIDs = toggledSubagentPaneIDs.filter { paneID in
            summary.displayPaneRows.contains { $0.paneID == paneID && $0.subagents?.isEmpty == false }
        }
        toggledTaskListPaneIDs = toggledTaskListPaneIDs.filter { paneID in
            summary.displayPaneRows.contains { $0.paneID == paneID && $0.taskProgress?.items.isEmpty == false }
        }
        let renderPlan = SidebarWorklaneRowRenderPlan(
            summary: summary,
            availableWidth: bounds.width,
            toggledSubagentPaneIDs: toggledSubagentPaneIDs,
            toggledTaskListPaneIDs: toggledTaskListPaneIDs,
            agentLists: agentLists
        )
        currentRenderPlan = renderPlan
        applyTextStackVerticalInsets(renderPlan)

        topLabel.stringValue = (
            summary.showsCollapsedCard
                ? summary.collapsedHeaderText
                : (summary.topLabel ?? "")
        ).localizedUppercase
        let hasPaneRows = summary.displayPaneRows.isEmpty == false
        collapseControl.isHidden = !hasPaneRows
        collapseControl.configure(isCollapsed: summary.showsCollapsedCard)
        attentionBadge.configure(count: summary.collapsedAttentionBadgeCount)
        unreadBadge.configure(count: summary.collapsedUnreadBadgeCount)
        pinGlyphView.isHidden = !summary.isPinned
        paneCountLabel.stringValue = hasPaneRows ? "\(summary.displayPaneRows.count)" : ""
        paneCountLabel.isHidden = !hasPaneRows
        paneCountLabel.setAccessibilityLabel(
            summary.displayPaneRows.count == 1 ? "1 pane" : "\(summary.displayPaneRows.count) panes"
        )
        collapsedSummaryLabel.stringValue = summary.showsCollapsedCard
            ? summary.collapsedSummaryText
            : ""
        // Pane lanes put the title after the chevron, over the pane-row
        // text; paneless lanes have no chevron and align it with their
        // un-indented primary text.
        topLabelLeadingConstraint?.constant = hasPaneRows
            ? ShellMetrics.sidebarHeaderTitleLeadingInset
            : 0
        textStack.spacing = WorklaneRowLayoutMetrics.isPaneCard(renderPlan.visibleTextRows)
            ? ShellMetrics.sidebarPaneRowSpacing
            : ShellMetrics.sidebarRowInterlineSpacing
        overflowLabel.stringValue = summary.overflowText ?? ""
        contextPrefixLabel.stringValue = summary.contextPrefixText ?? ""
        if summary.displayPaneRows.isEmpty {
            primaryBaseLabel.stringValue = summary.primaryText
            primaryLabel.stringValue = summary.primaryText
            applyWorklanePrimaryPresentation()
            statusBaseLabel.stringValue = renderPlan.statusDisplayText
            statusLabel.stringValue = renderPlan.statusDisplayText
            statusProgressRevealView.configure(
                taskProgress: summary.taskProgress,
                color: currentTheme.statusRunning,
                font: statusBaseLabel.font ?? ShellMetrics.sidebarStatusFont()
            )
            currentStatusSymbolName = renderPlan.statusSymbolName
            statusIconView.image =
                currentStatusSymbolName.isEmpty
                ? nil
                : NSImage(systemSymbolName: currentStatusSymbolName, accessibilityDescription: nil)?
                    .withSymbolConfiguration(.init(pointSize: 11, weight: .semibold))
            statusIconView.isHidden = statusIconView.image == nil
            applyWorklaneStatusPresentation(
                lineCount: renderPlan.statusLineCount
            )
            configureDetailLabels(for: summary.detailLines)
        } else {
            primaryBaseLabel.stringValue = ""
            primaryLabel.stringValue = ""
            statusBaseLabel.stringValue = ""
            statusLabel.stringValue = ""
            statusProgressRevealView.configure(
                taskProgress: nil,
                color: currentTheme.statusRunning,
                font: statusBaseLabel.font ?? ShellMetrics.sidebarStatusFont()
            )
            currentStatusSymbolName = ""
            statusIconView.image = nil
            statusIconView.isHidden = true
            if summary.showsCollapsedCard == false {
                configurePaneRows(for: renderPlan.paneRows, animated: animated)
            }
        }

        let groupedViews = contentRenderer.groupedViews(
            for: renderPlan,
            labels: contentLabels(),
            paneRows: contentPaneRows()
        )
        if textStack.setSidebarViewsIfNeeded(groupedViews, in: .top) {
#if DEBUG
            contentStackReplacementCountForTesting &+= 1
#endif
        }
        if heightConstraint?.constant != renderPlan.rowHeight {
            needsSuperviewLayoutForHeightChange = true
        }
        heightConstraint?.constant = renderPlan.rowHeight
        invalidateIntrinsicContentSize()

        applyCurrentAppearance(animated: animated)
    }

    private func applyTextStackVerticalInsets(_ renderPlan: SidebarWorklaneRowRenderPlan) {
        textStackTopConstraint?.constant = renderPlan.textStackTopInset
        textStackBottomConstraint?.constant = renderPlan.textStackBottomInset
    }

    private func applyWorklanePrimaryPresentation() {
        // The worklane primary row is intentionally single-line with tail
        // truncation. The shimmer overlay (`SidebarShimmerTextView`) is a
        // single-line CoreText renderer, so keeping this label one line wide
        // is what allows running agents to shimmer. Long paths expose their
        // disambiguation prefix on the dedicated `.contextPrefix` row via
        // `WorklaneSidebarSummary.contextPrefixText`.
        primaryBaseLabel.lineBreakMode = .byTruncatingTail
        primaryBaseLabel.maximumNumberOfLines = 1
        primaryBaseLabel.cell?.wraps = false
        primaryBaseLabel.cell?.usesSingleLineMode = true
        primaryLabel.lineBreakMode = .byTruncatingTail
        primaryLabel.isHidden = false
        primaryTextHeightConstraint?.constant = ShellMetrics.sidebarPrimaryLineHeight
        primaryTextContainer.invalidateIntrinsicContentSize()
    }

    private func applyWorklaneStatusPresentation(lineCount: Int) {
        let clampedLineCount = max(1, min(2, lineCount))
        let wraps = clampedLineCount > 1

        statusBaseLabel.lineBreakMode = wraps ? .byWordWrapping : .byTruncatingTail
        statusBaseLabel.maximumNumberOfLines = wraps ? clampedLineCount : 1
        statusBaseLabel.cell?.wraps = wraps
        statusBaseLabel.cell?.usesSingleLineMode = wraps == false
        statusLabel.lineBreakMode = wraps ? .byWordWrapping : .byTruncatingTail
        statusLabel.isHidden = wraps
        statusProgressIndicator.isHidden = wraps || currentSummary?.taskProgress == nil
        if wraps || currentSummary?.taskProgress == nil {
            setStatusProgressRevealVisible(false, animated: false)
        }
        let statusHeight = ShellMetrics.sidebarStatusLineHeight * CGFloat(clampedLineCount)
        statusTextHeightConstraint?.constant = statusHeight
        statusContentHeightConstraint?.constant = statusHeight
        configureStatusContentLine(taskProgressVisible: statusProgressIndicator.isHidden == false)
    }

    private func setStatusProgressRevealVisible(_ isVisible: Bool, animated: Bool) {
        let summary = currentSummary
        let canReveal =
            isVisible
            && (summary?.displayPaneRows.isEmpty ?? false)
            && summary?.taskProgress != nil
            && statusProgressIndicator.isHidden == false
        statusProgressRevealView.setRevealed(
            canReveal,
            animated: animated,
            reducedMotion: reducedMotionProvider(),
            appliesAlpha: false
        )
        statusContentStack.setProgressRevealVisible(
            canReveal,
            animated: animated,
            reducedMotion: reducedMotionProvider()
        )
    }

    private func configureDetailLabels(for detailLines: [WorklaneSidebarDetailLine]) {
        while detailLabels.count < detailLines.count {
            let label = SidebarStaticLabel()
            configureLabel(
                label,
                font: ShellMetrics.sidebarDetailFont(),
                lineBreakMode: .byTruncatingMiddle
            )
            detailLabels.append(label)
        }

        for (index, detailLine) in detailLines.enumerated() {
            detailLabels[index].stringValue = detailLine.text
        }
    }

    func toggleSubagentDetails(for paneID: PaneID) {
        if toggledSubagentPaneIDs.contains(paneID) {
            toggledSubagentPaneIDs.remove(paneID)
        } else {
            toggledSubagentPaneIDs.insert(paneID)
        }
        applyResolvedSummary(animated: true)
    }

    func toggleTaskListDetails(for paneID: PaneID) {
        if toggledTaskListPaneIDs.contains(paneID) {
            toggledTaskListPaneIDs.remove(paneID)
        } else {
            toggledTaskListPaneIDs.insert(paneID)
        }
        applyResolvedSummary(animated: true)
    }

    var toggledSubagentPaneIDsForTesting: Set<PaneID> {
        toggledSubagentPaneIDs
    }

    var toggledTaskListPaneIDsForTesting: Set<PaneID> {
        toggledTaskListPaneIDs
    }

    private func configurePaneRows(
        for panePresentations: [SidebarWorklaneRowRenderPlan.PaneRow],
        animated: Bool
    ) {
        paneRowRenderer.configure(
            panePresentations: panePresentations,
            animated: animated,
            worklaneColor: currentSummary?.color,
            referenceWidthView: textStack,
            callbacks: SidebarPaneRowRenderer.Callbacks(
                onPaneSelected: { [weak self] paneID in
                    self?.onPaneSelected?(paneID)
                },
                onCloseWorklaneRequested: { [weak self] in
                    self?.onCloseWorklaneRequested?()
                },
                onRenameWorklaneRequested: { [weak self] in
                    self?.onRenameWorklaneRequested?()
                },
                onRenamePaneRequested: { [weak self] paneID in
                    self?.onRenamePaneRequested?(paneID)
                },
                onClosePaneRequested: { [weak self] paneID in
                    self?.onClosePaneRequested?(paneID)
                },
                onSplitHorizontalRequested: { [weak self] paneID in
                    self?.onSplitHorizontalRequested?(paneID)
                },
                onSplitVerticalRequested: { [weak self] paneID in
                    self?.onSplitVerticalRequested?(paneID)
                },
                onAddPaneLeftRequested: { [weak self] paneID in
                    self?.onAddPaneLeftRequested?(paneID)
                },
                onForceSplitRightRequested: { [weak self] paneID in
                    self?.onForceSplitRightRequested?(paneID)
                },
                onForceAddPaneRightRequested: { [weak self] paneID in
                    self?.onForceAddPaneRightRequested?(paneID)
                },
                onMovePaneToNewWindowRequested: { [weak self] paneID in
                    self?.onMovePaneToNewWindowRequested?(paneID)
                },
                onRunRestoredCommandRequested: { [weak self] paneID in
                    self?.onRunRestoredCommand?(paneID)
                },
                onToggleUnreadRequested: { [weak self] paneID in
                    self?.onToggleUnreadRequested?(paneID)
                },
                onWorklaneColorChanged: { [weak self] color in
                    guard let self, let worklaneID = self.worklaneID else { return }
                    self.onWorklaneColorChanged?(worklaneID, color)
                },
                onBookmarkAction: { [weak self] action in
                    guard let self, let worklaneID = self.worklaneID else { return }
                    self.onBookmarkAction?(worklaneID, action)
                },
                bookmarkOriginID: currentSummary?.bookmarkOriginID,
                bookmarkNameLookup: bookmarkNameLookup,
                onPaneDragRequested: { [weak self] paneRow, event in
                    guard let self else { return false }
                    return self.onPaneDragRequested?(paneRow, event) ?? false
                },
                onHoverChanged: { [weak self] isHovered in
                    self?.paneRowHoverChanged(isHovered: isHovered)
                },
                isOnlyWorklane: isOnlyWorklane,
                worklaneMoveAvailability: worklaneMoveAvailability,
                onMoveWorklaneRequested: { [weak self] direction in
                    guard let self, let worklaneID = self.worklaneID else { return }
                    self.onWorklaneMoveRequested?(worklaneID, direction)
                },
                isWorklanePinned: currentSummary?.isPinned,
                onToggleWorklanePinRequested: { [weak self] in
                    guard let self, let worklaneID = self.worklaneID else { return }
                    self.onTogglePinRequested?(worklaneID)
                },
                rightPaneCommandPresentationProvider: rightPaneCommandPresentationProvider,
                moveToWorklaneCatalogProvider: moveToWorklaneCatalogProvider,
                onServerPortSelected: { [weak self] serverID in
                    self?.onServerPortSelected?(serverID)
                },
                restoredRerunnableCommandProvider: restoredRerunnableCommandProvider,
                unreadToggleProvider: unreadToggleProvider,
                onToggleSubagentDetails: { [weak self] paneID in
                    self?.toggleSubagentDetails(for: paneID)
                },
                onToggleTaskListDetails: { [weak self] paneID in
                    self?.toggleTaskListDetails(for: paneID)
                }
            )
        )
    }

    // MARK: - Appearance & Colors

    private func applyCurrentAppearance(animated: Bool) {
        guard let summary = currentSummary else {
            return
        }

        appearance = NSAppearance(named: currentTheme.sidebarGlassAppearance.nsAppearanceName)
        updateShimmerState()

        let selectedChrome = SidebarWorklaneRowStyleResolver.selectedRowChrome(
            worklaneColor: summary.color,
            activeBackground: currentTheme.sidebarButtonActiveBackground,
            activeText: currentTheme.sidebarButtonActiveText,
            theme: currentTheme
        )
        let activeTextColor = selectedChrome.text
        let inactiveTextColor = currentTheme.sidebarButtonInactiveText

        let hasPaneRows = summary.displayPaneRows.isEmpty == false
        let paneCardPalette = SidebarWorklaneRowStyleResolver.paneCardPalette(
            worklaneColor: summary.color,
            isActive: summary.isActive,
            isHovered: isHovered,
            isPaneRowHovered: isPaneRowHovered,
            theme: currentTheme
        )
        renderTopLabel(
            text: topLabel.stringValue,
            color: hasPaneRows
                ? paneCardPalette.laneTitle
                : SidebarWorklaneRowStyleResolver.topLabelTextColor(
                    worklaneColor: summary.color,
                    isActive: summary.isActive,
                    activeTextColor: activeTextColor,
                    theme: currentTheme
                )
        )
        paneCountLabel.textColor = paneCardPalette.paneCount
        overflowLabel.textColor = SidebarWorklaneRowStyleResolver.overflowTextColor(
            isActive: summary.isActive,
            activeTextColor: activeTextColor,
            theme: currentTheme
        )
        let secondaryTextColor = SidebarWorklaneRowStyleResolver.detailTextColor(
            emphasis: .primary,
            isActive: summary.isActive,
            theme: currentTheme
        )
        collapsedSummaryLabel.textColor = hasPaneRows ? paneCardPalette.collapsedSummary : secondaryTextColor
        collapseControl.applyColors(chevron: paneCardPalette.chevron)
        pinGlyphView.contentTintColor = paneCardPalette.chevron
        unreadBadge.applyFill(paneCardPalette.respondedMark)

        if summary.displayPaneRows.isEmpty {
            let primaryColor = SidebarWorklaneRowStyleResolver.primaryTextColor(
                isActive: summary.isActive,
                activeTextColor: activeTextColor,
                inactiveTextColor: inactiveTextColor
            )
            let primaryBaseTextColor = SidebarWorklaneRowStyleResolver.renderedBaseTextColor(
                primaryColor,
                isShimmering: summary.isWorking,
                treatment: .shadow
            )
            let animatesBrailleSpinner = summary.isWorking
                && summary.primaryAnimatesLocalCodexSpinner
            // Keep the native text field present for accessibility while the
            // CoreText overlay supplies the visible animated glyphs.
            primaryBaseLabel.textColor = animatesBrailleSpinner ? .clear : primaryBaseTextColor
            primaryLabel.animatesBrailleSpinner = animatesBrailleSpinner
            primaryLabel.animatedSpinnerBaseColor = animatesBrailleSpinner
                ? primaryBaseTextColor
                : nil
            primaryBaseLabel.isHidden = false
            statusBaseLabel.textColor = SidebarWorklaneRowStyleResolver.statusTextColor(
                attentionState: summary.attentionState,
                theme: currentTheme
            )
            statusIconView.contentTintColor =
                statusBaseLabel.textColor ?? currentTheme.secondaryText
            let statusWraps = (currentRenderPlan?.statusLineCount ?? 1) > 1
            statusProgressIndicator.configure(
                taskProgress: statusWraps ? nil : summary.taskProgress,
                color: currentTheme.statusRunning,
                animated: animated,
                reducedMotion: reducedMotionProvider()
            )
            statusProgressRevealView.configure(
                taskProgress: statusWraps ? nil : summary.taskProgress,
                color: currentTheme.statusRunning,
                font: statusBaseLabel.font ?? ShellMetrics.sidebarStatusFont()
            )
            if statusWraps || summary.taskProgress == nil {
                setStatusProgressRevealVisible(false, animated: false)
            }
            configureStatusContentLine(taskProgressVisible: statusWraps == false && summary.taskProgress != nil)
            contextPrefixLabel.textColor = SidebarWorklaneRowStyleResolver.detailTextColor(
                emphasis: .secondary,
                isActive: summary.isActive,
                theme: currentTheme
            )

            for (index, detailLabel) in detailLabels.enumerated() {
                guard summary.detailLines.indices.contains(index) else {
                    continue
                }

                detailLabel.textColor = SidebarWorklaneRowStyleResolver.detailTextColor(
                    emphasis: summary.detailLines[index].emphasis,
                    isActive: summary.isActive,
                    theme: currentTheme
                )
            }
        } else {
            primaryLabel.animatesBrailleSpinner = false
            primaryLabel.animatedSpinnerBaseColor = nil
            primaryBaseLabel.isHidden = false
            applyPaneRowColors(
                paneRows: summary.displayPaneRows,
                palette: paneCardPalette,
                activeTextColor: activeTextColor,
                inactiveTextColor: inactiveTextColor
            )
        }

        let paneRowInteractionColors = SidebarWorklaneRowStyleResolver.paneRowInteractionColors(
            worklaneColor: summary.color,
            theme: currentTheme
        )
        for (index, button) in paneRowButtons.enumerated() {
            let isFocusedInActiveLane = summary.isActive
                && summary.displayPaneRows.indices.contains(index)
                && summary.displayPaneRows[index].isFocused
            button.updateTheme(
                hoverColor: paneRowInteractionColors.hover,
                pressedColor: paneRowInteractionColors.pressed,
                restingColor: isFocusedInActiveLane ? paneCardPalette.focusedPaneBackground : .clear
            )
        }

        chrome.apply(
            summary: summary,
            theme: currentTheme,
            activeBackground: selectedChrome.background,
            activeBorder: currentTheme.sidebarButtonActiveBorder,
            isWorking: isWorking,
            isHovered: isHovered,
            isPaneRowHovered: isPaneRowHovered,
            isReorderDragActive: isReorderDragActive,
            isPaneCard: hasPaneRows,
            animated: animated,
            layer: layer
        )
    }

    private func updateShimmerState() {
        guard let summary = currentSummary else {
            primaryLabel.isShimmering = false
            statusLabel.isShimmering = false
            return
        }

        let isActive = currentSummary?.isActive ?? false
        let activeTextColor = currentTheme.sidebarButtonActiveText
        let inactiveTextColor = currentTheme.sidebarButtonInactiveText
        if summary.displayPaneRows.isEmpty == false {
            primaryLabel.isShimmering = false
            statusLabel.isShimmering = false
            return
        }

        let primaryColor = SidebarWorklaneRowStyleResolver.primaryTextColor(
            isActive: summary.isActive,
            activeTextColor: activeTextColor,
            inactiveTextColor: inactiveTextColor
        )
        // Primary is always rendered single-line (see `applyWorklanePrimaryPresentation`),
        // so the shimmer view can always animate while the agent is working.
        primaryLabel.isShimmering = isWorking
        primaryLabel.reducedMotion = reducedMotionProvider()
        let primaryShimmerTreatment: SidebarShimmerColorResolver.Treatment = isActive ? .shadow : .highlight
        primaryLabel.shimmerColor = SidebarWorklaneRowStyleResolver.shimmerColor(
            baseTextColor: primaryColor,
            worklaneColor: summary.color,
            coloredEmphasis: .full,
            treatment: primaryShimmerTreatment,
            isActive: isActive,
            theme: currentTheme
        )
        let statusWraps = (currentRenderPlan?.statusLineCount ?? 1) > 1
        let shimmersStatus =
            summary.attentionState == .running
            && statusWraps == false
        statusLabel.isShimmering = shimmersStatus
        statusLabel.reducedMotion = reducedMotionProvider()
        let shimmerBase = SidebarWorklaneRowStyleResolver.statusShimmerBaseColor(
            statusColor: currentTheme.statusRunning,
            theme: currentTheme
        )
        statusLabel.shimmerColor = SidebarWorklaneRowStyleResolver.shimmerColor(
            baseTextColor: shimmerBase,
            worklaneColor: nil,
            coloredEmphasis: .full,
            treatment: .highlight,
            isActive: isActive,
            theme: currentTheme
        )
    }

    /// Pane rows carry no shimmer: the leading mark says a pane is working.
    private func applyPaneRowColors(
        paneRows: [WorklaneSidebarPaneRow],
        palette: SidebarWorklaneRowStyleResolver.PaneCardPalette,
        activeTextColor: NSColor,
        inactiveTextColor: NSColor
    ) {
        let reducedMotion = reducedMotionProvider()
        for (index, paneRow) in paneRows.enumerated() {
            guard panePrimaryRows.indices.contains(index),
                paneDetailLabels.indices.contains(index),
                paneStatusRows.indices.contains(index),
                paneServerRows.indices.contains(index),
                paneTaskListRows.indices.contains(index),
                paneSubagentRows.indices.contains(index),
                paneRowButtons.indices.contains(index)
            else {
                continue
            }

            let mark = SidebarPaneStatusMark(paneRow: paneRow)
            let primaryColor = mark == .idle ? palette.idlePaneTitle : palette.paneTitle
            let titleColor = mark.isUnread ? palette.respondedMark : primaryColor
            let presentationMode: SidebarPaneRowPresentationMode
            if let panePresentations = currentRenderPlan?.paneRows,
               panePresentations.indices.contains(index) {
                presentationMode = panePresentations[index].presentationMode
            } else {
                presentationMode = .inline
            }
            panePrimaryRows[index].applyTitleWeight(isUnread: mark.isUnread)
            panePrimaryRows[index].applyColors(
                primaryColor: titleColor,
                trailingColor: palette.time,
                isShimmering: false,
                shimmerColor: titleColor,
                reducedMotion: reducedMotion,
                animatesLocalCodexSpinner: false
            )
            paneRowButtons[index].configureStatusMark(
                mark,
                respondedColor: palette.respondedMark,
                idleColor: palette.idleMark,
                reducedMotion: reducedMotion
            )
            paneRowButtons[index].applyTimeColor(
                mark.emphasizesTime ? palette.needsYouTime
                    : mark.isUnread ? palette.respondedMark
                    : palette.time
            )
            paneRowRenderer.applyActivityColors(
                at: index,
                isUserPrompt: paneRow.detailIsUserPrompt,
                prefixColor: palette.userPrompt,
                textColor: palette.activity
            )
            paneTaskListRows[index].applyColors(
                primary: primaryColor,
                secondary: palette.activity,
                ruleColor: currentTheme.statusRunning
            )
            paneSubagentRows[index].applyColors(primary: primaryColor, secondary: palette.activity)
            paneStatusRows[index].applyColors(
                textColor: palette.activity,
                trailingTextColor: presentationMode == .adaptive ? palette.time : nil,
                progressColor: currentTheme.statusRunning,
                isShimmering: false,
                shimmerColor: palette.activity,
                reducedMotion: reducedMotion
            )
            paneServerRows[index].applyColors(
                defaultColor: palette.activity,
                hoverColor: currentTheme.statusRunning
            )
        }
    }

    private func configureStatusContentLine(taskProgressVisible: Bool) {
        statusContentStack.configureLayout(
            statusText: statusBaseLabel.stringValue,
            statusFont: statusBaseLabel.font ?? ShellMetrics.sidebarStatusFont(),
            trailingPreferredWidth: 0,
            lineHeight: ShellMetrics.sidebarStatusLineHeight,
            wraps: statusLabel.isHidden,
            taskProgressVisible: taskProgressVisible
        )
    }

    // MARK: - Layout Composition

    /// Composes the lane header, one fixed-height row: the chevron at the
    /// leading edge, then the title, the collapsed card's red needs-you and
    /// green unread pills, and the pane count pinned to the trailing edge.
    /// The title's leading inset is set at configure time: past the chevron
    /// on pane lanes, flush on paneless ones.
    private func configureTopLabelHeader() {
        topLabelHeaderView.translatesAutoresizingMaskIntoConstraints = false
        topLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        topLabel.setContentHuggingPriority(.defaultHigh, for: .horizontal)

        headerTitleStack.orientation = .horizontal
        headerTitleStack.alignment = .centerY
        headerTitleStack.spacing = ShellMetrics.sidebarHeaderItemSpacing
        headerTitleStack.detachesHiddenViews = true
        headerTitleStack.translatesAutoresizingMaskIntoConstraints = false
        headerTitleStack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        headerTitleStack.addArrangedSubview(topLabel)
        configurePinGlyph()
        headerTitleStack.addArrangedSubview(pinGlyphView)
        for badge in [attentionBadge, unreadBadge] {
            headerTitleStack.addArrangedSubview(badge)
            badge.setContentCompressionResistancePriority(.required, for: .horizontal)
            badge.target = self
            badge.action = #selector(handleCollapseControlClicked(_:))
        }
        headerTitleStack.setCustomSpacing(ShellMetrics.sidebarHeaderBadgeSpacing, after: attentionBadge)

        configureLabel(
            paneCountLabel,
            font: ShellMetrics.sidebarMetadataFont(),
            lineBreakMode: .byClipping
        )
        paneCountLabel.alignment = .right
        paneCountLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        paneCountLabel.setContentHuggingPriority(.required, for: .horizontal)

        collapseControl.target = self
        collapseControl.action = #selector(handleCollapseControlClicked(_:))

        topLabelHeaderView.addSubview(collapseControl)
        topLabelHeaderView.addSubview(headerTitleStack)
        topLabelHeaderView.addSubview(paneCountLabel)

        let contentCenterOffset = ShellMetrics.sidebarTopLabelTopPadding
            + ShellMetrics.sidebarTopLabelContentHeight / 2
        let titleLeading = headerTitleStack.leadingAnchor.constraint(
            equalTo: topLabelHeaderView.leadingAnchor,
            constant: ShellMetrics.sidebarHeaderTitleLeadingInset
        )
        topLabelLeadingConstraint = titleLeading
        NSLayoutConstraint.activate([
            topLabelHeaderView.heightAnchor.constraint(
                equalToConstant: ShellMetrics.sidebarTopLabelRowHeight
            ),
            collapseControl.leadingAnchor.constraint(
                equalTo: topLabelHeaderView.leadingAnchor,
                constant: ShellMetrics.sidebarHeaderChevronLeadingInset
                    - SidebarWorklaneCollapseControl.Metrics.hitPadding
            ),
            collapseControl.topAnchor.constraint(equalTo: topLabelHeaderView.topAnchor),
            collapseControl.bottomAnchor.constraint(equalTo: topLabelHeaderView.bottomAnchor),
            titleLeading,
            headerTitleStack.centerYAnchor.constraint(
                equalTo: topLabelHeaderView.topAnchor,
                constant: contentCenterOffset
            ),
            headerTitleStack.heightAnchor.constraint(
                equalToConstant: ShellMetrics.sidebarTopLabelContentHeight
            ),
            headerTitleStack.trailingAnchor.constraint(
                lessThanOrEqualTo: paneCountLabel.leadingAnchor,
                constant: -ShellMetrics.sidebarHeaderItemSpacing
            ),
            paneCountLabel.trailingAnchor.constraint(
                equalTo: topLabelHeaderView.trailingAnchor,
                constant: -ShellMetrics.sidebarHeaderTrailingInset
            ),
            paneCountLabel.centerYAnchor.constraint(equalTo: headerTitleStack.centerYAnchor),
            paneCountLabel.widthAnchor.constraint(
                greaterThanOrEqualToConstant: ShellMetrics.sidebarHeaderPaneCountMinimumWidth
            ),
        ])
    }

    /// Sized and tinted like the header chevron; hidden unless pinned.
    private func configurePinGlyph() {
        pinGlyphView.translatesAutoresizingMaskIntoConstraints = false
        pinGlyphView.imageScaling = .scaleProportionallyDown
        pinGlyphView.imageAlignment = .alignCenter
        pinGlyphView.image = NSImage(
            systemSymbolName: "pin.fill",
            accessibilityDescription: "Pinned"
        )?.withSymbolConfiguration(
            .init(pointSize: SidebarWorklaneCollapseControl.Metrics.chevronPointSize, weight: .bold)
        )
        pinGlyphView.toolTip = "Pinned to top"
        pinGlyphView.isHidden = true
        pinGlyphView.setContentCompressionResistancePriority(.required, for: .horizontal)
        pinGlyphView.setContentHuggingPriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            pinGlyphView.widthAnchor.constraint(equalToConstant: ShellMetrics.sidebarHeaderChevronSize),
            pinGlyphView.heightAnchor.constraint(equalToConstant: ShellMetrics.sidebarHeaderChevronSize),
        ])
    }

    /// The title is uppercase with a little tracking; both live in the
    /// attributed string so the color has to be set here too.
    private func renderTopLabel(text: String, color: NSColor) {
        topLabel.textColor = color
        topLabel.attributedStringValue = NSAttributedString(
            string: text,
            attributes: [
                .font: ShellMetrics.sidebarTitleFont(),
                .foregroundColor: color,
                .kern: ShellMetrics.SidebarRowTypography.topLabelKern,
            ]
        )
    }

    /// The collapsed summary line sits under the title at the title's
    /// indent, one activity-font line plus the card's closing padding.
    private func configureCollapsedSummaryLabel() {
        configureLabel(
            collapsedSummaryLabel,
            font: ShellMetrics.sidebarActivityFont(),
            lineBreakMode: .byTruncatingTail
        )
        collapsedSummaryLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        collapsedSummaryContainer.translatesAutoresizingMaskIntoConstraints = false
        collapsedSummaryContainer.addSubview(collapsedSummaryLabel)
        NSLayoutConstraint.activate([
            collapsedSummaryLabel.leadingAnchor.constraint(
                equalTo: collapsedSummaryContainer.leadingAnchor,
                constant: ShellMetrics.sidebarHeaderTitleLeadingInset
            ),
            collapsedSummaryLabel.trailingAnchor.constraint(
                lessThanOrEqualTo: collapsedSummaryContainer.trailingAnchor,
                constant: -ShellMetrics.sidebarHeaderTrailingInset
            ),
            collapsedSummaryLabel.topAnchor.constraint(equalTo: collapsedSummaryContainer.topAnchor),
            collapsedSummaryLabel.heightAnchor.constraint(
                equalToConstant: ShellMetrics.sidebarCollapsedSummaryLineHeight
            ),
            collapsedSummaryContainer.heightAnchor.constraint(
                equalToConstant: ShellMetrics.sidebarCollapsedSummaryLineHeight
                    + ShellMetrics.sidebarCollapsedSummaryBottomPadding
            ),
        ])
    }

    @objc
    private func handleCollapseControlClicked(_ sender: Any?) {
        guard let worklaneID else { return }
        onToggleCollapsedRequested?(worklaneID)
    }

    private func contentLabels() -> SidebarWorklaneRowContentRenderer.Labels {
        SidebarWorklaneRowContentRenderer.Labels(
            topLabel: topLabelHeaderView,
            primaryTextContainer: primaryTextContainer,
            contextPrefixLabel: contextPrefixLabel,
            statusContentStack: statusContentStack,
            detailLabels: detailLabels,
            overflowLabel: overflowLabel,
            collapsedSummaryLabel: collapsedSummaryContainer
        )
    }

    private func contentPaneRows() -> SidebarWorklaneRowContentRenderer.PaneRows {
        SidebarWorklaneRowContentRenderer.PaneRows(
            primaryRows: panePrimaryRows,
            detailLabels: paneDetailLabels,
            statusRows: paneStatusRows,
            serverRows: paneServerRows,
            taskListRows: paneTaskListRows,
            subagentRows: paneSubagentRows,
            buttons: paneRowButtons,
            containers: paneRowContainers
        )
    }

    func refreshRelativeTimes(now: Date) {
        paneRowRenderer.refreshRelativeTimes(now: now)
    }

    func primaryMinX(in view: NSView) -> CGFloat {
        guard let superview = primaryTextContainer.superview else {
            return view.convert(primaryBaseLabel.bounds, from: primaryBaseLabel).minX
        }

        let primaryTextFrame = convert(primaryTextContainer.frame, from: superview)
        return view.convert(primaryTextFrame, from: self).minX
    }

    private func configureLabel(
        _ label: NSTextField,
        font: NSFont,
        lineBreakMode: NSLineBreakMode
    ) {
        label.font = font
        label.lineBreakMode = lineBreakMode
        label.translatesAutoresizingMaskIntoConstraints = false
        label.maximumNumberOfLines = 1
    }

#if DEBUG
    private(set) var contentStackReplacementCountForTesting = 0

    var debugAccessForTesting: SidebarWorklaneRowDebugAccess {
        SidebarWorklaneRowDebugAccess(
            owner: self,
            currentSummary: currentSummary,
            currentStatusSymbolName: currentStatusSymbolName,
            isWorking: isWorking,
            isHovered: isHovered,
            isPaneRowHovered: isPaneRowHovered,
            shimmerCoordinator: shimmerCoordinator,
            configureApplyCount: configureApplyCountForTesting,
            textStack: textStack,
            topLabel: topLabel,
            primaryTextContainer: primaryTextContainer,
            primaryBaseLabel: primaryBaseLabel,
            primaryLabel: primaryLabel,
            contextPrefixLabel: contextPrefixLabel,
            statusBaseLabel: statusBaseLabel,
            statusLabel: statusLabel,
            statusContentStack: statusContentStack,
            statusProgressIndicator: statusProgressIndicator,
            statusProgressRevealView: statusProgressRevealView,
            overflowLabel: overflowLabel,
            detailLabels: detailLabels,
            panePrimaryRows: panePrimaryRows,
            paneDetailLabels: paneDetailLabels,
            paneStatusRows: paneStatusRows,
            paneServerRows: paneServerRows,
            paneTaskListRows: paneTaskListRows,
            paneSubagentRows: paneSubagentRows,
            paneRowButtons: paneRowButtons,
            paneRowContainers: paneRowContainers,
            tintLayer: chrome.tintLayer,
            collapseControl: collapseControl,
            attentionBadge: attentionBadge,
            unreadBadge: unreadBadge,
            paneCountLabel: paneCountLabel,
            collapsedSummaryLabel: collapsedSummaryLabel,
            setHovered: { [weak self] hovered in
                self?.isHovered = hovered
                self?.applyCurrentAppearance(animated: false)
            },
            setStatusProgressRevealVisible: { [weak self] isVisible, animated in
                self?.setStatusProgressRevealVisible(isVisible, animated: animated)
            }
        )
    }
#endif
}
