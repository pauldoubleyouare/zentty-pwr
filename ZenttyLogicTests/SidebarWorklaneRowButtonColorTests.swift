import AppKit
import XCTest
@testable import Zentty

@MainActor
final class SidebarWorklaneRowButtonColorTests: AppKitTestCase {
    func test_style_resolver_tint_uses_hover_alpha_only_when_pane_row_is_not_hovered() {
        let tint = SidebarWorklaneRowStyleResolver.tintColor(
            worklaneColor: .red,
            isActive: false,
            isHovered: true,
            isPaneRowHovered: false
        )
        let paneHoveredTint = SidebarWorklaneRowStyleResolver.tintColor(
            worklaneColor: .red,
            isActive: false,
            isHovered: true,
            isPaneRowHovered: true
        )

        XCTAssertEqual(tint.alpha, WorklaneColor.Alpha.hover, accuracy: 0.001)
        XCTAssertEqual(paneHoveredTint.alpha, WorklaneColor.Alpha.inactive, accuracy: 0.001)
    }

    func test_no_color_leaves_tint_layer_clear() {
        let row = makeRow()
        row.configure(with: makeSummary(color: nil, isActive: false), theme: ZenttyTheme.fallback(for: nil), animated: false)
        let cg = row.debugSnapshotForTesting.tintLayerBackgroundColor ?? NSColor.clear.cgColor
        XCTAssertEqual(cg.alpha, 0, accuracy: 0.001)
    }

    func test_inactive_colored_row_uses_inactive_alpha() {
        let row = makeRow()
        row.configure(with: makeSummary(color: .red, isActive: false), theme: ZenttyTheme.fallback(for: nil), animated: false)
        let alpha = row.debugSnapshotForTesting.tintLayerBackgroundColor?.alpha ?? -1
        XCTAssertEqual(alpha, WorklaneColor.Alpha.inactive, accuracy: 0.001)
    }

    func test_hovered_colored_row_uses_hover_alpha() {
        let row = makeRow()
        row.configure(with: makeSummary(color: .blue, isActive: false), theme: ZenttyTheme.fallback(for: nil), animated: false)
        row.performDebugInteractionForTesting(.setHovered(true))
        let alpha = row.debugSnapshotForTesting.tintLayerBackgroundColor?.alpha ?? -1
        XCTAssertEqual(alpha, WorklaneColor.Alpha.hover, accuracy: 0.001)
    }

    func test_active_colored_row_uses_active_alpha() {
        let row = makeRow()
        row.configure(with: makeSummary(color: .green, isActive: true), theme: ZenttyTheme.fallback(for: nil), animated: false)
        let alpha = row.debugSnapshotForTesting.tintLayerBackgroundColor?.alpha ?? -1
        XCTAssertEqual(alpha, WorklaneColor.Alpha.active, accuracy: 0.001)
    }

    func test_clearing_color_resets_tint() {
        let row = makeRow()
        let theme = ZenttyTheme.fallback(for: nil)
        row.configure(with: makeSummary(color: .purple, isActive: false), theme: theme, animated: false)
        XCTAssertGreaterThan(row.debugSnapshotForTesting.tintLayerBackgroundColor?.alpha ?? 0, 0)

        row.configure(with: makeSummary(color: nil, isActive: false), theme: theme, animated: false)
        XCTAssertEqual(row.debugSnapshotForTesting.tintLayerBackgroundColor?.alpha ?? -1, 0, accuracy: 0.001)
    }

    func test_colored_inactive_working_row_shimmer_preserves_worklane_hue_and_brightens_on_dark_sidebar() throws {
        let row = makeRow()
        let theme = darkTheme(foreground: "#F0F3F6")

        row.configure(
            with: makeSummary(color: .blue, isActive: false, isWorking: true),
            theme: theme,
            animated: false
        )

        let baseColor = WorklaneColor.blue.tint(alpha: 1)
        let base = try XCTUnwrap(hsbComponents(baseColor))
        let shimmerColor = row.debugSnapshotForTesting.shimmerColor
        let shimmer = try XCTUnwrap(hsbComponents(shimmerColor))

        XCTAssertEqual(shimmer.hue, base.hue, accuracy: 0.02)
        // Measured as luminance, not HSB brightness. The neon palette's dark
        // hexes are already at full brightness, so the highlight can only get
        // brighter by heading for white — which necessarily costs saturation.
        // Luminance is both the property that survives that trade and the one
        // the eye actually reads as "the shimmer swept past".
        XCTAssertGreaterThan(
            shimmerColor.srgbClamped.withAlphaComponent(1).perceivedLuminance,
            baseColor.srgbClamped.perceivedLuminance
        )
        XCTAssertLessThan(shimmer.saturation, base.saturation)
    }

