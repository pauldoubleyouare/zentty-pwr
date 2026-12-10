import AppKit

enum SidebarWorklaneRowStyleResolver {
    /// Resolved selected-row chrome: the near-opaque fill and a legible
    /// active-text color for that fill. The row's stroke is not here — a lane's
    /// border is owned end to end by `groupBorder`, so there is exactly one
    /// place that decides how a card is fenced.
    struct SelectedRowChrome {
        let background: NSColor
        let text: NSColor
    }

    /// The stroke fencing one worklane's card — header plus every pane row that
    /// belongs to that lane — off from the lanes above and below it.
    struct GroupBorder: Equatable {
        let color: NSColor
        let width: CGFloat
        /// Neon bloom cast behind the card. `nil` for everything except an
        /// active, lane-colored card on a dark sidebar.
        let glow: NSColor?
    }

    /// Group-border geometry: one 1.5pt weight for every card (3px at 2x).
    /// The lane hue and its alpha carry the boundary; an active card is told
    /// apart by a brighter stroke, not a heavier one.
    enum GroupBorderMetrics {
        static let idle: CGFloat = 1.5
        static let active: CGFloat = 1.5
    }

    /// Selected-row fill / text for the current emphasis mode.
    ///
    /// - `.subtle`, or `.vivid` without a worklane color: returns the theme's
    ///   accent-derived values untouched, so those paths stay byte-for-byte as
    ///   the core theme change produced them.
    /// - `.vivid` WITH a worklane color: rebuilds the vivid recipe around the
    ///   lane color so the selected row reads as clearly lane-tinted, mirroring
    ///   how the focused pane border prefers the worklane color over
    ///   `theme.paneBorderFocused` (see `PaneContainerView.applyVisualState`).
    ///   The text is re-guaranteed against the lane fill via
    ///   `ensuringTextContrast(on:)`.
    static func selectedRowChrome(
        worklaneColor: WorklaneColor?,
        activeBackground: NSColor,
        activeText: NSColor,
        theme: ZenttyTheme
    ) -> SelectedRowChrome {
        guard theme.sidebarSelectionEmphasis == .vivid, let worklaneColor else {
            return SelectedRowChrome(
                background: activeBackground,
                text: activeText
            )
        }

        let isDark = theme.sidebarGlassAppearance == .dark
        let sidebarSurface = theme.sidebarBackground.composited(
            over: theme.windowBackground
        )
        // Mirror AppTheme's vivid fill recipe, swapping the theme accent for the
        // lane color. Worklane colors are fixed, saturated hues that are never
        // ~= the sidebar surface, so the accent contrast-floor guard AppTheme
        // needs is unnecessary here.
        let laneFill = worklaneColor.tint(alpha: 1)
            .mixed(towards: sidebarSurface, amount: isDark ? 0.55 : 0.45)
            .withAlphaComponent(theme.reducedTransparency ? 0.96 : 0.92)
        let laneText = activeText.ensuringTextContrast(
            on: laneFill.composited(over: sidebarSurface)
        )
        return SelectedRowChrome(
            background: laneFill,
            text: laneText
        )
    }

