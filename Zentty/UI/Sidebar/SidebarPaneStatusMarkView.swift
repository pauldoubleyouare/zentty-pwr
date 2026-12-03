import AppKit
import QuartzCore

/// Draws a `SidebarPaneStatusMark` centered in the pane row's leading
/// column, one title line tall.
@MainActor
final class SidebarPaneStatusMarkView: NSView {
    /// Status hues stay fixed across themes: they are signals, not chrome.
    enum Palette {
        static let working = NSColor(srgbRed: 0x5A / 255, green: 0xB0 / 255, blue: 0xFF / 255, alpha: 1)
        static let needsYou = NSColor(srgbRed: 0xFF / 255, green: 0x4D / 255, blue: 0x3D / 255, alpha: 1)
        /// An agent finished and Paul hasn't looked yet. The pane card
        /// darkens it on light themes until it clears contrast.
        static let responded = NSColor(srgbRed: 0x30 / 255, green: 0xD1 / 255, blue: 0x58 / 255, alpha: 1)
        /// The trailing time of a pane that needs you.
        static let needsYouTime = NSColor(srgbRed: 0xFF / 255, green: 0x6B / 255, blue: 0x5E / 255, alpha: 1)
    }

    private enum Geometry {
        static let workingDiameter: CGFloat = 9
        static let workingLineWidth: CGFloat = 1.5
        /// The bright arc covers three quarters of the ring.
        static let workingArcFraction: CGFloat = 0.75
        static let workingTrackAlpha: CGFloat = 0.28
        static let needsYouDiameter: CGFloat = 8
        static let needsYouHaloWidth: CGFloat = 3
        static let needsYouHaloAlpha: CGFloat = 0.18
        static let respondedDiameter: CGFloat = 7
        static let idleDiameter: CGFloat = 7
        static let idleLineWidth: CGFloat = 1
    }

    private enum Rotation {
        static let key = "zentty.statusMark.rotation"
        static let secondsPerTurn: CFTimeInterval = 2
    }

    private let haloLayer = CAShapeLayer()
    private let trackLayer = CAShapeLayer()
    private let markLayer = CAShapeLayer()

    private(set) var mark: SidebarPaneStatusMark = .idle
    private var respondedColor: NSColor = .white
    private var idleColor: NSColor = .gray
    private var animatesWorking = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.masksToBounds = false
        for shape in [haloLayer, trackLayer, markLayer] {
            shape.fillColor = nil
            shape.strokeColor = nil
            shape.actions = ["path": NSNull(), "fillColor": NSNull(), "strokeColor": NSNull()]
            layer?.addSublayer(shape)
        }
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var allowsVibrancy: Bool { false }

    override var intrinsicContentSize: NSSize {
        NSSize(
            width: ShellMetrics.sidebarPaneStatusMarkColumnWidth,
            height: ShellMetrics.sidebarPaneTitleLineHeight
        )
    }

    /// `respondedColor` is the green tuned to the card's surface and
    /// `idleColor` follows the theme's text greys; the working blue and
    /// needs-you red are fixed.
    func configure(
        mark: SidebarPaneStatusMark,
        respondedColor: NSColor,
        idleColor: NSColor,
        reducedMotion: Bool
    ) {
        self.mark = mark
        self.respondedColor = respondedColor
        self.idleColor = idleColor
        animatesWorking = mark == .working && reducedMotion == false
        needsLayout = true
        updateShapes()
    }

    override func layout() {
        super.layout()
        updateShapes()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateRotation()
    }

    private func updateShapes() {
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for shape in [haloLayer, trackLayer, markLayer] {
            shape.frame = bounds
            shape.path = nil
            shape.fillColor = nil
            shape.strokeColor = nil
            shape.lineWidth = 0
        }

        switch mark {
        case .working:
            let radius = (Geometry.workingDiameter - Geometry.workingLineWidth) / 2
            let ring = Self.circle(center: center, radius: radius)
            trackLayer.path = ring
            trackLayer.lineWidth = Geometry.workingLineWidth
            trackLayer.strokeColor = Palette.working
                .withAlphaComponent(Geometry.workingTrackAlpha).cgColor
            markLayer.path = Self.arc(
                center: center,
                radius: radius,
                fraction: Geometry.workingArcFraction
            )
            markLayer.lineWidth = Geometry.workingLineWidth
            markLayer.lineCap = .round
            markLayer.strokeColor = Palette.working.cgColor
        case .needsYou:
            let radius = Geometry.needsYouDiameter / 2
            haloLayer.path = Self.circle(center: center, radius: radius + Geometry.needsYouHaloWidth)
            haloLayer.fillColor = Palette.needsYou
                .withAlphaComponent(Geometry.needsYouHaloAlpha).cgColor
            markLayer.path = Self.circle(center: center, radius: radius)
            markLayer.fillColor = Palette.needsYou.cgColor
        case .responded:
            markLayer.path = Self.circle(center: center, radius: Geometry.respondedDiameter / 2)
            markLayer.fillColor = respondedColor.srgbClamped.cgColor
        case .idle:
            let radius = (Geometry.idleDiameter - Geometry.idleLineWidth) / 2
            markLayer.path = Self.circle(center: center, radius: radius)
            markLayer.lineWidth = Geometry.idleLineWidth
            markLayer.strokeColor = idleColor.srgbClamped.cgColor
        }
        CATransaction.commit()
        updateRotation()
    }

    /// One render-server animation per working pane; nothing runs on the
    /// main thread between frames. Off under Reduce Motion or off-window.
    private func updateRotation() {
        let shouldRotate = animatesWorking && window != nil
        let isRotating = markLayer.animation(forKey: Rotation.key) != nil
        guard shouldRotate != isRotating else { return }
        guard shouldRotate else {
            markLayer.removeAnimation(forKey: Rotation.key)
            return
        }
        let rotation = CABasicAnimation(keyPath: "transform.rotation.z")
        rotation.fromValue = 0
        rotation.toValue = -2 * CGFloat.pi
        rotation.duration = Rotation.secondsPerTurn
        rotation.repeatCount = .infinity
        rotation.isRemovedOnCompletion = false
        markLayer.add(rotation, forKey: Rotation.key)
    }

    private static func circle(center: CGPoint, radius: CGFloat) -> CGPath {
        CGPath(
            ellipseIn: CGRect(
                x: center.x - radius,
                y: center.y - radius,
                width: radius * 2,
                height: radius * 2
            ),
            transform: nil
        )
    }

    /// Starts at twelve o'clock and runs clockwise (on screen) for `fraction`
    /// of the ring.
    private static func arc(center: CGPoint, radius: CGFloat, fraction: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let start = CGFloat.pi / 2
        path.addArc(
            center: center,
            radius: radius,
            startAngle: start,
            endAngle: start - (2 * .pi * fraction),
            clockwise: true
        )
        return path
    }

#if DEBUG
    var isRotatingForTesting: Bool {
        markLayer.animation(forKey: Rotation.key) != nil
    }
#endif
}