    func test_colored_active_working_row_shimmer_preserves_hue_and_uses_darker_shade() throws {
        let row = makeRow()
        let theme = darkTheme(foreground: "#F0F3F6")

        row.configure(
            with: makeSummary(color: .purple, isActive: true, isWorking: true),
            theme: theme,
            animated: false
        )

        let base = try XCTUnwrap(hsbComponents(WorklaneColor.purple.tint(alpha: 1)))
        let shimmer = try XCTUnwrap(hsbComponents(row.debugSnapshotForTesting.shimmerColor))

        XCTAssertEqual(shimmer.hue, base.hue, accuracy: 0.02)
        XCTAssertGreaterThanOrEqual(shimmer.saturation, base.saturation)
        XCTAssertLessThan(shimmer.brightness, base.brightness)
    }

    func test_colored_worklane_status_shimmer_keeps_semantic_hue() throws {
        let row = makeRow()
        let theme = darkTheme(foreground: "#F0F3F6")

        row.configure(
            with: makeSummary(
                color: .pink,
                statusText: "Running",
                attentionState: .running,
                taskProgress: PaneAgentTaskProgress(doneCount: 2, totalCount: 5),
                isWorking: true
            ),
            theme: theme,
            animated: false
        )

        let base = try XCTUnwrap(hsbComponents(WorklaneColor.pink.tint(alpha: 1)))
        let expected = try XCTUnwrap(hsbComponents(statusShimmerBaseColor(theme)))
        let shimmer = try XCTUnwrap(hsbComponents(row.debugSnapshotForTesting.statusShimmerColor))

        XCTAssertNotEqual(shimmer.hue, base.hue, accuracy: 0.02)
        XCTAssertEqual(shimmer.hue, expected.hue, accuracy: 0.02)
        XCTAssertEqual(row.debugSnapshotForTesting.statusTextColor.srgbClamped, theme.statusRunning.srgbClamped)
        XCTAssertEqual(row.debugSnapshotForTesting.statusProgressColor.srgbClamped, theme.statusRunning.srgbClamped)
    }

    func test_compacting_status_uses_running_status_color() throws {
        let row = makeRow()
        let theme = darkTheme(foreground: "#F0F3F6")

        row.configure(
            with: makeSummary(
                color: nil,
                statusText: "Compacting",
                attentionState: .running,
                isWorking: true
            ),
            theme: theme,
            animated: false
        )

        XCTAssertEqual(row.debugSnapshotForTesting.statusTextColor.srgbClamped, theme.statusRunning.srgbClamped)
    }

    func test_colored_worklane_working_pane_title_stays_neutral_and_the_mark_carries_the_state() throws {
        let row = makeRow(width: 320, height: 110)
        let theme = darkTheme(foreground: "#F0F3F6")

        row.configure(
            with: makeSummary(color: .pink, paneRows: [makePaneRow(isFocused: true)], isWorking: true),
            theme: theme,
            animated: false
        )

        let palette = SidebarWorklaneRowStyleResolver.paneCardPalette(
            worklaneColor: .pink,
            isActive: false,
            isHovered: false,
            isPaneRowHovered: false,
            theme: theme
        )
        let snapshot = row.debugSnapshotForTesting
        assertColorsEqual(try XCTUnwrap(snapshot.firstPanePrimaryTextColor), palette.paneTitle)
        XCTAssertEqual(row.debugAccessForTesting.panePrimaryRows.first?.isShimmeringForTesting, false)
        XCTAssertEqual(row.debugAccessForTesting.paneRowButtons.first?.statusMarkForTesting, .working)
    }

    func test_pane_title_color_does_not_change_with_focus() throws {
        let focusedRow = makeRow(width: 320, height: 110)
        let unfocusedRow = makeRow(width: 320, height: 110)
        let theme = darkTheme(foreground: "#F0F3F6")

        focusedRow.configure(
            with: makeSummary(color: .pink, paneRows: [makePaneRow(isFocused: true)], isWorking: true),
            theme: theme,
            animated: false
        )
        unfocusedRow.configure(
            with: makeSummary(color: .pink, paneRows: [makePaneRow(isFocused: false)], isWorking: true),
            theme: theme,
            animated: false
        )

        assertColorsEqual(
            try XCTUnwrap(focusedRow.debugSnapshotForTesting.firstPanePrimaryTextColor),
            try XCTUnwrap(unfocusedRow.debugSnapshotForTesting.firstPanePrimaryTextColor)
        )
    }

    // MARK: - Vivid selected-row per-worklane color

    func test_subtle_selected_chrome_with_lane_color_is_identity_dark() {
        assertSubtleSelectedChromeIsIdentity(theme: makeTheme(dark: true, emphasis: .subtle))
    }

    func test_subtle_selected_chrome_with_lane_color_is_identity_light() {
        assertSubtleSelectedChromeIsIdentity(theme: makeTheme(dark: false, emphasis: .subtle))
    }

    func test_vivid_selected_chrome_without_color_is_identity() {
        let theme = makeTheme(dark: true, emphasis: .vivid)
        let bg = NSColor(srgbRed: 0.2, green: 0.3, blue: 0.4, alpha: 0.9)
        let text = NSColor.white

        let chrome = SidebarWorklaneRowStyleResolver.selectedRowChrome(
            worklaneColor: nil,
            activeBackground: bg,
            activeText: text,
            theme: theme
        )

        assertColorsEqual(chrome.background, bg)
        assertColorsEqual(chrome.text, text.srgbClamped)
    }

