import AppKit
import XCTest

final class EditorWindowTests: XCTestCase {
    @MainActor
    func testWindowMenuReopensTheLastEditorAndReusesItWhenOpen() async throws {
        let app = NSApplication.shared
        let title = "LocalioBC"
        let editorWindows = { app.windows.filter { $0.isVisible && $0.title == title } }
        try XCTSkipUnless(Bundle.main.bundleIdentifier == "com.localiobvideo.app", "Requires the LocalioBC test host")

        try await waitFor { editorWindows().count == 1 }
        let initialWindow = try XCTUnwrap(editorWindows().first)
        initialWindow.performClose(nil)
        try await waitFor { editorWindows().isEmpty }

        let windowMenu = try XCTUnwrap(app.windowsMenu)
        windowMenu.update()
        let commands = windowMenu.items.filter { $0.title == title && $0.isEnabled }
        XCTAssertEqual(commands.count, 1, "The Window menu must offer the editor after its last window closes")
        let reopen = try XCTUnwrap(commands.first)
        windowMenu.performActionForItem(at: windowMenu.index(of: reopen))
        try await waitFor { editorWindows().count == 1 }
        let reopenedWindow = try XCTUnwrap(editorWindows().first)

        windowMenu.update()
        let showEditor = try XCTUnwrap(windowMenu.items.first { $0.title == title && $0.action == reopen.action && $0.isEnabled })
        windowMenu.performActionForItem(at: windowMenu.index(of: showEditor))
        // SwiftUI schedules window presentation on the main run loop.
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(editorWindows().count, 1)
        XCTAssertTrue(editorWindows().first === reopenedWindow)
    }

    @MainActor
    private func waitFor(_ predicate: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while !predicate() && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertTrue(predicate(), file: file, line: line)
    }
}