    /// The lane-colored fence around a worklane card.
    ///
    /// Every card gets the same 2pt geometry so the sidebar always reads as a
    /// stack of discrete lanes rather than a run-on list; the lane color decides
    /// whether that fence is neon or neutral. Uncolored lanes fall back to the
    /// theme's row borders, which is the only thing that kept the boundary
    /// before — just drawn at the group weight instead of a hairline.
    ///
    /// Alpha is split by appearance and, on dark, by shade
    /// (`WorklaneColor.groupBorderAlphas`): light hexes and the darker picker
    /// rows need more weight to hold an edge.
    static func groupBorder(
        worklaneColor: WorklaneColor?,
        isActive: Bool,
        isHovered: Bool,
        isPaneRowHovered: Bool,
        activeBorder: NSColor,
        inactiveBorder: NSColor,
        theme: ZenttyTheme
    ) -> GroupBorder {
        let width = isActive ? GroupBorderMetrics.active : GroupBorderMetrics.idle

        guard let worklaneColor else {
            return GroupBorder(
                color: isActive ? activeBorder : inactiveBorder,
                width: width,
                glow: nil
            )
        }

        let isDark = theme.sidebarGlassAppearance == .dark
        let alpha = stateAlpha(
            worklaneColor.groupBorderAlphas(isDark: isDark),
            isActive: isActive,
            isHovered: isHovered,
            isPaneRowHovered: isPaneRowHovered
        )

        // The bloom is what makes the stroke read as neon rather than as a
        // plain outline, but it only works against a dark surface — on light it
        // muddies the card edge, so light gets the stroke alone.
        let glow: NSColor?
        if isActive && isDark && theme.reducedTransparency == false {
            glow = worklaneColor.tint(alpha: WorklaneColor.Alpha.groupGlow)
        } else {
            glow = nil
        }

        return GroupBorder(
            color: worklaneColor.tint(alpha: alpha),
            width: width,
            glow: glow
        )
    }

    static func tintColor(
        worklaneColor: WorklaneColor?,
        isActive: Bool,
        isHovered: Bool,
        isPaneRowHovered: Bool,
        theme: ZenttyTheme? = nil
    ) -> CGColor {
        guard let worklaneColor else {
            return NSColor.clear.cgColor
        }

        let alpha = stateAlpha(
            worklaneColor.cardTintAlphas(isDark: theme?.sidebarGlassAppearance == .dark),
            isActive: isActive,
            isHovered: isHovered,
            isPaneRowHovered: isPaneRowHovered
        )

        let tint = worklaneColor.tint(alpha: alpha)
        guard let theme else {
            return tint.cgColor
        }
        return resolved(tint, for: theme).cgColor
    }

    private static func stateAlpha(
        _ alphas: WorklaneColor.StateAlphas,
        isActive: Bool,
        isHovered: Bool,
        isPaneRowHovered: Bool
    ) -> CGFloat {
        if isActive {
            return alphas.active
        }
        if isHovered && !isPaneRowHovered {
            return alphas.hovered
        }
        return alphas.idle
    }

    static func backgroundColor(
        isActive: Bool,
        isWorking: Bool,
        isHovered: Bool,
        isPaneRowHovered: Bool,
        activeBackground: NSColor,
        hoverBackground: NSColor,
        inactiveBackground: NSColor,
        theme: ZenttyTheme
    ) -> NSColor {
        if isActive {
            guard isWorking else {
                return activeBackground
            }

            return activeBackground
                .mixed(towards: theme.sidebarGradientStart.brightenedForLabel, amount: 0.12)
        }

        if isHovered && !isPaneRowHovered {
            return hoverBackground
        }

        return inactiveBackground
    }

    static func resolvedBackgroundColor(
        isActive: Bool,
        isWorking: Bool,
        isHovered: Bool,
        isPaneRowHovered: Bool,
        isReorderDragActive: Bool,
        activeBackground: NSColor,
        hoverBackground: NSColor,
        inactiveBackground: NSColor,
        theme: ZenttyTheme
    ) -> NSColor {
        let background = backgroundColor(
            isActive: isActive,
            isWorking: isWorking,
            isHovered: isHovered,
            isPaneRowHovered: isPaneRowHovered,
            activeBackground: activeBackground,
            hoverBackground: hoverBackground,
            inactiveBackground: inactiveBackground,
            theme: theme
        )
        guard isReorderDragActive else {
            return background
        }

        let sidebarSurface = theme.sidebarBackground.composited(
            over: theme.windowBackground
        )
        return background
            .composited(over: sidebarSurface)
            .srgbClamped
            .withAlphaComponent(1)
    }