    func test_vivid_selected_chrome_with_lane_color_is_lane_tinted_dark() throws {
        try assertVividLaneChrome(theme: makeTheme(dark: true, emphasis: .vivid), color: .blue)
    }

    func test_vivid_selected_chrome_with_lane_color_is_lane_tinted_light() throws {
        try assertVividLaneChrome(theme: makeTheme(dark: false, emphasis: .vivid), color: .pink)
    }

    func test_vivid_selected_chrome_lane_fill_is_clearly_separated_from_idle() {
        let theme = makeTheme(dark: true, emphasis: .vivid)
        let chrome = SidebarWorklaneRowStyleResolver.selectedRowChrome(
            worklaneColor: .green,
            activeBackground: theme.sidebarButtonActiveBackground,
            activeText: theme.sidebarButtonActiveText,
            theme: theme
        )
        let surface = theme.sidebarBackground.composited(over: theme.windowBackground)
        let selected = chrome.background.composited(over: surface)
        let idle = theme.sidebarButtonInactiveBackground.composited(over: surface)

        XCTAssertGreaterThan(srgbDistance(selected, idle), 0.12)
    }

    func test_vivid_selected_chrome_text_stays_legible_on_lane_fill() throws {
        for color in WorklaneColor.allCases {
            for dark in [true, false] {
                let theme = makeTheme(dark: dark, emphasis: .vivid)
                let chrome = SidebarWorklaneRowStyleResolver.selectedRowChrome(
                    worklaneColor: color,
                    activeBackground: theme.sidebarButtonActiveBackground,
                    activeText: theme.sidebarButtonActiveText,
                    theme: theme
                )
                let surface = theme.sidebarBackground.composited(over: theme.windowBackground)
                let fill = chrome.background.composited(over: surface)
                XCTAssertGreaterThanOrEqual(
                    chrome.text.contrastRatio(against: fill),
                    4.5,
                    "Lane \(color.rawValue) (dark=\(dark)) selected text must clear WCAG AA on its fill"
                )
            }
        }
    }

    func test_vivid_active_lane_row_background_is_lane_tinted_and_differs_from_idle() throws {
        let theme = makeTheme(dark: true, emphasis: .vivid)
        let activeRow = makeRow()
        activeRow.configure(with: makeSummary(color: .blue, isActive: true), theme: theme, animated: false)
        let idleRow = makeRow()
        idleRow.configure(with: makeSummary(color: .blue, isActive: false), theme: theme, animated: false)

        let activeBackground = try XCTUnwrap(activeRow.debugSnapshotForTesting.backgroundColor)
        let idleBackground = try XCTUnwrap(idleRow.debugSnapshotForTesting.backgroundColor)

        let laneHue = try XCTUnwrap(hsbComponents(WorklaneColor.blue.tint(alpha: 1))).hue
        let activeHue = try XCTUnwrap(hsbComponents(activeBackground)).hue
        XCTAssertEqual(activeHue, laneHue, accuracy: 0.06)
        XCTAssertGreaterThan(srgbDistance(activeBackground, idleBackground), 0.1)
    }

    // MARK: - Worklane group border

    func test_group_border_is_lane_colored_at_the_mockup_weight() throws {
        let theme = makeTheme(dark: true, emphasis: .subtle)
        let border = SidebarWorklaneRowStyleResolver.groupBorder(
            worklaneColor: .cyan,
            isActive: false,
            isHovered: false,
            isPaneRowHovered: false,
            activeBorder: theme.sidebarButtonActiveBorder,
            inactiveBorder: theme.sidebarButtonInactiveBorder,
            theme: theme
        )

        let laneHue = try XCTUnwrap(hsbComponents(WorklaneColor.cyan.tint(alpha: 1))).hue
        XCTAssertEqual(try XCTUnwrap(hsbComponents(border.color)).hue, laneHue, accuracy: 0.02)
        XCTAssertEqual(border.width, 1.5, accuracy: 0.001)
    }

    func test_group_border_gains_opacity_as_the_lane_activates() {
        let theme = makeTheme(dark: true, emphasis: .subtle)
        func border(isActive: Bool, isHovered: Bool) -> SidebarWorklaneRowStyleResolver.GroupBorder {
            SidebarWorklaneRowStyleResolver.groupBorder(
                worklaneColor: .pink,
                isActive: isActive,
                isHovered: isHovered,
                isPaneRowHovered: false,
                activeBorder: theme.sidebarButtonActiveBorder,
                inactiveBorder: theme.sidebarButtonInactiveBorder,
                theme: theme
            )
        }

        let idle = border(isActive: false, isHovered: false)
        let hovered = border(isActive: false, isHovered: true)
        let active = border(isActive: true, isHovered: false)

        XCTAssertLessThan(idle.color.alphaComponent, hovered.color.alphaComponent)
        XCTAssertLessThan(hovered.color.alphaComponent, active.color.alphaComponent)
        XCTAssertEqual(idle.width, hovered.width)
        XCTAssertEqual(active.width, idle.width, "the card keeps one weight; opacity carries the state")
    }

