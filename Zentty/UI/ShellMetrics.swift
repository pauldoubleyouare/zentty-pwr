import AppKit

enum ChromeGeometry {
    /// Outer window corner radius. On macOS 26 (Tahoe) the empty `unifiedCompact`
    /// toolbar attached in MainWindowController bumps NSThemeFrame to 26pt so the
    /// shell clip composites flush with the native silhouette. On Sonoma/Sequoia
    /// NSThemeFrame's titled-window radius is ~10pt and the toolbar trick has
    /// only a marginal effect, so 10pt is the safe match.
    static let outerWindowRadius: CGFloat = {
        if #available(macOS 26.0, *) {
            return 26
        }
        return 10
    }()
    static let shellInset: CGFloat = 8
    static let paneInset: CGFloat = 4
    static let rowInset: CGFloat = 4
    static let pillInset: CGFloat = 2

    static let headerHeight: CGFloat = 38
    static let headerHorizontalInset: CGFloat = 0
    /// Vertical inset between the window's top edge and the chrome row, also
    /// used as the gap between the chrome's bottom and the canvas top. Half
    /// the side `shellInset` so the chrome icons land in the optical center
    /// of the dark zone framing them.
    static let headerOuterPadding: CGFloat = 4

    static let trafficLightOpticalLeadingOffset: CGFloat = 11
    static let trafficLightOpticalTopOffset: CGFloat = 11
    static let trafficLightLeadingInset: CGFloat = shellInset + trafficLightOpticalLeadingOffset
    static let trafficLightTopInset: CGFloat = shellInset + trafficLightOpticalTopOffset
    static let trafficLightSpacing: CGFloat = 8

    static func innerRadius(outerRadius: CGFloat, inset: CGFloat) -> CGFloat {
        max(0, outerRadius - inset)
    }

    static func clipSafeInnerBorderInset(
        parentRadius: CGFloat,
        childRadius: CGFloat,
        borderWidth: CGFloat = 1
    ) -> CGFloat {
        guard parentRadius > 0, childRadius > 0 else {
            return 0
        }

        let clampedChildRadius = min(childRadius, parentRadius)
        let verticalOffset = parentRadius - clampedChildRadius
        let allowedHalfWidth = sqrt(
            max(0, (parentRadius * parentRadius) - (verticalOffset * verticalOffset)))
        let curveInset = max(0, parentRadius - allowedHalfWidth)
        return max(borderWidth / 2, curveInset + (borderWidth / 2))
    }

    static func snappedOutwardInset(_ inset: CGFloat, backingScaleFactor: CGFloat) -> CGFloat {
        let scale = max(1, backingScaleFactor)
        return (inset * scale).rounded(.up) / scale
    }

    static func backingPixelInset(backingScaleFactor: CGFloat) -> CGFloat {
        1 / max(1, backingScaleFactor)
    }

    static let contentShellRadius: CGFloat = innerRadius(
        outerRadius: outerWindowRadius,
        inset: shellInset
    )
    static let paneRadius: CGFloat = innerRadius(
        outerRadius: contentShellRadius,
        inset: paneInset
    )
    static let sidebarRadius: CGFloat = paneRadius
    static let rowRadius: CGFloat = innerRadius(
        outerRadius: sidebarRadius,
        inset: rowInset
    )
    static let pillRadius: CGFloat = innerRadius(
        outerRadius: rowRadius,
        inset: pillInset
    )

    static func iconButtonHoverBackground(theme: ZenttyTheme, isHovered: Bool) -> NSColor {
        guard isHovered else { return .clear }
        let mix: CGFloat = theme.topChromeBackground.isDarkThemeColor ? 0.12 : 0.18
        return theme.topChromeBackground
            .mixed(towards: theme.primaryText, amount: mix)
            .withAlphaComponent(min(1, theme.topChromeBackground.alphaComponent + 0.10))
    }

    static func paneBorderInset(backingScaleFactor: CGFloat) -> CGFloat {
        let clipSafeInset = clipSafeInnerBorderInset(
            parentRadius: contentShellRadius,
            childRadius: paneRadius,
            borderWidth: 1
        )
        let antialiasGuardInset = backingPixelInset(backingScaleFactor: backingScaleFactor)
        return snappedOutwardInset(
            clipSafeInset + antialiasGuardInset,
            backingScaleFactor: backingScaleFactor
        )
    }
}

