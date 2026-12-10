import AppKit
import Foundation

enum WorklaneColor: String, CaseIterable, Codable, Sendable {
    case red
    case orange
    case amber
    case yellow
    case lime
    case green
    case teal
    case cyan
    case blue
    case indigo
    case purple
    case pink
    case crimson
    case scarlet
    case kelly
    case emerald
    case cerulean
    case sapphire
    case royal
    case iris
    case violet
    case orchid
    case magenta
    case rose
    case garnet
    case ember
    case gold
    case forest
    case ocean
    case cobalt
    case plum
    case berry

    /// Lightness row in the picker grid.
    enum Shade: Int, CaseIterable, Sendable {
        case bright
        case mid
        case deep
    }

    /// One alpha per lane state.
    struct StateAlphas: Equatable, Sendable {
        let idle: CGFloat
        let hovered: CGFloat
        let active: CGFloat
    }

    enum Alpha {
        static let inactive: CGFloat = 0.06
        static let hover: CGFloat = 0.09
        static let active: CGFloat = 0.10
        static let paneRowHover: CGFloat = 0.14
        static let paneRowPressed: CGFloat = 0.22
        static let focusedBorder: CGFloat = 0.55
        static let focusedGlow: CGFloat = 0.50

        /// Card wash behind a lane. Mid and deep shades carry less light on a
        /// dark sidebar, so they get a stronger wash there.
        enum CardTint {
            static let standard = StateAlphas(idle: Alpha.inactive, hovered: Alpha.hover, active: Alpha.active)
            static let darkerShadeOnDark = StateAlphas(idle: 0.10, hovered: 0.13, active: 0.14)
        }

        /// Strength of the lane-colored stroke that fences a worklane's card off
        /// from its neighbours in the sidebar.
        ///
        /// On dark the alpha rises as the shade darkens, so a deep lane's idle
        /// stroke is at least as visible as a bright lane's. Light runs hotter
        /// than bright-on-dark: every light hex is deep, so it needs more alpha
        /// to carry the same edge weight.
        enum GroupBorder {
            static let brightDark = StateAlphas(idle: 0.55, hovered: 0.75, active: 1.0)
            static let midDark = StateAlphas(idle: 0.80, hovered: 0.90, active: 1.0)
            static let deepDark = StateAlphas(idle: 1.0, hovered: 1.0, active: 1.0)
            static let light = StateAlphas(idle: 0.72, hovered: 0.88, active: 1.0)
        }

        /// Neon bloom cast by the active lane card. Dark only — on a light
        /// surface a colored bloom reads as smudge, not glow.
        static let groupGlow: CGFloat = 0.55
    }

    /// How much of the lane hue is mixed into the lane header's title text.
    /// Low enough that the label still reads as a label, high enough that the
    /// header is unmistakably the same lane as the border around it.
    static let headerLabelTintAmount: CGFloat = 0.62

    /// Columns in the picker grid: one per hue family.
    static let pickerColumns = 8

    /// Every color a picker offers, row by row: bright, mid, deep. Each
    /// column is one family (red, orange, yellow, green, cyan, blue, purple,
    /// pink). Retired colors are left out.
    static let pickerColors: [WorklaneColor] = [
        .red, .orange, .yellow, .green, .cyan, .blue, .purple, .pink,
        .crimson, .scarlet, .amber, .kelly, .cerulean, .royal, .violet, .rose,
        .garnet, .ember, .gold, .forest, .ocean, .cobalt, .plum, .berry,
    ]

    /// Picker row, or `nil` for a retired color. Retired raw values stay
    /// decodable (saved lanes, `zentty worklane color`) and keep their shipped
    /// hexes and rendering, but no picker offers them.
    var shade: Shade? {
        switch self {
        case .red, .orange, .yellow, .green, .cyan, .blue, .purple, .pink:
            return .bright
        case .crimson, .scarlet, .amber, .kelly, .cerulean, .royal, .violet, .rose:
            return .mid
        case .garnet, .ember, .gold, .forest, .ocean, .cobalt, .plum, .berry:
            return .deep
        case .lime, .teal, .indigo, .emerald, .sapphire, .iris, .orchid, .magenta:
            return nil
        }
    }

    var isRetired: Bool { shade == nil }

    static var retiredColors: [WorklaneColor] { allCases.filter(\.isRetired) }