    func test_uncolored_lane_still_gets_a_group_weight_fence_from_the_theme() {
        let theme = makeTheme(dark: true, emphasis: .subtle)
        let border = SidebarWorklaneRowStyleResolver.groupBorder(
            worklaneColor: nil,
            isActive: false,
            isHovered: false,
            isPaneRowHovered: false,
            activeBorder: theme.sidebarButtonActiveBorder,
            inactiveBorder: theme.sidebarButtonInactiveBorder,
            theme: theme
        )

        assertColorsEqual(border.color, theme.sidebarButtonInactiveBorder)
        XCTAssertEqual(border.width, SidebarWorklaneRowStyleResolver.GroupBorderMetrics.idle)
        XCTAssertNil(border.glow)
    }

    func test_group_border_hover_defers_to_a_hovered_pane_row() {
        let theme = makeTheme(dark: true, emphasis: .subtle)
        func border(isPaneRowHovered: Bool) -> SidebarWorklaneRowStyleResolver.GroupBorder {
            SidebarWorklaneRowStyleResolver.groupBorder(
                worklaneColor: .lime,
                isActive: false,
                isHovered: true,
                isPaneRowHovered: isPaneRowHovered,
                activeBorder: theme.sidebarButtonActiveBorder,
                inactiveBorder: theme.sidebarButtonInactiveBorder,
                theme: theme
            )
        }

        XCTAssertLessThan(
            border(isPaneRowHovered: true).color.alphaComponent,
            border(isPaneRowHovered: false).color.alphaComponent
        )
    }

    func test_group_border_runs_hotter_on_light_where_the_hexes_are_deeper() {
        func alpha(dark: Bool) -> CGFloat {
            SidebarWorklaneRowStyleResolver.groupBorder(
                worklaneColor: .indigo,
                isActive: false,
                isHovered: false,
                isPaneRowHovered: false,
                activeBorder: .clear,
                inactiveBorder: .clear,
                theme: makeTheme(dark: dark, emphasis: .subtle)
            ).color.alphaComponent
        }

        XCTAssertGreaterThan(alpha(dark: false), alpha(dark: true))
    }

    // MARK: - Shade-based lane chrome

    func test_group_border_alpha_rises_as_the_shade_darkens_on_dark() {
        let theme = makeTheme(dark: true, emphasis: .subtle)
        func alpha(_ color: WorklaneColor, isActive: Bool = false, isHovered: Bool = false) -> CGFloat {
            SidebarWorklaneRowStyleResolver.groupBorder(
                worklaneColor: color,
                isActive: isActive,
                isHovered: isHovered,
                isPaneRowHovered: false,
                activeBorder: .clear,
                inactiveBorder: .clear,
                theme: theme
            ).color.alphaComponent
        }

        XCTAssertEqual(alpha(.red), 0.55, accuracy: 0.001)
        XCTAssertEqual(alpha(.red, isHovered: true), 0.75, accuracy: 0.001)
        XCTAssertEqual(alpha(.crimson), 0.80, accuracy: 0.001)
        XCTAssertEqual(alpha(.crimson, isHovered: true), 0.90, accuracy: 0.001)
        XCTAssertEqual(alpha(.garnet), 1.0, accuracy: 0.001)
        XCTAssertEqual(alpha(.garnet, isHovered: true), 1.0, accuracy: 0.001)
        for color in [WorklaneColor.red, .crimson, .garnet] {
            XCTAssertEqual(alpha(color, isActive: true), 1.0, accuracy: 0.001, color.rawValue)
        }
        // A retired color keeps the stroke it shipped with.
        XCTAssertEqual(alpha(.emerald), 0.55, accuracy: 0.001)
        XCTAssertEqual(alpha(.emerald, isHovered: true), 0.75, accuracy: 0.001)
    }

    func test_group_border_on_light_does_not_depend_on_the_shade() {
        let theme = makeTheme(dark: false, emphasis: .subtle)
        for color in [WorklaneColor.red, .crimson, .garnet, .teal] {
            let border = SidebarWorklaneRowStyleResolver.groupBorder(
                worklaneColor: color,
                isActive: false,
                isHovered: false,
                isPaneRowHovered: false,
                activeBorder: .clear,
                inactiveBorder: .clear,
                theme: theme
            )
            XCTAssertEqual(border.color.alphaComponent, 0.72, accuracy: 0.001, color.rawValue)
        }
    }

