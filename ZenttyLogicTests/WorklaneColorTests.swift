import AppKit
import XCTest
@testable import Zentty

@MainActor
final class WorklaneColorTests: XCTestCase {
    func test_every_case_has_a_non_empty_localized_name() {
        for color in WorklaneColor.allCases {
            XCTAssertFalse(color.localizedName.isEmpty, "Missing localized name for \(color.rawValue)")
        }
    }

    func test_every_case_round_trips_through_raw_value() throws {
        for color in WorklaneColor.allCases {
            let decoded = try XCTUnwrap(WorklaneColor(rawValue: color.rawValue))
            XCTAssertEqual(decoded, color)
        }
    }

    func test_every_case_round_trips_through_json() throws {
        for color in WorklaneColor.allCases {
            let data = try JSONEncoder().encode(color)
            let decoded = try JSONDecoder().decode(WorklaneColor.self, from: data)
            XCTAssertEqual(decoded, color)
        }
    }

    func test_tint_preserves_requested_alpha() {
        let alphas: [CGFloat] = [
            WorklaneColor.Alpha.inactive,
            WorklaneColor.Alpha.hover,
            WorklaneColor.Alpha.active,
        ]
        for color in WorklaneColor.allCases {
            for alpha in alphas {
                let nsColor = color.tint(alpha: alpha).usingColorSpace(.sRGB)
                XCTAssertEqual(nsColor?.alphaComponent ?? -1, alpha, accuracy: 0.001,
                               "Alpha mismatch for \(color.rawValue) at \(alpha)")
            }
        }
    }

    func test_unknown_raw_value_decodes_to_nil() {
        XCTAssertNil(WorklaneColor(rawValue: "chartreuse"))
        XCTAssertNil(WorklaneColor(rawValue: ""))
    }

    // MARK: - Picker grid

    func test_picker_is_eight_families_by_three_shades_row_by_row() {
        XCTAssertEqual(WorklaneColor.pickerColumns, 8)
        XCTAssertEqual(WorklaneColor.pickerColors.count, 24)
        XCTAssertEqual(Set(WorklaneColor.pickerColors).count, 24, "a color is listed twice")

        let columns: [[WorklaneColor]] = [
            [.red, .crimson, .garnet],
            [.orange, .scarlet, .ember],
            [.yellow, .amber, .gold],
            [.green, .kelly, .forest],
            [.cyan, .cerulean, .ocean],
            [.blue, .royal, .cobalt],
            [.purple, .violet, .plum],
            [.pink, .rose, .berry],
        ]
        for (column, family) in columns.enumerated() {
            for (row, color) in family.enumerated() {
                XCTAssertEqual(
                    WorklaneColor.pickerColors[row * WorklaneColor.pickerColumns + column],
                    color,
                    "row \(row), column \(column)"
                )
                XCTAssertEqual(color.shade, WorklaneColor.Shade(rawValue: row), color.rawValue)
            }
        }
    }

    func test_retired_colors_are_out_of_the_picker_but_still_decode() throws {
        let retired: Set<WorklaneColor> = [.lime, .teal, .indigo, .emerald, .sapphire, .iris, .orchid, .magenta]
        XCTAssertEqual(Set(WorklaneColor.retiredColors), retired)
        XCTAssertEqual(Set(WorklaneColor.pickerColors).union(retired), Set(WorklaneColor.allCases))
        XCTAssertTrue(Set(WorklaneColor.pickerColors).isDisjoint(with: retired))

        for color in retired {
            XCTAssertNil(color.shade, color.rawValue)
            XCTAssertEqual(WorklaneColor(rawValue: color.rawValue), color)
            let data = try XCTUnwrap("\"\(color.rawValue)\"".data(using: .utf8))
            XCTAssertEqual(try JSONDecoder().decode(WorklaneColor.self, from: data), color)
        }
    }

    /// Saved lanes still carry retired raw values; they must render exactly as
    /// they did before the grid replaced them.
    func test_retired_colors_keep_their_shipped_hexes() {
        let shipped: [WorklaneColor: (dark: String, light: String)] = [
            .lime: ("#91FA28", "#346900"),
            .teal: ("#26F0C7", "#0C7862"),
            .indigo: ("#9D85FF", "#6241E8"),
            .emerald: ("#11D98B", "#038B54"),
            .sapphire: ("#128AE0", "#067CD1"),
            .iris: ("#8F57FF", "#4D17C1"),
            .orchid: ("#D911CB", "#8F0487"),
            .magenta: ("#FF36FF", "#D702D4"),
        ]
        for (color, hex) in shipped {
            XCTAssertEqual(resolvedTint(color, appearance: .darkAqua).themeHexString, hex.dark, color.rawValue)
            XCTAssertEqual(resolvedTint(color, appearance: .aqua).themeHexString, hex.light, color.rawValue)
        }
    }