    /// Every text and mark color on a card that lists panes, resolved once
    /// per appearance pass.
    ///
    /// The greys are theme roles walked to 4.5:1 against the card surface
    /// (sidebar over window, plus the lane tint), so light themes and dim
    /// themes both hold AA. The status blue and red are fixed signal hues.
    struct PaneCardPalette {
        let laneTitle: NSColor
        let chevron: NSColor
        let paneCount: NSColor
        let collapsedSummary: NSColor
        let paneTitle: NSColor
        let idlePaneTitle: NSColor
        let activity: NSColor
        let userPrompt: NSColor
        let time: NSColor
        let needsYouTime: NSColor
        let respondedMark: NSColor
        let idleMark: NSColor
        /// The resting fill under the focused pane of the active lane.
        let focusedPaneBackground: NSColor
    }

    enum PaneCardMetrics {
        static let minimumTextContrast: CGFloat = 4.5
        /// How far the secondary grey steps toward tertiary for activity text.
        static let activityTertiaryMix: CGFloat = 0.5
        /// How far primary text steps toward secondary for quieter titles and
        /// the "You: " lead.
        static let quietTitleMix: CGFloat = 0.5
        static let idleMarkSurfaceMix: CGFloat = 0.25
        static let focusedPaneBackgroundAlpha: CGFloat = 0.07
        static let focusedPaneLaneTintAlpha: CGFloat = 0.16
    }

    static func paneCardPalette(
        worklaneColor: WorklaneColor?,
        isActive: Bool,
        isHovered: Bool,
        isPaneRowHovered: Bool,
        theme: ZenttyTheme
    ) -> PaneCardPalette {
        let surface = paneCardSurface(
            worklaneColor: worklaneColor,
            isActive: isActive,
            isHovered: isHovered,
            isPaneRowHovered: isPaneRowHovered,
            theme: theme
        )
        let minimum = PaneCardMetrics.minimumTextContrast
        // Theme greys are often the foreground at partial alpha: flatten onto
        // the card first so contrast is measured on what is drawn.
        func opaque(_ color: NSColor) -> NSColor {
            color.composited(over: surface).withAlphaComponent(1)
        }
        func legible(_ color: NSColor) -> NSColor {
            pushedToContrast(opaque(color), on: surface, minimum: minimum)
        }

        let laneHue = worklaneColor.map { laneLabelHue($0, theme: theme) }
        let quietTitle = opaque(theme.primaryText).mixed(
            towards: opaque(theme.secondaryText),
            amount: PaneCardMetrics.quietTitleMix
        )
        let activityGrey = opaque(theme.secondaryText).mixed(
            towards: opaque(theme.tertiaryText),
            amount: PaneCardMetrics.activityTertiaryMix
        )
        let metadata = legible(theme.tertiaryText)
        let focusedPaneBackground: NSColor
        if theme.sidebarSelectionEmphasis == .vivid, let worklaneColor {
            focusedPaneBackground = resolved(
                worklaneColor.tint(alpha: PaneCardMetrics.focusedPaneLaneTintAlpha),
                for: theme
            )
        } else {
            focusedPaneBackground = theme.primaryText.srgbClamped
                .withAlphaComponent(PaneCardMetrics.focusedPaneBackgroundAlpha)
        }

        return PaneCardPalette(
            laneTitle: legible(laneHue ?? theme.secondaryText),
            chevron: laneHue ?? metadata,
            paneCount: metadata,
            collapsedSummary: legible(activityGrey),
            paneTitle: legible(theme.primaryText),
            idlePaneTitle: legible(quietTitle),
            activity: legible(activityGrey),
            userPrompt: legible(quietTitle),
            time: metadata,
            needsYouTime: legible(SidebarPaneStatusMarkView.Palette.needsYouTime),
            respondedMark: legible(SidebarPaneStatusMarkView.Palette.responded),
            idleMark: opaque(theme.tertiaryText)
                .mixed(towards: surface, amount: PaneCardMetrics.idleMarkSurfaceMix),
            focusedPaneBackground: focusedPaneBackground
        )
    }

