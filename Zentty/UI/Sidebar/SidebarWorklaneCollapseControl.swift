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

/// The red "needs you" count pill a collapsed worklane header shows after its
/// title. A click toggles the card, the same as the chevron.
@MainActor
final class SidebarWorklaneAttentionBadge: NSButton {
    /// Fixed across themes: it is a signal, not chrome.
    static let fillColor = NSColor(srgbRed: 0xD9 / 255, green: 0x2D / 255, blue: 0x20 / 255, alpha: 1)

    private let countLabel = NSTextField(labelWithString: "")

    private(set) var count: Int?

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
        let spoken = count == 1 ? "1 pane needs you" : "\(count) panes need you"
        toolTip = spoken
        setAccessibilityLabel(spoken)
    }

#if DEBUG
    var textForTesting: String { countLabel.stringValue }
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
        layer?.backgroundColor = Self.fillColor.cgColor
        isHidden = true

        countLabel.translatesAutoresizingMaskIntoConstraints = false
        countLabel.font = ShellMetrics.SidebarRowTypography.badgeFont()
        countLabel.textColor = .white
        countLabel.alignment = .center
        countLabel.isBezeled = false
        countLabel.drawsBackground = false
        countLabel.isEditable = false
        countLabel.isSelectable = false
        countLabel.setContentHuggingPriority(.required, for: .horizontal)
        addSubview(countLabel)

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