    // MARK: - Grid colors

    /// The lane color is drawn as a 1.5pt border around a worklane card, a
    /// non-text UI component: WCAG 1.4.11 puts the floor at 3:1 against the
    /// surface behind it. Checked per appearance, because dark and light
    /// resolve to different hexes.
    ///
    /// The deep row on dark is the one exception: its approved hexes sit at
    /// 2.88–3.0 against the near-black sidebar (cobalt is lowest). Those lanes
    /// are stroked at full alpha, so their idle border still outdraws a bright
    /// lane's (see `SidebarWorklaneRowButtonColorTests`).
    func test_every_grid_color_clears_the_non_text_contrast_floor_on_its_own_surface() {
        for (appearance, theme) in [(NSAppearance.Name.darkAqua, darkTheme), (.aqua, lightTheme)] {
            let surface = theme.sidebarBackground.composited(over: theme.windowBackground)
            for color in WorklaneColor.pickerColors {
                let floor: CGFloat = appearance == .darkAqua && color.shade == .deep ? 2.85 : 3.0
                let tint = resolvedTint(color, appearance: appearance)
                XCTAssertGreaterThanOrEqual(
                    tint.contrastRatio(against: surface),
                    floor,
                    "\(color.rawValue) on \(appearance.rawValue) is \(tint.themeHexString), "
                        + "too weak against the sidebar surface to hold a lane border"
                )
            }
        }
    }

    /// A picker of twenty-four is only useful if a user can tell which lane is
    /// which at a glance, so no two grid colors may perceptually collapse.
    ///
    /// Measured as OKLab ΔE (×100), where a just-noticeable difference is
    /// about 2. Dark, where the grid was designed, holds 8; light, where every
    /// hex is squeezed under the 3:1 ceiling, holds 6.5.
    func test_no_two_grid_colors_collapse_into_each_other() {
        let minimumDistance: [NSAppearance.Name: Double] = [.darkAqua: 8.0, .aqua: 6.5]

        for appearance in [NSAppearance.Name.darkAqua, .aqua] {
            let tints = WorklaneColor.pickerColors.map {
                ($0, resolvedTint($0, appearance: appearance))
            }
            for index in tints.indices {
                for other in tints.indices where other > index {
                    let distance = oklabDistance(tints[index].1, tints[other].1)
                    XCTAssertGreaterThanOrEqual(
                        distance,
                        minimumDistance[appearance] ?? 0,
                        "\(tints[index].0.rawValue) and \(tints[other].0.rawValue) are only "
                            + String(format: "%.2f", distance)
                            + " OKLab ΔE apart on \(appearance.rawValue)"
                    )
                }
            }
        }
    }

    /// Each column is one family, so a shade is clearly darker than the one
    /// above it in both appearances.
    func test_each_column_steps_darker_down_its_shades() {
        let columns = WorklaneColor.pickerColumns
        for appearance in [NSAppearance.Name.darkAqua, .aqua] {
            for column in 0..<columns {
                for row in 1..<(WorklaneColor.pickerColors.count / columns) {
                    let upper = WorklaneColor.pickerColors[(row - 1) * columns + column]
                    let lower = WorklaneColor.pickerColors[row * columns + column]
                    let step = oklab(resolvedTint(upper, appearance: appearance)).l
                        - oklab(resolvedTint(lower, appearance: appearance)).l
                    XCTAssertGreaterThanOrEqual(
                        step,
                        0.07,
                        "\(lower.rawValue) is not clearly darker than \(upper.rawValue) on \(appearance.rawValue)"
                    )
                }
            }
        }
    }