    func groupBorderAlphas(isDark: Bool) -> StateAlphas {
        guard isDark else { return Alpha.GroupBorder.light }
        switch shade {
        case .mid: return Alpha.GroupBorder.midDark
        case .deep: return Alpha.GroupBorder.deepDark
        case .bright, nil: return Alpha.GroupBorder.brightDark
        }
    }

    func cardTintAlphas(isDark: Bool) -> StateAlphas {
        switch (isDark, shade) {
        case (true, .mid), (true, .deep): return Alpha.CardTint.darkerShadeOnDark
        default: return Alpha.CardTint.standard
        }
    }

    /// How far the hue is lifted toward white before it colors a lane label.
    /// Mid and deep shades sit too close to a dark card to read as text.
    func labelLift(isDark: Bool) -> CGFloat {
        switch (isDark, shade) {
        case (true, .mid): return 0.25
        case (true, .deep): return 0.40
        default: return 0
        }
    }

    var localizedName: String {
        switch self {
        case .red: return NSLocalizedString("Red", comment: "Worklane color")
        case .orange: return NSLocalizedString("Orange", comment: "Worklane color")
        case .amber: return NSLocalizedString("Amber", comment: "Worklane color")
        case .yellow: return NSLocalizedString("Yellow", comment: "Worklane color")
        case .lime: return NSLocalizedString("Lime", comment: "Worklane color")
        case .green: return NSLocalizedString("Green", comment: "Worklane color")
        case .teal: return NSLocalizedString("Teal", comment: "Worklane color")
        case .cyan: return NSLocalizedString("Cyan", comment: "Worklane color")
        case .blue: return NSLocalizedString("Blue", comment: "Worklane color")
        case .indigo: return NSLocalizedString("Indigo", comment: "Worklane color")
        case .purple: return NSLocalizedString("Purple", comment: "Worklane color")
        case .pink: return NSLocalizedString("Pink", comment: "Worklane color")
        case .crimson: return NSLocalizedString("Crimson", comment: "Worklane color")
        case .scarlet: return NSLocalizedString("Scarlet", comment: "Worklane color")
        case .kelly: return NSLocalizedString("Kelly", comment: "Worklane color")
        case .emerald: return NSLocalizedString("Emerald", comment: "Worklane color")
        case .cerulean: return NSLocalizedString("Cerulean", comment: "Worklane color")
        case .sapphire: return NSLocalizedString("Sapphire", comment: "Worklane color")
        case .royal: return NSLocalizedString("Royal", comment: "Worklane color")
        case .iris: return NSLocalizedString("Iris", comment: "Worklane color")
        case .violet: return NSLocalizedString("Violet", comment: "Worklane color")
        case .orchid: return NSLocalizedString("Orchid", comment: "Worklane color")
        case .magenta: return NSLocalizedString("Magenta", comment: "Worklane color")
        case .rose: return NSLocalizedString("Rose", comment: "Worklane color")
        case .garnet: return NSLocalizedString("Garnet", comment: "Worklane color")
        case .ember: return NSLocalizedString("Ember", comment: "Worklane color")
        case .gold: return NSLocalizedString("Gold", comment: "Worklane color")
        case .forest: return NSLocalizedString("Forest", comment: "Worklane color")
        case .ocean: return NSLocalizedString("Ocean", comment: "Worklane color")
        case .cobalt: return NSLocalizedString("Cobalt", comment: "Worklane color")
        case .plum: return NSLocalizedString("Plum", comment: "Worklane color")
        case .berry: return NSLocalizedString("Berry", comment: "Worklane color")
        }
    }

    private struct Hex {
        let dark: UInt32
        let light: UInt32
    }