    /// The opaque color text on a pane card actually sits on.
    static func paneCardSurface(
        worklaneColor: WorklaneColor?,
        isActive: Bool,
        isHovered: Bool,
        isPaneRowHovered: Bool,
        theme: ZenttyTheme
    ) -> NSColor {
        let sidebarSurface = theme.sidebarBackground.composited(over: theme.windowBackground)
        let cardFill = theme.sidebarButtonInactiveBackground.composited(over: sidebarSurface)
        guard worklaneColor != nil else {
            return cardFill.withAlphaComponent(1)
        }
        let tint = NSColor(
            cgColor: tintColor(
                worklaneColor: worklaneColor,
                isActive: isActive,
                isHovered: isHovered,
                isPaneRowHovered: isPaneRowHovered,
                theme: theme
            )
        ) ?? .clear
        return tint.composited(over: cardFill).withAlphaComponent(1)
    }

    /// The lane hue as lane text and the chevron use it: pinned to the theme's
    /// appearance, then lifted toward white by the shade's `labelLift` so a
    /// mid or deep lane still reads on a dark card.
    static func laneLabelHue(_ worklaneColor: WorklaneColor, theme: ZenttyTheme) -> NSColor {
        let hue = resolved(worklaneColor.tint(alpha: 1), for: theme)
        let lift = worklaneColor.labelLift(isDark: theme.sidebarGlassAppearance == .dark)
        return lift > 0 ? hue.mixed(towards: .white, amount: lift) : hue
    }

    /// A lane color is dynamic (dark and light hexes); pin it to the
    /// theme's sidebar appearance rather than whatever is drawing now.
    static func resolved(_ color: NSColor, for theme: ZenttyTheme) -> NSColor {
        guard let appearance = NSAppearance(named: theme.sidebarGlassAppearance.nsAppearanceName) else {
            return color.srgbClamped
        }
        var resolvedColor = color
        appearance.performAsCurrentDrawingAppearance {
            resolvedColor = color.srgbClamped
        }
        return resolvedColor
    }

    static func paneRowInteractionColors(
        worklaneColor: WorklaneColor?,
        theme: ZenttyTheme
    ) -> (hover: NSColor, pressed: NSColor) {
        if let worklaneColor {
            return (
                worklaneColor.tint(alpha: WorklaneColor.Alpha.paneRowHover),
                worklaneColor.tint(alpha: WorklaneColor.Alpha.paneRowPressed)
            )
        }

        return (
            theme.sidebarButtonHoverBackground.withAlphaComponent(0.5),
            theme.sidebarButtonHoverBackground.withAlphaComponent(0.7)
        )
    }

    static func primaryTextColor(
        isActive: Bool,
        activeTextColor: NSColor,
        inactiveTextColor: NSColor
    ) -> NSColor {
        isActive ? activeTextColor : inactiveTextColor
    }

    /// The lane header's title color.
    ///
    /// An **active** card already sits on a lane-tinted fill, so tinting its
    /// title too would be the third statement of the same fact — it keeps the
    /// theme's active text. An **idle** colored card pulls the lane hue into
    /// what is otherwise flat tertiary text, which is what ties the header to
    /// the border around it.
    ///
    /// The hue (lifted for darker shades, see `laneLabelHue`) is mixed toward
    /// the tertiary text rather than used raw — a raw lane color reads as a
    /// swatch, not a label — and the result is then
    /// pushed to AA against the sidebar surface. A deep light-appearance hex
    /// blended with light-appearance tertiary text lands below 4.5:1 on its
    /// own, so the push is what makes the tie-in safe to ship on light.
    static func topLabelTextColor(
        worklaneColor: WorklaneColor? = nil,
        isActive: Bool,
        activeTextColor: NSColor,
        theme: ZenttyTheme
    ) -> NSColor {
        guard isActive == false, let worklaneColor else {
            return isActive ? activeTextColor.withAlphaComponent(0.66) : theme.tertiaryText
        }

        let sidebarSurface = theme.sidebarBackground.composited(
            over: theme.windowBackground
        )
        let tinted = theme.tertiaryText.mixed(
            towards: laneLabelHue(worklaneColor, theme: theme),
            amount: WorklaneColor.headerLabelTintAmount
        )
        return pushedToContrast(tinted, on: sidebarSurface, minimum: 4.5)
    }

