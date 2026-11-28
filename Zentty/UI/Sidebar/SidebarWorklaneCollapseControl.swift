import AppKit

/// Trailing control on a worklane card's title header: an optional red
/// "needs you" count pill (collapsed cards only) followed by the disclosure
/// chevron. The whole control is one button, so a click on the pill or the
/// chevron toggles the card and never reaches the row (no select, no drag).
@MainActor
final class SidebarWorklaneCollapseControl: NSButton {
    enum Metrics {
        static let chevronPointSize: CGFloat = 9
        static let chevronSlotWidth: CGFloat = 12
        static let badgeHeight: CGFloat = 14
        static let badgeHorizontalPadding: CGFloat = 4
        static let badgeFontSize: CGFloat = 10
        static let spacing: CGFloat = 4
        /// Leading pad inside the control: widens the click target without
        /// moving the chevron.
        static let leadingHitPadding: CGFloat = 4
    }

    private let chevronView = NSImageView()
    private let badgeView = NSView()
    private let badgeLabel = NSTextField(labelWithString: "")
    private let contentStack = NSStackView()

    private(set) var isCollapsed = false
    private(set) var badgeCount: Int?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var allowsVibrancy: Bool { false }

    override var mouseDownCanMoveWindow: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override var intrinsicContentSize: NSSize {
        contentStack.fittingSize
    }

    /// The control owns every point inside it; the chevron and pill are
    /// decoration, not separate targets.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, let superview else { return nil }
        return bounds.contains(convert(point, from: superview)) ? self : nil
    }

    func configure(isCollapsed: Bool, badgeCount: Int?) {
        self.isCollapsed = isCollapsed
        self.badgeCount = badgeCount
        let symbolName = isCollapsed ? "chevron.right" : "chevron.down"
        chevronView.image = NSImage(
            systemSymbolName: symbolName,
            accessibilityDescription: nil
        )?.withSymbolConfiguration(
            .init(pointSize: Metrics.chevronPointSize, weight: .semibold)
        )
        if let badgeCount, badgeCount > 0 {
            badgeLabel.stringValue = badgeCount > 99 ? "99+" : "\(badgeCount)"
            badgeView.isHidden = false
        } else {
            badgeLabel.stringValue = ""
            badgeView.isHidden = true
        }

        let action = isCollapsed ? "Expand Worklane" : "Collapse Worklane"
        toolTip = action
        setAccessibilityLabel(action)
        if let badgeCount, badgeCount > 0 {
            setAccessibilityValue(badgeCount == 1 ? "1 pane needs you" : "\(badgeCount) panes need you")
        } else {
            setAccessibilityValue(nil)
        }
        invalidateIntrinsicContentSize()
    }

    func applyColors(chevron: NSColor) {
        chevronView.contentTintColor = chevron
        badgeView.layer?.backgroundColor = NSColor.systemRed.cgColor
        badgeLabel.textColor = .white
    }

#if DEBUG
    var isBadgeVisibleForTesting: Bool { !badgeView.isHidden }
    var badgeTextForTesting: String { badgeLabel.stringValue }
    var chevronSymbolForTesting: String { isCollapsed ? "chevron.right" : "chevron.down" }
#endif

    private func setup() {
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        image = nil
        setButtonType(.momentaryChange)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityRole(.button)

        chevronView.translatesAutoresizingMaskIntoConstraints = false
        chevronView.imageScaling = .scaleProportionallyDown
        chevronView.imageAlignment = .alignCenter

        badgeView.translatesAutoresizingMaskIntoConstraints = false
        badgeView.wantsLayer = true
        badgeView.layer?.cornerRadius = Metrics.badgeHeight / 2
        badgeView.layer?.masksToBounds = true
        badgeView.isHidden = true

        badgeLabel.translatesAutoresizingMaskIntoConstraints = false
        badgeLabel.font = NSFont.monospacedDigitSystemFont(ofSize: Metrics.badgeFontSize, weight: .bold)
        badgeLabel.alignment = .center
        badgeLabel.isBezeled = false
        badgeLabel.drawsBackground = false
        badgeLabel.isEditable = false
        badgeLabel.isSelectable = false
        badgeView.addSubview(badgeLabel)

        contentStack.orientation = .horizontal
        contentStack.alignment = .centerY
        contentStack.spacing = Metrics.spacing
        contentStack.detachesHiddenViews = true
        contentStack.edgeInsets = NSEdgeInsets(top: 0, left: Metrics.leadingHitPadding, bottom: 0, right: 0)
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        contentStack.addArrangedSubview(badgeView)
        contentStack.addArrangedSubview(chevronView)
        addSubview(contentStack)

        NSLayoutConstraint.activate([
            contentStack.leadingAnchor.constraint(equalTo: leadingAnchor),
            contentStack.trailingAnchor.constraint(equalTo: trailingAnchor),
            contentStack.topAnchor.constraint(equalTo: topAnchor),
            contentStack.bottomAnchor.constraint(equalTo: bottomAnchor),
            chevronView.widthAnchor.constraint(equalToConstant: Metrics.chevronSlotWidth),
            chevronView.heightAnchor.constraint(equalToConstant: Metrics.badgeHeight),
            badgeView.heightAnchor.constraint(equalToConstant: Metrics.badgeHeight),
            badgeView.widthAnchor.constraint(greaterThanOrEqualToConstant: Metrics.badgeHeight),
            badgeLabel.centerYAnchor.constraint(equalTo: badgeView.centerYAnchor),
            badgeLabel.leadingAnchor.constraint(
                equalTo: badgeView.leadingAnchor,
                constant: Metrics.badgeHorizontalPadding
            ),
            badgeLabel.trailingAnchor.constraint(
                equalTo: badgeView.trailingAnchor,
                constant: -Metrics.badgeHorizontalPadding
            ),
        ])
        applyColors(chevron: .secondaryLabelColor)
    }
}
