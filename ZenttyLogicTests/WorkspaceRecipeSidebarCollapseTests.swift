import XCTest
@testable import Zentty

/// The sidebar collapse flag is an optional, additive recipe field: it
/// survives a relaunch and older recipes without it import as expanded.
final class WorkspaceRecipeSidebarCollapseTests: XCTestCase {
    private let tileID = PaneID("pane-tile")

    func test_collapsed_worklane_round_trips_through_recipe() throws {
        let directory = try makeDirectory()
        var collapsed = makeWorklane(id: "collapsed", directory: directory)
        collapsed.isSidebarCollapsed = true
        let expanded = makeWorklane(id: "expanded", directory: directory)

        let restored = try roundTrip([collapsed, expanded], directory: directory).worklanes

        XCTAssertEqual(restored.map(\.isSidebarCollapsed), [true, false])
    }

    func test_expanded_worklane_exports_no_key() throws {
        let directory = try makeDirectory()
        let window = WorkspaceRecipeExporter.makeWindow(
            windowID: WindowID("window-main"),
            worklanes: [makeWorklane(id: "expanded", directory: directory)],
            activeWorklaneID: WorklaneID("expanded")
        )

        XCTAssertNil(window.worklanes.first?.sidebarCollapsed)
        let json = String(decoding: try JSONEncoder().encode(window), as: UTF8.self)
        XCTAssertFalse(json.contains("sidebarCollapsed"))
    }

    func test_legacy_worklane_json_without_key_decodes_as_expanded() throws {
        let json = """
        {
            "id": "wl_abc",
            "nextPaneNumber": 2,
            "columns": []
        }
        """.data(using: .utf8)!

        let worklane = try JSONDecoder().decode(WorkspaceRecipe.Worklane.self, from: json)

        XCTAssertNil(worklane.sidebarCollapsed)
    }

    // MARK: - Pinned

    func test_pinned_worklane_round_trips_in_order_and_unpinned_exports_no_key() throws {
        let directory = try makeDirectory()
        var pinned = makeWorklane(id: "pinned", directory: directory)
        pinned.isPinned = true
        let plain = makeWorklane(id: "plain", directory: directory)

        let restored = try roundTrip([pinned, plain], directory: directory).worklanes

        XCTAssertEqual(restored.map(\.id.rawValue), ["pinned", "plain"])
        XCTAssertEqual(restored.map(\.isPinned), [true, false])
        let window = WorkspaceRecipeExporter.makeWindow(
            windowID: WindowID("window-main"),
            worklanes: [plain],
            activeWorklaneID: plain.id
        )
        XCTAssertNil(window.worklanes.first?.pinned)
        let json = String(decoding: try JSONEncoder().encode(window), as: UTF8.self)
        XCTAssertFalse(json.contains("pinned"))
    }

    func test_legacy_worklane_json_without_pinned_decodes_unpinned() throws {
        let json = """
        {
            "id": "wl_abc",
            "nextPaneNumber": 2,
            "columns": [],
            "sidebarCollapsed": true
        }
        """.data(using: .utf8)!

        let worklane = try JSONDecoder().decode(WorkspaceRecipe.Worklane.self, from: json)

        XCTAssertNil(worklane.pinned)
        XCTAssertEqual(worklane.sidebarCollapsed, true)
    }

    // MARK: - Helpers

    private func makeDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ZenttyTests.RecipeCollapse.\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: url)
        }
        return url
    }

    private func makeWorklane(id: String, directory: URL) -> WorklaneState {
        let paneID = PaneID("\(id)-\(tileID.rawValue)")
        return WorklaneState(
            id: WorklaneID(id),
            title: id,
            paneStripState: PaneStripState(
                panes: [PaneState(id: paneID, title: "shell", width: 640)],
                focusedPaneID: paneID
            ),
            nextPaneNumber: 2,
            auxiliaryStateByPaneID: [
                paneID: PaneAuxiliaryState(presentation: PanePresentationState(cwd: directory.path)),
            ]
        )
    }

    /// Export → JSON → decode → migrate → import, like a relaunch.
    private func roundTrip(_ worklanes: [WorklaneState], directory: URL) throws -> WindowWorkspaceState {
        let recipe = WorkspaceRecipe(
            windows: [
                WorkspaceRecipeExporter.makeWindow(
                    windowID: WindowID("window-main"),
                    worklanes: worklanes,
                    activeWorklaneID: worklanes.first?.id
                ),
            ]
        )
        let decoded = WorkspaceRecipeMigration.migrate(
            try JSONDecoder().decode(WorkspaceRecipe.self, from: try JSONEncoder().encode(recipe))
        )
        XCTAssertEqual(decoded, recipe)
        return WorkspaceRecipeImporter.makeWorklanes(
            from: decoded.windows[0],
            windowID: WindowID("window-main"),
            layoutContext: .fallback,
            processEnvironment: ["HOME": directory.path]
        )
    }
}