    /// A deep hex carries little light against a near-black sidebar, so its
    /// stroke is drawn heavier. As drawn, every grid lane's idle border must be
    /// at least as visible as the weakest bright lane's.
    func test_every_grid_lanes_idle_border_on_dark_is_as_visible_as_a_bright_lanes() throws {
        let theme = makeTheme(dark: true, emphasis: .subtle)
        let surface = theme.sidebarBackground.composited(over: theme.windowBackground).withAlphaComponent(1)
        func idleContrast(_ color: WorklaneColor) -> CGFloat {
            let border = SidebarWorklaneRowStyleResolver.groupBorder(
                worklaneColor: color,
                isActive: false,
                isHovered: false,
                isPaneRowHovered: false,
                activeBorder: .clear,
                inactiveBorder: .clear,
                theme: theme
            )
            return SidebarWorklaneRowStyleResolver.resolved(border.color, for: theme)
                .composited(over: surface)
                .contrastRatio(against: surface)
        }

        let brightFloor = try XCTUnwrap(
            WorklaneColor.pickerColors.filter { $0.shade == .bright }.map(idleContrast).min()
        )
        for color in WorklaneColor.pickerColors where color.shade != .bright {
            XCTAssertGreaterThanOrEqual(
                idleContrast(color),
                brightFloor,
                "\(color.rawValue)'s idle border is fainter than every bright lane's"
            )
        }
    }

    func test_card_tint_is_stronger_for_darker_shades_on_dark_only() {
        func idleTint(_ color: WorklaneColor, dark: Bool) -> CGFloat {
            SidebarWorklaneRowStyleResolver.tintColor(
                worklaneColor: color,
                isActive: false,
                isHovered: false,
                isPaneRowHovered: false,
                theme: makeTheme(dark: dark, emphasis: .subtle)
            ).alpha
        }

        XCTAssertEqual(idleTint(.red, dark: true), WorklaneColor.Alpha.inactive, accuracy: 0.001)
        XCTAssertEqual(idleTint(.crimson, dark: true), 0.10, accuracy: 0.001)
        XCTAssertEqual(idleTint(.garnet, dark: true), 0.10, accuracy: 0.001)
        XCTAssertEqual(idleTint(.garnet, dark: false), WorklaneColor.Alpha.inactive, accuracy: 0.001)
        XCTAssertEqual(idleTint(.sapphire, dark: true), WorklaneColor.Alpha.inactive, accuracy: 0.001)
    }

    func test_darker_shades_lift_the_lane_label_hue_toward_white_on_dark_only() {
        let dark = makeTheme(dark: true, emphasis: .subtle)
        let light = makeTheme(dark: false, emphasis: .subtle)
        func raw(_ color: WorklaneColor, _ theme: ZenttyTheme) -> NSColor {
            SidebarWorklaneRowStyleResolver.resolved(color.tint(alpha: 1), for: theme)
        }

        assertColorsEqual(SidebarWorklaneRowStyleResolver.laneLabelHue(.red, theme: dark), raw(.red, dark))
        assertColorsEqual(
            SidebarWorklaneRowStyleResolver.laneLabelHue(.crimson, theme: dark),
            raw(.crimson, dark).mixed(towards: .white, amount: 0.25)
        )
        assertColorsEqual(
            SidebarWorklaneRowStyleResolver.laneLabelHue(.garnet, theme: dark),
            raw(.garnet, dark).mixed(towards: .white, amount: 0.40)
        )
        assertColorsEqual(SidebarWorklaneRowStyleResolver.laneLabelHue(.garnet, theme: light), raw(.garnet, light))
        assertColorsEqual(SidebarWorklaneRowStyleResolver.laneLabelHue(.iris, theme: dark), raw(.iris, dark))

        for color in WorklaneColor.pickerColors where color.shade == .deep {
            let title = SidebarWorklaneRowStyleResolver.paneCardPalette(
                worklaneColor: color,
                isActive: false,
                isHovered: false,
                isPaneRowHovered: false,
                theme: dark
            ).laneTitle
            XCTAssertGreaterThan(
                title.perceivedLuminance,
                raw(color, dark).perceivedLuminance,
                "\(color.rawValue)'s lane title must be lighter than its raw deep hue"
            )
        }
    }

    func test_active_lane_glows_on_dark_and_never_on_light() throws {
        func glow(dark: Bool, isActive: Bool) -> NSColor? {
            SidebarWorklaneRowStyleResolver.groupBorder(
                worklaneColor: .purple,
                isActive: isActive,
                isHovered: false,
                isPaneRowHovered: false,
                activeBorder: .clear,
                inactiveBorder: .clear,
                theme: makeTheme(dark: dark, emphasis: .subtle)
            ).glow
        }

        let laneHue = try XCTUnwrap(hsbComponents(WorklaneColor.purple.tint(alpha: 1))).hue
        let darkGlow = try XCTUnwrap(glow(dark: true, isActive: true))
        XCTAssertEqual(try XCTUnwrap(hsbComponents(darkGlow)).hue, laneHue, accuracy: 0.02)
        XCTAssertNil(glow(dark: true, isActive: false))
        XCTAssertNil(glow(dark: false, isActive: true))
    }

