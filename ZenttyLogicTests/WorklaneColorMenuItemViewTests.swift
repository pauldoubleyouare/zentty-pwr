import AppKit
import XCTest
@testable import Zentty

@MainActor
final class WorklaneColorMenuItemViewTests: AppKitTestCase {
    func test_view_sizes_to_fit_grid_plus_separator_plus_reset_row() {
        let view = WorklaneColorMenuItemView(current: nil) { _ in }
        XCTAssertGreaterThan(view.frame.width, 0)
        XCTAssertGreaterThan(view.frame.height, 0)
    }

    func test_a11y_is_radio_group_with_one_child_per_color_plus_reset() {
        let view = WorklaneColorMenuItemView(current: nil) { _ in }
        XCTAssertEqual(view.accessibilityRole(), .radioGroup)
        let children = view.accessibilityChildren() ?? []
        XCTAssertEqual(children.count, WorklaneColor.allCases.count + 1)
    }

    func test_grid_is_six_wide_and_fits_every_color_above_the_reset_row() {
        let view = WorklaneColorMenuItemView(current: nil) { _ in }
        let swatches = swatchViews(in: view)
        let resetRow = try? XCTUnwrap(view.accessibilityChildren()?.compactMap { $0 as? WorklaneColorResetRowView }.first)

        XCTAssertEqual(swatches.count, WorklaneColor.allCases.count)
        XCTAssertEqual(Set(swatches.map { $0.frame.minX }).count, 6)
        XCTAssertEqual(
            Set(swatches.map { $0.frame.minY }).count,
            (WorklaneColor.allCases.count + 5) / 6
        )
        for swatch in swatches {
            XCTAssertTrue(
                view.bounds.contains(swatch.frame),
                "\(swatch.color.rawValue) swatch is clipped by the picker bounds"
            )
            XCTAssertGreaterThanOrEqual(
                swatch.frame.minY,
                resetRow?.frame.maxY ?? .infinity,
                "\(swatch.color.rawValue) swatch overlaps the reset row"
            )
        }
    }

    func test_arrow_keys_walk_every_row_then_down_into_reset_and_back_up() throws {
        let view = WorklaneColorMenuItemView(current: nil) { _ in }
        let swatches = swatchViews(in: view)
        let resetRow = try XCTUnwrap(view.accessibilityChildren()?.compactMap { $0 as? WorklaneColorResetRowView }.first)
        let rows = (WorklaneColor.allCases.count + 5) / 6

        for row in 1..<rows {
            view.keyDown(with: try arrowKey(NSDownArrowFunctionKey, keyCode: 125))
            XCTAssertEqual(swatches.filter(\.isFocused).map(\.color), [swatches[row * 6].color])
            XCTAssertFalse(resetRow.isFocused)
        }

        view.keyDown(with: try arrowKey(NSRightArrowFunctionKey, keyCode: 124))
        let lastRowSecond = swatches[(rows - 1) * 6 + 1].color
        XCTAssertEqual(swatches.filter(\.isFocused).map(\.color), [lastRowSecond])

        view.keyDown(with: try arrowKey(NSDownArrowFunctionKey, keyCode: 125))
        XCTAssertTrue(resetRow.isFocused)
        XCTAssertTrue(swatches.allSatisfy { !$0.isFocused })

        view.keyDown(with: try arrowKey(NSUpArrowFunctionKey, keyCode: 126))
        XCTAssertFalse(resetRow.isFocused)
        XCTAssertEqual(swatches.filter(\.isFocused).map(\.color), [lastRowSecond])
    }

    func test_current_color_marks_matching_swatch() {
        let view = WorklaneColorMenuItemView(current: .blue) { _ in }
        let children = view.accessibilityChildren() as? [NSObject] ?? []
        let swatches = children.compactMap { $0 as? WorklaneColorSwatchView }
        let currentSwatch = swatches.first(where: { $0.color == .blue })
        XCTAssertNotNil(currentSwatch)
        XCTAssertTrue(currentSwatch?.isCurrent ?? false)
        XCTAssertEqual(swatches.filter { $0.isCurrent }.count, 1)
    }

    func test_clicking_swatch_invokes_onPick_with_color() {
        var picked: WorklaneColor? = nil
        var pickedCalled = false
        let view = WorklaneColorMenuItemView(current: .red) { color in
            picked = color
            pickedCalled = true
        }
        let swatches = view.accessibilityChildren()?.compactMap { $0 as? WorklaneColorSwatchView } ?? []
        let orangeSwatch = try? XCTUnwrap(swatches.first(where: { $0.color == .orange }))
        orangeSwatch?.onClick?(.orange)
        XCTAssertTrue(pickedCalled)
        XCTAssertEqual(picked, .orange)
    }

    func test_clicking_reset_row_invokes_onPick_with_nil() {
        var picked: WorklaneColor? = .red
        var calledWithNil = false
        let view = WorklaneColorMenuItemView(current: .red) { color in
            picked = color
            if color == nil { calledWithNil = true }
        }
        let resetRow = view.accessibilityChildren()?.compactMap { $0 as? WorklaneColorResetRowView }.first
        XCTAssertNotNil(resetRow)
        resetRow?.onClick?()
        XCTAssertTrue(calledWithNil)
        XCTAssertNil(picked)
    }

    func test_each_swatch_has_color_name_as_a11y_label_and_tooltip() {
        let view = WorklaneColorMenuItemView(current: nil) { _ in }
        let swatches = view.accessibilityChildren()?.compactMap { $0 as? WorklaneColorSwatchView } ?? []
        for swatch in swatches {
            XCTAssertEqual(swatch.accessibilityLabel(), swatch.color.localizedName)
            XCTAssertEqual(swatch.toolTip, swatch.color.localizedName)
            XCTAssertEqual(swatch.accessibilityRole(), .radioButton)
        }
    }

    // MARK: - Helpers

    private func swatchViews(in view: WorklaneColorMenuItemView) -> [WorklaneColorSwatchView] {
        view.accessibilityChildren()?.compactMap { $0 as? WorklaneColorSwatchView } ?? []
    }

    private func arrowKey(_ functionKey: Int, keyCode: UInt16) throws -> NSEvent {
        let characters = String(Character(try XCTUnwrap(UnicodeScalar(functionKey))))
        return try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [.numericPad, .function],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: false,
            keyCode: keyCode
        ))
    }
}