enum ShellMetrics {
    enum SidebarRowTypography {
        /// Lane title: uppercase monospaced caps, tracked out.
        static func topLabelFont() -> NSFont {
            NSFont.monospacedSystemFont(ofSize: 11, weight: .semibold)
        }

        /// 0.08em at 11pt.
        static let topLabelKern: CGFloat = 0.88

        static func primaryFont() -> NSFont {
            NSFont.systemFont(ofSize: 13, weight: .medium)
        }

        /// A pane title with an unread reply: bold, like an unread message.
        static func unreadPrimaryFont() -> NSFont {
            NSFont.systemFont(ofSize: 13, weight: .bold)
        }

        /// The pane's latest prompt or reply under its title.
        static func activityFont() -> NSFont {
            NSFont.systemFont(ofSize: 12, weight: .regular)
        }

        /// Pane count, relative time and attention badge.
        static func metadataFont() -> NSFont {
            NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        }

        static func badgeFont() -> NSFont {
            NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold)
        }

        static func statusFont() -> NSFont {
            NSFont.systemFont(ofSize: 11, weight: .semibold)
        }

        static func detailFont() -> NSFont {
            NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        }

        static func overflowFont() -> NSFont {
            NSFont.systemFont(ofSize: 11, weight: .regular)
        }

        static let topLabelLineHeight = lineHeight(for: topLabelFont())
        static let primaryLineHeight = lineHeight(for: primaryFont())
        static let statusLineHeight = lineHeight(for: statusFont())
        static let detailLineHeight = lineHeight(for: detailFont())
        static let overflowLineHeight = lineHeight(for: overflowFont())