    /// The picker grid: eight hue families in columns, three shades in rows
    /// (see `pickerColors`). Row one is the bright neon; each row down is a
    /// darker shade of the same family.
    ///
    /// - **dark**: set in OKLCH. Lightness runs 0.70–0.96 (bright), 0.59–0.84
    ///   (mid) and 0.49–0.70 (deep). Family hues: red 22°, orange 50°, yellow
    ///   108° warming to 75° (yellow, amber, gold), green 148°, cyan 215–235°,
    ///   blue 262°, purple 305–310°, pink 350–355°.
    /// - **light**: the same OKLCH hue at the most chroma sRGB allows. The
    ///   bright row sits at about 3.25:1 against the light sidebar and each
    ///   row below is 0.08 OKLab lightness darker. Light gold moves to 80° to
    ///   stay clear of ember.
    ///
    /// Retired colors (`retiredColors`: lime, teal, indigo, emerald, sapphire,
    /// iris, orchid, magenta) keep the hexes they shipped with, so saved lanes
    /// render unchanged.
    ///
    /// `WorklaneColorTests` enforces contrast against each sidebar, at least
    /// 8 OKLab ΔE (×100) between any two grid colors on dark and 6.5 on
    /// light, and rows that step darker down every column.
    private var hex: Hex {
        switch self {
        case .red: return Hex(dark: 0xFF6367, light: 0xF00037)
        case .orange: return Hex(dark: 0xFF9646, light: 0xBB5F00)
        case .yellow: return Hex(dark: 0xFFFA41, light: 0x7F7B00)
        case .green: return Hex(dark: 0x44FF77, light: 0x008B36)
        case .cyan: return Hex(dark: 0x6EE4FF, light: 0x00849B)
        case .blue: return Hex(dark: 0x77A6FE, light: 0x266EFF)
        case .purple: return Hex(dark: 0xD395FF, light: 0xB729FF)
        case .pink: return Hex(dark: 0xFF85C3, light: 0xE40097)
        case .crimson: return Hex(dark: 0xE2243C, light: 0xC7002C)
        case .scarlet: return Hex(dark: 0xEA6A02, light: 0xA14600)
        case .amber: return Hex(dark: 0xFFBE2E, light: 0x7D5900)
        case .kelly: return Hex(dark: 0x15CD55, light: 0x00702A)
        case .cerulean: return Hex(dark: 0x22B5E1, light: 0x006A86)
        case .royal: return Hex(dark: 0x3A74FF, light: 0x0442FF)
        case .violet: return Hex(dark: 0xAE4EFE, light: 0x9400E7)
        case .rose: return Hex(dark: 0xF82597, light: 0xC00071)
        case .garnet: return Hex(dark: 0xB71532, light: 0x9F0026)
        case .ember: return Hex(dark: 0xC05008, light: 0x843000)
        case .gold: return Hex(dark: 0xD28F09, light: 0x624400)
        case .forest: return Hex(dark: 0x079343, light: 0x005624)
        case .ocean: return Hex(dark: 0x0481B3, light: 0x005071)
        case .cobalt: return Hex(dark: 0x264CDA, light: 0x1600E8)
        case .plum: return Hex(dark: 0x8530C8, light: 0x7600BA)
        case .berry: return Hex(dark: 0xBF2374, light: 0x9A0059)
        // Retired: shipped hexes, kept so saved lanes render unchanged.
        case .lime: return Hex(dark: 0x91FA28, light: 0x346900)
        case .teal: return Hex(dark: 0x26F0C7, light: 0x0C7862)
        case .indigo: return Hex(dark: 0x9D85FF, light: 0x6241E8)
        case .emerald: return Hex(dark: 0x11D98B, light: 0x038B54)
        case .sapphire: return Hex(dark: 0x128AE0, light: 0x067CD1)
        case .iris: return Hex(dark: 0x8F57FF, light: 0x4D17C1)
        case .orchid: return Hex(dark: 0xD911CB, light: 0x8F0487)
        case .magenta: return Hex(dark: 0xFF36FF, light: 0xD702D4)
        }
    }

    func tint(alpha: CGFloat) -> NSColor {
        let hex = self.hex
        let rawValue = self.rawValue
        return NSColor(name: NSColor.Name("worklaneColor.\(rawValue)")) { appearance in
            let packed: UInt32
            if appearance.bestMatch(from: [.darkAqua, .vibrantDark, .accessibilityHighContrastDarkAqua, .accessibilityHighContrastVibrantDark]) != nil {
                packed = hex.dark
            } else {
                packed = hex.light
            }
            let r = CGFloat((packed >> 16) & 0xFF) / 255.0
            let g = CGFloat((packed >> 8) & 0xFF) / 255.0
            let b = CGFloat(packed & 0xFF) / 255.0
            return NSColor(srgbRed: r, green: g, blue: b, alpha: alpha)
        }
    }
}
