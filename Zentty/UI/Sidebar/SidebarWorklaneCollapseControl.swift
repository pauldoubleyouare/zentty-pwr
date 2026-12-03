import AppKit

/// Leading disclosure chevron on a worklane card's header. A click toggles
/// the card and never reaches the row (no select, no drag).
@MainActor
final class SidebarWorklaneCollapseControl: NSButton {
    enum Metrics {
        static let chevronPointSize: CGFloat = 9
        static let chevronSize = ShellMetrics.sidebarHeaderChevronSize
        /// Clear space added around the chevron for the click target.
        static let hitPadding: CGFloat = 4
    }

    private let chevronView = NSImageView()

    private(set) var isCollapsed = false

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

    /// The control owns every point inside it; the chevron is decoration.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, let superview else { return nil }
        return bounds.contains(convert(point, from: superview)) ? self : nil
    }

    func configure(isCollapsed: Bool) {
        self.isCollapsed = isCollapsed
        chevronView.image = NSImage(
            systemSymbolName: isCollapsed ? "chevron.right" : "chevron.down",
            accessibilityDescription: nil
        )?.withSymbolConfiguration(
            .init(pointSize: Metrics.chevronPointSize, weight: .bold)
        )
        let action = isCollapsed ? "Expand Worklane" : "Collapse Worklane"
        toolTip = action
        setAccessibilityLabel(action)
    }

    func applyColors(chevron: NSColor) {
        chevronView.contentTintColor = chevron
    }

#if DEBUG
    var chevronSymbolForTesting: String { isCollapsed ? "chevron.right" : "chevron.down" }
    var chevronColorForTesting: NSColor? { chevronView.contentTintColor }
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
        addSubview(chevronView)

        NSLayoutConstraint.activate([
            chevronView.centerXAnchor.constraint(equalTo: centerXAnchor),
            chevronView.centerYAnchor.constraint(equalTo: centerYAnchor),
            chevronView.widthAnchor.constraint(equalToConstant: Metrics.chevronSize),
            chevronView.heightAnchor.constraint(equalToConstant: Metrics.chevronSize),
            widthAnchor.constraint(equalToConstant: Metrics.chevronSize + Metrics.hitPadding * 2),
        ])
        configure(isCollapsed: false)
        applyColors(chevron: .secondaryLabelColor)
    }
}

/// A count pill a collapsed worklane header shows after its title: red for
/// panes that need you, green for unread replies. A click toggles the card,
/// the same as the chevron.
@MainActor
final class SidebarWorklaneAttentionBadge: NSButton {
    enum Kind {
        /// Panes waiting on input or an approval: the red dot's count.
        case needsYou
        /// Agent replies not yet opened: the green dot's count.
        case unreadReply

        func spokenCount(_ count: Int) -> String {
            switch self {
            case .needsYou: count == 1 ? "1 pane needs you" : "\(count) panes need you"
            case .unreadReply: count == 1 ? "1 unread reply" : "\(count) unread replies"
            }
        }
    }

    static let needsYouFillColor = NSColor(srgbRed: 0xD9 / 255, green: 0x2D / 255, blue: 0x20 / 255, alpha: 1)
    /// The fill until the card's appearance pass sets one. The red is fixed
    /// across themes: it is a signal, not chrome. The row replaces the green
    /// with the card's legible responded green, so it matches the expanded
    /// rows' dot.
    static func defaultFillColor(for kind: Kind) -> NSColor {
        switch kind {
        case .needsYou: needsYouFillColor
        case .unreadReply: SidebarPaneStatusMarkView.Palette.responded
        }
    }
    static let lightTextColor = NSColor.white
    static let darkTextColor = NSColor(srgbRed: 0x0A / 255, green: 0x0A / 255, blue: 0x0C / 255, alpha: 1)

    /// White or near-black, whichever reads better on `fill`: white on the
    /// red, dark on the bright green (white there is about 2:1).
    static func countTextColor(on fill: NSColor) -> NSColor {
        let opaqueFill = fill.srgbClamped.withAlphaComponent(1)
        return lightTextColor.contrastRatio(against: opaqueFill)
            >= darkTextColor.contrastRatio(against: opaqueFill)
            ? lightTextColor
            : darkTextColor
    }

    let kind: Kind

    private let countLabel = NSTextField(labelWithString: "")

    private(set) var count: Int?
    private(set) var fillColor: NSColor

    init(kind: Kind) {
        self.kind = kind
        fillColor = Self.defaultFillColor(for: kind)
        super.init(frame: .zero)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var allowsVibrancy: Bool { false }

    override var mouseDownCanMoveWindow: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, let superview else { return nil }
        return bounds.contains(convert(point, from: superview)) ? self : nil
    }

    /// Hidden for nil or zero.
    func configure(count: Int?) {
        guard let count, count > 0 else {
            self.count = nil
            countLabel.stringValue = ""
            isHidden = true
            setAccessibilityLabel(nil)
            return
        }
        self.count = count
        countLabel.stringValue = count > 99 ? "99+" : "\(count)"
        isHidden = false
        let spoken = kind.spokenCount(count)
        toolTip = spoken
        setAccessibilityLabel(spoken)
    }

    /// Sets the pill's fill and picks the count's text color to match.
    func applyFill(_ color: NSColor) {
        fillColor = color.srgbClamped.withAlphaComponent(1)
        layer?.backgroundColor = fillColor.cgColor
        countLabel.textColor = Self.countTextColor(on: fillColor)
    }

#if DEBUG
    var textForTesting: String { countLabel.stringValue }
    var textColorForTesting: NSColor? { countLabel.textColor }
#endif

    private func setup() {
        isBordered = false
        bezelStyle = .regularSquare
        title = ""
        image = nil
        setButtonType(.momentaryChange)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityRole(.button)
        wantsLayer = true
        layer?.cornerRadius = ShellMetrics.sidebarHeaderBadgeHeight / 2
        layer?.masksToBounds = true
        isHidden = true

        countLabel.translatesAutoresizingMaskIntoConstraints = false
        countLabel.font = ShellMetrics.SidebarRowTypography.badgeFont()
        countLabel.alignment = .center
        countLabel.isBezeled = false
        countLabel.drawsBackground = false
        countLabel.isEditable = false
        countLabel.isSelectable = false
        countLabel.setContentHuggingPriority(.required, for: .horizontal)
        addSubview(countLabel)
        applyFill(fillColor)

        let padding = ShellMetrics.sidebarHeaderBadgeHorizontalPadding
        let hugsCount = widthAnchor.constraint(equalTo: countLabel.widthAnchor, constant: padding * 2)
        hugsCount.priority = .defaultHigh
        NSLayoutConstraint.activate([
            hugsCount,
            heightAnchor.constraint(equalToConstant: ShellMetrics.sidebarHeaderBadgeHeight),
            widthAnchor.constraint(greaterThanOrEqualToConstant: ShellMetrics.sidebarHeaderBadgeHeight),
            countLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            countLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            countLabel.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: padding),
            countLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -padding),
        ])
    }
}