    func test_reduced_transparency_drops_the_glow_but_keeps_the_border() throws {
        let theme = ZenttyTheme(
            resolvedTheme: GhosttyResolvedTheme(
                background: NSColor(hexString: "#0A0C10")!,
                foreground: NSColor(hexString: "#F0F3F6")!,
                cursorColor: NSColor(hexString: "#71B7FF")!,
                selectionBackground: nil,
                selectionForeground: nil,
                palette: [:],
                backgroundOpacity: 0.9,
                backgroundBlurRadius: 25
            ),
            reduceTransparency: true
        )
        let border = SidebarWorklaneRowStyleResolver.groupBorder(
            worklaneColor: .green,
            isActive: true,
            isHovered: false,
            isPaneRowHovered: false,
            activeBorder: .clear,
            inactiveBorder: .clear,
            theme: theme
        )

        XCTAssertNil(border.glow)
        XCTAssertGreaterThan(border.color.alphaComponent, 0.9)
    }

    func test_row_paints_the_lane_group_border_and_glow() throws {
        let theme = makeTheme(dark: true, emphasis: .subtle)
        let row = makeRow()
        row.configure(with: makeSummary(color: .cyan, isActive: true), theme: theme, animated: false)

        let snapshot = row.debugSnapshotForTesting
        let laneHue = try XCTUnwrap(hsbComponents(WorklaneColor.cyan.tint(alpha: 1))).hue
        let borderColor = try XCTUnwrap(snapshot.groupBorderColor)
        XCTAssertEqual(try XCTUnwrap(hsbComponents(borderColor)).hue, laneHue, accuracy: 0.02)
        XCTAssertEqual(
            snapshot.groupBorderWidth,
            SidebarWorklaneRowStyleResolver.GroupBorderMetrics.active,
            accuracy: 0.001
        )

        let glow = try XCTUnwrap(snapshot.groupGlowColor)
        XCTAssertEqual(try XCTUnwrap(hsbComponents(glow)).hue, laneHue, accuracy: 0.02)
        XCTAssertGreaterThan(snapshot.groupGlowRadius, 0)
    }

    func test_uncolored_row_paints_a_neutral_fence_without_a_glow() throws {
        let theme = makeTheme(dark: true, emphasis: .subtle)
        let row = makeRow()
        row.configure(with: makeSummary(color: nil, isActive: false), theme: theme, animated: false)

        let snapshot = row.debugSnapshotForTesting
        XCTAssertEqual(
            snapshot.groupBorderWidth,
            SidebarWorklaneRowStyleResolver.GroupBorderMetrics.idle,
            accuracy: 0.001
        )
        XCTAssertNil(snapshot.groupGlowColor)
        XCTAssertGreaterThan(try XCTUnwrap(snapshot.groupBorderColor).alphaComponent, 0)
    }

    // MARK: - Lane header tie-in

    func test_pane_card_lane_title_carries_the_lane_hue_and_clears_aa() throws {
        for color in WorklaneColor.allCases {
            for dark in [true, false] {
                let theme = makeTheme(dark: dark, emphasis: .subtle)
                let surface = SidebarWorklaneRowStyleResolver.paneCardSurface(
                    worklaneColor: color,
                    isActive: false,
                    isHovered: false,
                    isPaneRowHovered: false,
                    theme: theme
                )
                let title = SidebarWorklaneRowStyleResolver.paneCardPalette(
                    worklaneColor: color,
                    isActive: false,
                    isHovered: false,
                    isPaneRowHovered: false,
                    theme: theme
                ).laneTitle
                let laneHue = SidebarWorklaneRowStyleResolver.resolved(color.tint(alpha: 1), for: theme)

                XCTAssertGreaterThanOrEqual(
                    title.contrastRatio(against: surface),
                    4.5,
                    "Lane \(color.rawValue) (dark=\(dark)) title must clear WCAG AA on its card"
                )
                XCTAssertEqual(
                    try XCTUnwrap(hsbComponents(title)).hue,
                    try XCTUnwrap(hsbComponents(laneHue)).hue,
                    accuracy: 0.03,
                    "Lane \(color.rawValue) (dark=\(dark)) title must keep the lane hue"
                )
            }
        }
    }

    func test_pane_card_text_greys_clear_aa_on_the_tinted_card() {
        for color in [WorklaneColor?.none] + WorklaneColor.allCases.map(Optional.some) {
            for dark in [true, false] {
                for isActive in [false, true] {
                    let theme = makeTheme(dark: dark, emphasis: .subtle)
                    let surface = SidebarWorklaneRowStyleResolver.paneCardSurface(
                        worklaneColor: color,
                        isActive: isActive,
                        isHovered: false,
                        isPaneRowHovered: false,
                        theme: theme
                    )
                    let palette = SidebarWorklaneRowStyleResolver.paneCardPalette(
                        worklaneColor: color,
                        isActive: isActive,
                        isHovered: false,
                        isPaneRowHovered: false,
                        theme: theme
                    )
                    let texts: [(String, NSColor)] = [
                        ("paneTitle", palette.paneTitle),
                        ("idlePaneTitle", palette.idlePaneTitle),
                        ("activity", palette.activity),
                        ("userPrompt", palette.userPrompt),
                        ("time", palette.time),
                        ("needsYouTime", palette.needsYouTime),
                        ("paneCount", palette.paneCount),
                        ("collapsedSummary", palette.collapsedSummary),
                    ]
                    for (name, text) in texts {
                        XCTAssertGreaterThanOrEqual(
                            text.contrastRatio(against: surface),
                            4.5,
                            "\(name) on lane \(color?.rawValue ?? "none") (dark=\(dark), active=\(isActive))"
                        )
                    }
                }
            }
        }
    }