        private static func lineHeight(for font: NSFont) -> CGFloat {
            let sample = NSAttributedString(
                string: "Ag",
                attributes: [.font: font]
            )
            return ceil(sample.size().height)
        }
    }

    static let outerInset: CGFloat = ChromeGeometry.shellInset
    static let shellGap: CGFloat = ChromeGeometry.shellInset
    static let canvasOuterInset: CGFloat = outerInset
    static let canvasSidebarGap: CGFloat = shellGap

    static let outerWindowRadius: CGFloat = ChromeGeometry.outerWindowRadius
    static let contentShellRadius: CGFloat = ChromeGeometry.contentShellRadius
    static let sidebarRadius: CGFloat = ChromeGeometry.sidebarRadius
    static let paneRadius: CGFloat = ChromeGeometry.paneRadius
    static let rowRadius: CGFloat = ChromeGeometry.rowRadius
    static let pillRadius: CGFloat = ChromeGeometry.pillRadius

    static let headerHeight: CGFloat = ChromeGeometry.headerHeight
    static let headerHorizontalInset: CGFloat = ChromeGeometry.headerHorizontalInset
    static let headerOuterPadding: CGFloat = ChromeGeometry.headerOuterPadding
    static let contentPadding: CGFloat = 8

    static let sidebarContentInset: CGFloat = 8
    static let sidebarHeaderHeight: CGFloat = 40
    static let sidebarTopInset: CGFloat = sidebarHeaderHeight
    static let sidebarBottomInset: CGFloat = 18
    static let sidebarRowHorizontalInset: CGFloat = 12
    static let sidebarWorklaneTextHorizontalInset: CGFloat = 6
    static let sidebarRowTopInset: CGFloat = 8
    static let sidebarRowBottomInset: CGFloat = 8
    static let sidebarRowVerticalPadding: CGFloat = sidebarRowTopInset + sidebarRowBottomInset
    static let sidebarRowInterlineSpacing: CGFloat = 3
    static let sidebarTitleLineHeight: CGFloat = SidebarRowTypography.topLabelLineHeight
    /// Worklane header: padding above and below one content line tall enough
    /// for the attention badge, so the header never changes height with it.
    static let sidebarTopLabelTopPadding: CGFloat = 8
    static let sidebarTopLabelBottomPadding: CGFloat = 6
    static let sidebarTopLabelContentHeight: CGFloat = 18
    static let sidebarTopLabelRowHeight: CGFloat =
        sidebarTopLabelTopPadding + sidebarTopLabelContentHeight + sidebarTopLabelBottomPadding
    /// Header columns, measured from the header's leading edge: the chevron
    /// sits over the pane rows' status marks, the title over their text.
    static let sidebarHeaderChevronLeadingInset: CGFloat = 6
    static let sidebarHeaderChevronSize: CGFloat = 10
    static let sidebarHeaderItemSpacing: CGFloat = 8
    static let sidebarHeaderTitleLeadingInset: CGFloat =
        sidebarHeaderChevronLeadingInset + sidebarHeaderChevronSize + sidebarHeaderItemSpacing
    static let sidebarHeaderTrailingInset: CGFloat = 8
    static let sidebarHeaderPaneCountMinimumWidth: CGFloat = 16
    static let sidebarHeaderBadgeHeight: CGFloat = 18
    static let sidebarHeaderBadgeHorizontalPadding: CGFloat = 5
    /// Between the red and green pills when a collapsed card shows both.
    static let sidebarHeaderBadgeSpacing: CGFloat = 4
    /// Collapsed card: one summary line under the title, then breathing room.
    static let sidebarCollapsedSummaryLineHeight: CGFloat = 16
    static let sidebarCollapsedSummaryBottomPadding: CGFloat = 6
    static let sidebarPrimaryLineHeight: CGFloat = SidebarRowTypography.primaryLineHeight
    static let sidebarStatusLineHeight: CGFloat = SidebarRowTypography.statusLineHeight
    static let sidebarDetailLineHeight: CGFloat = SidebarRowTypography.detailLineHeight
    static let sidebarOverflowLineHeight: CGFloat = SidebarRowTypography.overflowLineHeight
    static let sidebarCompactRowHeight: CGFloat =
        sidebarRowTopInset
        + sidebarRowBottomInset
        + sidebarPrimaryLineHeight
    static let sidebarExpandedRowHeight: CGFloat = sidebarRowHeight(
        includesTopLabel: true,
        includesStatus: true,
        detailLineCount: 1,
        includesOverflow: false
    )
    static let sidebarRowCornerRadius: CGFloat = ChromeGeometry.rowRadius
    static let sidebarFooterIconSpacing: CGFloat = 12
    static let sidebarCreateWorklaneHorizontalInset: CGFloat = 6
    static let sidebarCreateWorklaneIconSpacing: CGFloat = 8
    static let sidebarCreateWorklaneButtonHeight: CGFloat = 24
    static let sidebarHeaderControlCornerRadius: CGFloat = max(8, ChromeGeometry.pillRadius)
    static let sidebarCreateWorklanePinnedVerticalOffset: CGFloat = -2
    static let sidebarHeaderPeekTopInset: CGFloat = 24
    static let sidebarCreateWorklanePeekVerticalOffset: CGFloat = 8
    static let sidebarCreateWorklanePinnedLeadingPad: CGFloat = 4
    static let footerHeight: CGFloat = sidebarCreateWorklaneButtonHeight
    /// Card edge (border included) to pane row, each side.
    static let sidebarPaneRowHorizontalInset: CGFloat = 5
    /// Card edge to header (top) and to the last pane row (bottom).
    static let sidebarPaneCardTopInset: CGFloat = 3
    static let sidebarPaneCardBottomInset: CGFloat = 5
    /// Gap between two pane rows in one card.
    static let sidebarPaneRowSpacing: CGFloat = 1
    static let sidebarPaneButtonHorizontalInset: CGFloat = 6
    static let sidebarPaneButtonTrailingInset: CGFloat = 8
    static let sidebarPaneButtonVerticalInset: CGFloat = 7
    static let sidebarPaneButtonCornerRadius: CGFloat = 6
    /// Pane row columns: status mark, text, relative time.
    static let sidebarPaneStatusMarkColumnWidth: CGFloat = 14
    static let sidebarPaneColumnSpacing: CGFloat = 10
    /// Wide enough for "59m", "23h" or "now" in the metadata font.
    static let sidebarPaneTimeColumnWidth: CGFloat = ceil(
        NSAttributedString(
            string: "00m",
            attributes: [.font: SidebarRowTypography.metadataFont()]
        ).size().width
    )
    static let sidebarPaneTitleLineHeight: CGFloat = 18
    static let sidebarPaneActivityLineHeight: CGFloat = 16
    /// Between a pane's title, activity and any status, server or list rows.
    static let sidebarPaneContentSpacing: CGFloat = 2
    static let paneSubRowHeight: CGFloat = 24
    static let paneSubRowIndent: CGFloat = 16
    /// Band stolen from each adjacent worklane row edge so the narrow
    /// inter-row gap becomes a hittable new-worklane drop zone during pane drags.
    static let sidebarNewWorklaneGapStealBand: CGFloat = 6
    /// Wider band used while a gap's placeholder is already showing, so the
    /// target doesn't flicker when the cursor lingers near a row edge.
    static let sidebarNewWorklaneGapExitBand: CGFloat = 12

    static let trafficLightLeadingInset: CGFloat = ChromeGeometry.trafficLightLeadingInset
    static let trafficLightTopInset: CGFloat = ChromeGeometry.trafficLightTopInset
    static let trafficLightSpacing: CGFloat = ChromeGeometry.trafficLightSpacing

    static func sidebarRowHeight(
        includesTopLabel: Bool,
        includesStatus: Bool,
        detailLineCount: Int,
        includesOverflow: Bool
    ) -> CGFloat {
        let clampedDetailLineCount = max(0, detailLineCount)
        let topLabelRowHeight = sidebarTopLabelRowHeight
        let visibleLineHeights: [CGFloat] =
            [
                includesTopLabel ? topLabelRowHeight : nil,
                sidebarPrimaryLineHeight,
                includesStatus ? sidebarStatusLineHeight : nil,
            ]
            .compactMap { $0 }
            + Array(repeating: sidebarDetailLineHeight, count: clampedDetailLineCount)
            + (includesOverflow ? [sidebarOverflowLineHeight] : [])

        let textHeight = visibleLineHeights.reduce(0, +)
        let spacingHeight =
            CGFloat(max(0, visibleLineHeights.count - 1)) * sidebarRowInterlineSpacing
        return sidebarRowTopInset
            + sidebarRowBottomInset
            + textHeight
            + spacingHeight
    }

    static func sidebarTitleFont() -> NSFont {
        SidebarRowTypography.topLabelFont()
    }

    static func sidebarPrimaryFont() -> NSFont {
        SidebarRowTypography.primaryFont()
    }

    static func sidebarPaneTitleFont(isUnread: Bool) -> NSFont {
        isUnread ? SidebarRowTypography.unreadPrimaryFont() : SidebarRowTypography.primaryFont()
    }

    static func sidebarStatusFont() -> NSFont {
        SidebarRowTypography.statusFont()
    }

    static func sidebarDetailFont() -> NSFont {
        SidebarRowTypography.detailFont()
    }

    static func sidebarOverflowFont() -> NSFont {
        SidebarRowTypography.overflowFont()
    }

    static func sidebarActivityFont() -> NSFont {
        SidebarRowTypography.activityFont()
    }

    static func sidebarMetadataFont() -> NSFont {
        SidebarRowTypography.metadataFont()
    }
}