    /// Walk a color away from a surface until it clears `minimum`.
    ///
    /// `NSColor.ensuringTextContrast` bails to near-white or near-black in one
    /// step, which would throw the lane hue away entirely. Stepping toward the
    /// same extreme instead keeps as much of the hue as the contrast budget
    /// allows, and always terminates: white on a dark surface (and black on a
    /// light one) clears any reachable minimum.
    private static func pushedToContrast(
        _ color: NSColor,
        on surface: NSColor,
        minimum: CGFloat
    ) -> NSColor {
        guard color.contrastRatio(against: surface) < minimum else {
            return color
        }

        let target: NSColor = surface.isDarkThemeColor ? .white : .black
        var amount: CGFloat = 0
        var candidate = color
        while amount < 1, candidate.contrastRatio(against: surface) < minimum {
            amount += 0.08
            candidate = color.mixed(towards: target, amount: min(amount, 1))
        }
        return candidate
    }

    static func overflowTextColor(
        isActive: Bool,
        activeTextColor: NSColor,
        theme: ZenttyTheme
    ) -> NSColor {
        isActive ? activeTextColor.withAlphaComponent(0.54) : theme.tertiaryText
    }

    static func detailTextColor(
        emphasis: WorklaneSidebarDetailEmphasis,
        isActive: Bool,
        theme: ZenttyTheme
    ) -> NSColor {
        switch emphasis {
        case .primary:
            return isActive
                ? theme.sidebarButtonActiveText.withAlphaComponent(0.78)
                : theme.secondaryText
        case .secondary:
            return isActive
                ? theme.sidebarButtonActiveText.withAlphaComponent(0.62)
                : theme.tertiaryText
        }
    }

    static func statusTextColor(
        attentionState: WorklaneAttentionState?,
        theme: ZenttyTheme
    ) -> NSColor {
        switch attentionState {
        case .running:
            return theme.statusRunning
        case .needsInput:
            return theme.statusNeedsInput
        case .unresolvedStop:
            return theme.statusStopped
        case .ready:
            return theme.statusReady
        case .checkBack:
            return theme.statusCheckBack
        case nil:
            return theme.secondaryText
        }
    }

    static func statusShimmerBaseColor(
        statusColor: NSColor,
        theme: ZenttyTheme
    ) -> NSColor {
        if theme.sidebarGlassAppearance == .dark {
            return statusColor.adjustedHSB(
                saturationBy: 0.18,
                brightnessBy: 0.10
            )
        }

        return statusColor.adjustedHSB(
            saturationBy: 0.14,
            brightnessBy: -0.04
        )
    }

    static func shimmerColor(
        baseTextColor: NSColor,
        worklaneColor: WorklaneColor?,
        coloredEmphasis: SidebarShimmerColorResolver.ColoredEmphasis,
        treatment: SidebarShimmerColorResolver.Treatment,
        isActive: Bool,
        theme: ZenttyTheme
    ) -> NSColor {
        SidebarShimmerColorResolver.shimmerColor(
            baseTextColor: baseTextColor,
            worklaneColor: worklaneColor,
            coloredEmphasis: coloredEmphasis,
            treatment: treatment,
            isActive: isActive,
            theme: theme
        )
    }

    static func renderedBaseTextColor(
        _ textColor: NSColor,
        isShimmering: Bool,
        treatment: SidebarShimmerColorResolver.Treatment
    ) -> NSColor {
        guard isShimmering else {
            return textColor
        }

        switch treatment {
        case .highlight:
            return textColor.withAlphaComponent(textColor.alphaComponent * 0.78)
        case .shadow:
            return textColor
        }
    }
}