    func test_pane_card_greys_step_down_from_title_to_activity() {
        let theme = makeTheme(dark: true, emphasis: .subtle)
        let palette = SidebarWorklaneRowStyleResolver.paneCardPalette(
            worklaneColor: .teal,
            isActive: false,
            isHovered: false,
            isPaneRowHovered: false,
            theme: theme
        )

        XCTAssertGreaterThan(palette.paneTitle.perceivedLuminance, palette.userPrompt.perceivedLuminance)
        XCTAssertGreaterThan(palette.userPrompt.perceivedLuminance, palette.activity.perceivedLuminance)
    }

    func test_focused_pane_fill_is_a_faint_white_under_subtle_emphasis() {
        let theme = makeTheme(dark: true, emphasis: .subtle)
        let palette = SidebarWorklaneRowStyleResolver.paneCardPalette(
            worklaneColor: .teal,
            isActive: true,
            isHovered: false,
            isPaneRowHovered: false,
            theme: theme
        )

        XCTAssertEqual(
            palette.focusedPaneBackground.alphaComponent,
            SidebarWorklaneRowStyleResolver.PaneCardMetrics.focusedPaneBackgroundAlpha,
            accuracy: 0.001
        )
    }

    func test_idle_lane_header_title_picks_up_the_lane_hue_and_stays_legible() throws {
        for color in WorklaneColor.allCases {
            for dark in [true, false] {
                let theme = makeTheme(dark: dark, emphasis: .subtle)
                let surface = theme.sidebarBackground.composited(over: theme.windowBackground)
                let tinted = SidebarWorklaneRowStyleResolver.topLabelTextColor(
                    worklaneColor: color,
                    isActive: false,
                    activeTextColor: theme.sidebarButtonActiveText,
                    theme: theme
                )

                XCTAssertGreaterThanOrEqual(
                    tinted.contrastRatio(against: surface),
                    4.5,
                    "Lane \(color.rawValue) (dark=\(dark)) header title must clear WCAG AA"
                )
                XCTAssertGreaterThan(
                    tinted.srgbDistance(to: theme.tertiaryText),
                    0.05,
                    "Lane \(color.rawValue) (dark=\(dark)) header title must read as lane-tinted"
                )
            }
        }
    }

    func test_uncolored_and_active_lane_headers_keep_the_theme_title_colors() {
        let theme = makeTheme(dark: true, emphasis: .subtle)

        assertColorsEqual(
            SidebarWorklaneRowStyleResolver.topLabelTextColor(
                worklaneColor: nil,
                isActive: false,
                activeTextColor: theme.sidebarButtonActiveText,
                theme: theme
            ),
            theme.tertiaryText
        )
        // An active card already sits on a lane-tinted fill; tinting its title
        // as well would be the same signal three times over.
        assertColorsEqual(
            SidebarWorklaneRowStyleResolver.topLabelTextColor(
                worklaneColor: .red,
                isActive: true,
                activeTextColor: theme.sidebarButtonActiveText,
                theme: theme
            ),
            theme.sidebarButtonActiveText.withAlphaComponent(0.66)
        )
    }

    func test_pane_card_row_paints_the_palette_lane_title() {
        let theme = makeTheme(dark: true, emphasis: .subtle)
        let row = makeRow(width: 280, height: 110)
        row.configure(
            with: makeSummary(
                color: .teal,
                topLabel: "peter@m1-pro-peter:~",
                paneRows: [makePaneRow(isFocused: true)]
            ),
            theme: theme,
            animated: false
        )

        let expected = SidebarWorklaneRowStyleResolver.paneCardPalette(
            worklaneColor: .teal,
            isActive: false,
            isHovered: false,
            isPaneRowHovered: false,
            theme: theme
        ).laneTitle
        assertColorsEqual(row.debugSnapshotForTesting.topLabelColor, expected)
    }

    private func assertSubtleSelectedChromeIsIdentity(theme: ZenttyTheme) {
        let bg = NSColor(srgbRed: 0.11, green: 0.22, blue: 0.33, alpha: 0.88)
        let text = NSColor(srgbRed: 0.95, green: 0.96, blue: 0.97, alpha: 1)

        let chrome = SidebarWorklaneRowStyleResolver.selectedRowChrome(
            worklaneColor: .red,
            activeBackground: bg,
            activeText: text,
            theme: theme
        )

        assertColorsEqual(chrome.background, bg)
        assertColorsEqual(chrome.text, text.srgbClamped)
    }

