import XCTest
@testable import Zentty

final class CommandPaletteWorklaneColorTests: XCTestCase {
    func test_restoredCommandItem_uses_command_as_subtitle_and_search_text() {
        let paneID = PaneID("shell")
        let command = "pnpm start:staging\nnpm run smoke"

        let item = CommandPaletteItemBuilder.buildRestoredCommandItem(
            paneID: paneID,
            command: command
        )

        XCTAssertEqual(item.id, .restoredCommand(paneID: paneID))
        XCTAssertEqual(item.title, "Run Last Command Again")
        XCTAssertEqual(item.subtitle, command)
        XCTAssertTrue(item.searchText.contains("npm run smoke"))
        XCTAssertEqual(item.group, .action)
    }

    func test_restoredCommandItem_is_first_empty_query_action_when_available() {
        let paneID = PaneID("shell")
        let item = CommandPaletteItemBuilder.buildRestoredCommandItem(
            paneID: paneID,
            command: "pnpm start:staging"
        )
        let newWorklane = CommandPaletteItem(
            id: .command(.newWorklane),
            title: "New Worklane",
            subtitle: "",
            shortcutDisplay: nil,
            category: "Window",
            searchText: "new worklane"
        )

        let results = CommandPaletteResultsResolver.resolve(
            searchText: "",
            items: [newWorklane, item],
            recentItems: [],
            emptyActionIDs: [.restoredCommand(paneID: paneID), .command(.newWorklane)]
        )

        XCTAssertEqual(results.items.first?.item.id, .restoredCommand(paneID: paneID))
    }

    func test_builder_emits_one_item_per_color_plus_reset() {
        let items = CommandPaletteItemBuilder.buildWorklaneColorItems()
        XCTAssertEqual(items.count, WorklaneColor.pickerColors.count + 1)
        XCTAssertTrue(items.allSatisfy { $0.family == .worklaneColor })
    }

    func test_items_follow_the_picker_order_and_reset_is_last() {
        let items = CommandPaletteItemBuilder.buildWorklaneColorItems()
        let colors = items.compactMap { item -> WorklaneColor?? in
            if case .worklaneColor(let stored) = item.id { return stored } else { return nil }
        }
        XCTAssertEqual(colors, WorklaneColor.pickerColors.map(Optional.some) + [nil])
        XCTAssertEqual(items.map(\.familyOrder), Array(0...WorklaneColor.pickerColors.count).map(Optional.some))
        let lastID = items.last?.id
        XCTAssertEqual(lastID, .worklaneColor(nil), "Reset must be the last (highest familyOrder) item")
    }

    func test_retired_colors_are_not_offered() {
        let items = CommandPaletteItemBuilder.buildWorklaneColorItems()
        for color in WorklaneColor.retiredColors {
            XCTAssertFalse(items.contains(where: { $0.id == .worklaneColor(color) }), "\(color.rawValue) is retired")
        }
    }

    func test_typing_worklane_color_query_scopes_to_family() {
        let items = CommandPaletteItemBuilder.buildWorklaneColorItems()
        let results = CommandPaletteResultsResolver.resolve(
            searchText: "worklane color",
            items: items,
            recentItems: []
        )
        XCTAssertEqual(results.scope?.family, .worklaneColor)
        XCTAssertEqual(results.items.count, items.count)
    }

    func test_typing_worklane_color_red_surfaces_red_first() {
        let items = CommandPaletteItemBuilder.buildWorklaneColorItems()
        let results = CommandPaletteResultsResolver.resolve(
            searchText: "worklane color red",
            items: items,
            recentItems: []
        )
        XCTAssertEqual(results.scope?.family, .worklaneColor)
        let first = results.items.first?.item
        if case .worklaneColor(let color) = first?.id {
            XCTAssertEqual(color, .red)
        } else {
            XCTFail("Expected worklaneColor id")
        }
    }

    func test_typing_worklane_color_reset_surfaces_reset() {
        let items = CommandPaletteItemBuilder.buildWorklaneColorItems()
        let results = CommandPaletteResultsResolver.resolve(
            searchText: "worklane color reset",
            items: items,
            recentItems: []
        )
        XCTAssertEqual(results.scope?.family, .worklaneColor)
        let first = results.items.first?.item
        if case .worklaneColor(let color) = first?.id {
            XCTAssertNil(color)
        } else {
            XCTFail("Expected worklaneColor id")
        }
    }
}