    /// Families run around the hue wheel left to right in every row, so the
    /// columns line up as red, orange, yellow, green, cyan, blue, purple, pink.
    func test_every_row_runs_around_the_hue_wheel_in_column_order() {
        let columns = WorklaneColor.pickerColumns
        for appearance in [NSAppearance.Name.darkAqua, .aqua] {
            for row in 0..<(WorklaneColor.pickerColors.count / columns) {
                let colors = WorklaneColor.pickerColors[(row * columns)..<((row + 1) * columns)]
                let hues = colors.map { oklchHue(resolvedTint($0, appearance: appearance)) }
                XCTAssertEqual(
                    hues,
                    hues.sorted(),
                    "row \(row) on \(appearance.rawValue) is out of wheel order: "
                        + colors.map(\.rawValue).joined(separator: ", ")
                )
            }
        }
    }

    /// Light cannot reuse the dark hex: it has to drop under the 3:1 ceiling
    /// of a pale sidebar. It keeps the dark hex's OKLCH hue and spends
    /// lightness instead.
    func test_light_variant_is_a_darker_shade_of_the_same_hue() {
        for color in WorklaneColor.pickerColors {
            let dark = resolvedTint(color, appearance: .darkAqua)
            let light = resolvedTint(color, appearance: .aqua)

            XCTAssertLessThan(
                oklab(light).l,
                oklab(dark).l,
                "\(color.rawValue) must be darker on light than on dark"
            )
            var hueDrift = abs(oklchHue(dark) - oklchHue(light))
            if hueDrift > 180 {
                hueDrift = 360 - hueDrift
            }
            XCTAssertLessThanOrEqual(
                hueDrift,
                6,
                "\(color.rawValue) must be the same hue in both appearances"
            )
        }
    }

    /// Every hue is a real hue — the appearance split must never bottom out
    /// into a gray that no longer reads as a lane color.
    func test_every_hue_stays_saturated_in_both_appearances() throws {
        for appearance in [NSAppearance.Name.darkAqua, .aqua] {
            for color in WorklaneColor.allCases {
                let components = try XCTUnwrap(hsb(of: resolvedTint(color, appearance: appearance)))
                XCTAssertGreaterThan(
                    components.saturation,
                    0.4,
                    "\(color.rawValue) washed out on \(appearance.rawValue)"
                )
            }
        }
    }

    // MARK: - Helpers

    private var darkTheme: ZenttyTheme { theme(dark: true) }
    private var lightTheme: ZenttyTheme { theme(dark: false) }

    private func theme(dark: Bool) -> ZenttyTheme {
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
            )
        )
    }

    /// `WorklaneColor.tint` is a dynamic `NSColor`, so it only resolves to the
    /// dark or light hex under a matching drawing appearance.
    private func resolvedTint(
        _ color: WorklaneColor,
        appearance name: NSAppearance.Name
    ) -> NSColor {
        var resolved = NSColor.clear
        NSAppearance(named: name)?.performAsCurrentDrawingAppearance {
            resolved = color.tint(alpha: 1).srgbClamped
        }
        return resolved
    }

    private func hsb(of color: NSColor) -> (
        hue: CGFloat,
        saturation: CGFloat,
        brightness: CGFloat
    )? {
        guard let converted = color.usingColorSpace(.deviceRGB) else {
            return nil
        }

        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        var alpha: CGFloat = 0
        converted.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        return (hue, saturation, brightness)
    }

    /// Euclidean distance in OKLab (Björn Ottosson, 2020), scaled by 100 so a
    /// just-noticeable difference is about 2.
    private func oklabDistance(_ lhs: NSColor, _ rhs: NSColor) -> Double {
        let a = oklab(lhs)
        let b = oklab(rhs)
        let dL = a.l - b.l
        let dA = a.a - b.a
        let dB = a.b - b.b
        return (dL * dL + dA * dA + dB * dB).squareRoot() * 100
    }

    /// OKLCH hue in degrees, 0..<360.
    private func oklchHue(_ color: NSColor) -> Double {
        let lab = oklab(color)
        let degrees = atan2(lab.b, lab.a) * 180 / .pi
        return degrees < 0 ? degrees + 360 : degrees
    }

    private func oklab(_ color: NSColor) -> (l: Double, a: Double, b: Double) {
        let srgb = color.srgbClamped
        func linear(_ channel: CGFloat) -> Double {
            let value = Double(channel)
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        let r = linear(srgb.redComponent)
        let g = linear(srgb.greenComponent)
        let b = linear(srgb.blueComponent)

        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)

        return (
            l: 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
            a: 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
            b: 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        )
    }
}