    private func assertVividLaneChrome(theme: ZenttyTheme, color: WorklaneColor) throws {
        let chrome = SidebarWorklaneRowStyleResolver.selectedRowChrome(
            worklaneColor: color,
            activeBackground: theme.sidebarButtonActiveBackground,
            activeText: theme.sidebarButtonActiveText,
            theme: theme
        )

        let laneHue = try XCTUnwrap(hsbComponents(color.tint(alpha: 1))).hue
        let fillHue = try XCTUnwrap(hsbComponents(chrome.background)).hue
        XCTAssertEqual(fillHue, laneHue, accuracy: 0.06)

        // Fill reads as a real, near-opaque tint (not the low-alpha wash).
        XCTAssertGreaterThan(chrome.background.alphaComponent, 0.9)
    }

    private func makeTheme(
        dark: Bool,
        emphasis: AppConfig.Appearance.SidebarSelectionEmphasis
    ) -> ZenttyTheme {
        ZenttyTheme(
            resolvedTheme: GhosttyResolvedTheme(
                background: NSColor(hexString: dark ? "#0A0C10" : "#FBFBFD")!,
                foreground: NSColor(hexString: dark ? "#F0F3F6" : "#1A1C1F")!,
                cursorColor: NSColor(hexString: dark ? "#71B7FF" : "#3366CC")!,
                selectionBackground: nil,
                selectionForeground: nil,
                palette: [:],
                backgroundOpacity: dark ? 0.9 : 1.0,
                backgroundBlurRadius: 25
            ),
            reduceTransparency: false,
            sidebarSelectionEmphasis: emphasis
        )
    }

    private func srgbDistance(_ lhs: NSColor, _ rhs: NSColor) -> CGFloat {
        let a = lhs.srgbClamped
        let b = rhs.srgbClamped
        let dr = a.redComponent - b.redComponent
        let dg = a.greenComponent - b.greenComponent
        let db = a.blueComponent - b.blueComponent
        return (dr * dr + dg * dg + db * db).squareRoot()
    }

    private func assertColorsEqual(
        _ lhs: NSColor,
        _ rhs: NSColor,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let a = lhs.srgbClamped
        let b = rhs.srgbClamped
        XCTAssertEqual(a.redComponent, b.redComponent, accuracy: 0.001, file: file, line: line)
        XCTAssertEqual(a.greenComponent, b.greenComponent, accuracy: 0.001, file: file, line: line)
        XCTAssertEqual(a.blueComponent, b.blueComponent, accuracy: 0.001, file: file, line: line)
        XCTAssertEqual(a.alphaComponent, b.alphaComponent, accuracy: 0.001, file: file, line: line)
    }

    private func makeRow(width: CGFloat = 280, height: CGFloat = 72) -> SidebarWorklaneRowButton {
        let row = SidebarWorklaneRowButton(
            worklaneID: WorklaneID("worklane-main"),
            reducedMotionProvider: { false }
        )
        row.frame = NSRect(x: 0, y: 0, width: width, height: height)
        row.widthAnchor.constraint(equalToConstant: width).isActive = true
        return row
    }

    private func makeSummary(
        color: WorklaneColor?,
        isActive: Bool = false,
        topLabel: String? = nil,
        statusText: String? = nil,
        paneRows: [WorklaneSidebarPaneRow] = [],
        attentionState: WorklaneAttentionState? = nil,
        taskProgress: PaneAgentTaskProgress? = nil,
        isWorking: Bool = false
    ) -> WorklaneSidebarSummary {
        WorklaneSidebarSummary(
            worklaneID: WorklaneID("worklane-main"),
            badgeText: "1",
            topLabel: topLabel,
            primaryText: "project",
            statusText: statusText,
            paneRows: paneRows,
            attentionState: attentionState,
            taskProgress: taskProgress,
            isWorking: isWorking,
            isActive: isActive,
            color: color
        )
    }

    private func makePaneRow(isFocused: Bool) -> WorklaneSidebarPaneRow {
        WorklaneSidebarPaneRow(
            paneID: PaneID("pane-agent"),
            primaryText: "Claude Code",
            trailingText: "main",
            detailText: ".../zentty",
            statusText: "Running",
            attentionState: .running,
            isFocused: isFocused,
            isWorking: true
        )
    }

    private func darkTheme(foreground: String) -> ZenttyTheme {
        ZenttyTheme(
            resolvedTheme: GhosttyResolvedTheme(
                background: NSColor(hexString: "#0A0C10")!,
                foreground: NSColor(hexString: foreground)!,
                cursorColor: NSColor(hexString: "#71B7FF")!,
                selectionBackground: nil,
                selectionForeground: nil,
                palette: [:],
                backgroundOpacity: 0.9,
                backgroundBlurRadius: 25
            )
        )
    }

    private func hsbComponents(_ color: NSColor) -> (
        hue: CGFloat,
        saturation: CGFloat,
        brightness: CGFloat,
        alpha: CGFloat
    )? {
        guard let converted = color.usingColorSpace(.deviceRGB) else {
            return nil
        }

        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        var alpha: CGFloat = 0
        converted.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        return (hue, saturation, brightness, alpha)
    }

    private func statusShimmerBaseColor(_ theme: ZenttyTheme) -> NSColor {
        theme.statusRunning.adjustedHSB(
            saturationBy: 0.18,
            brightnessBy: 0.10
        )
    }
}
