import AppKit
import Combine
import SwiftUI
import TandemDiffCore
import XCTest
@testable import TandemDiff

@MainActor
private final class CloseDelegate: NSObject, NSWindowDelegate {
    var allowsClose = false
    var decisions = 0

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        decisions += 1
        return allowsClose
    }
}

@MainActor
private final class ComparisonWindow {
    let workspace: Workspace
    let window: NSWindow
    let windowGuard: WindowGuard

    init(in directory: URL) {
        _ = NSApplication.shared
        workspace = Workspace(registry: EditRegistry(), library: SessionLibrary(storageURL: directory.appendingPathComponent(UUID().uuidString)))
        windowGuard = WindowGuard(workspace: workspace)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 150, height: 100), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.delegate = windowGuard
        window.orderBack(nil)
    }

    func draft(_ content: String) -> TextSessionModel {
        workspace.makeText()
        guard case .text(let text)? = workspace.current?.payload else { preconditionFailure("Missing new text tab") }
        XCTAssertTrue(text.edit(.left, raw: NSRange(), replacement: content))
        text.promptUnsaved = { _, _ in .alertSecondButtonReturn }
        return text
    }
}

@MainActor
final class WindowCloseTests: XCTestCase {
    private let directory = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    private func waitUntil(file: StaticString = #filePath, line: UInt = #line, _ condition: () -> Bool) async throws {
        for _ in 0..<500 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(condition(), "Timed out waiting for the close or folder operation", file: file, line: line)
    }

    private func quit(_ delegate: TandemDiffDelegate, onReply: @escaping () -> Void = {}) async throws -> Bool {
        var response: Bool?
        let initial = delegate.requestTermination(for: NSApplication.shared) {
            onReply()
            response = $0
        }
        XCTAssertEqual(initial, .terminateLater)
        try await waitUntil { response != nil }
        return try XCTUnwrap(response)
    }

    func testWindowDelegateVetoRetainsDraftAndRefreshableFolderUntilSuccessfulRetry() async throws {
        let comparison = ComparisonWindow(in: directory)
        defer { comparison.window.close() }
        let root = directory.appendingPathComponent("folder")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        comparison.workspace.makeFolders(left: root, observesFileChanges: false)
        guard case .folders(let folder)? = comparison.workspace.current?.payload else { return XCTFail("Missing folder tab") }
        try await waitUntil { folder.complete }
        let draft = comparison.draft("unsaved")
        let original = CloseDelegate()
        comparison.windowGuard.original = original

        comparison.window.performClose(nil)
        try await waitUntil { original.decisions == 1 && draft.editable(.left) }
        XCTAssertTrue(comparison.window.isVisible)
        XCTAssertTrue(draft.isDirty)
        XCTAssertEqual(draft.pane(.left).buffer.content.string, "unsaved")
        try Data("new".utf8).write(to: root.appendingPathComponent("new.txt"))
        folder.refresh()
        try await waitUntil { folder.complete && folder.entries.contains { $0.path == "new.txt" } }

        original.allowsClose = true
        comparison.window.performClose(nil)
        try await waitUntil { !comparison.window.isVisible }
        XCTAssertEqual(original.decisions, 2)
        XCTAssertFalse(draft.isDirty)
    }

    func testNewTabInPreviouslyApprovedWindowCancelsQuitAndRetryReviewsAllDrafts() async throws {
        let windows = [ComparisonWindow(in: directory), ComparisonWindow(in: directory)]
        defer { for item in windows { item.window.close() } }
        let originals = windows.map { $0.draft("original") }
        var decisions = 0
        var added: TextSessionModel?
        for index in windows.indices {
            originals[index].promptUnsaved = { _, _ in
                decisions += 1
                if decisions == 2 { added = windows[1 - index].draft("new tab") }
                return .alertSecondButtonReturn
            }
        }

        let delegate = TandemDiffDelegate()
        let accepted = try await quit(delegate) {
            XCTAssertTrue(originals.allSatisfy { $0.editable(.left) })
        }
        XCTAssertFalse(accepted)
        let newDraft = try XCTUnwrap(added)
        for draft in originals {
            XCTAssertEqual(draft.pane(.left).buffer.content.string, "original")
            XCTAssertTrue(draft.editable(.left))
            draft.promptUnsaved = { _, _ in .alertSecondButtonReturn }
        }
        XCTAssertEqual(newDraft.pane(.left).buffer.content.string, "new tab")
        newDraft.promptUnsaved = { _, _ in .alertThirdButtonReturn }
        let cancelled = try await quit(delegate)
        XCTAssertFalse(cancelled)
        XCTAssertTrue((originals + [newDraft]).allSatisfy(\.isDirty))
        newDraft.promptUnsaved = { _, _ in .alertSecondButtonReturn }
        let retried = try await quit(delegate)
        XCTAssertTrue(retried)
        XCTAssertFalse((originals + [newDraft]).contains(where: \.isDirty))
    }

    func testSwiftUIWorkspaceAttachedDuringQuitIsIncludedImmediately() async throws {
        let first = ComparisonWindow(in: directory)
        let newWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 920, height: 560), styleMask: [.titled, .closable], backing: .buffered, defer: true)
        let newWorkspace = Workspace(registry: EditRegistry(), library: SessionLibrary(storageURL: directory.appendingPathComponent("new.json")))
        newWindow.isReleasedWhenClosed = false
        defer { first.window.close(); newWindow.close() }
        let draft = first.draft("first window")
        var newDraft: TextSessionModel?
        draft.promptUnsaved = { _, _ in
            let view = NSHostingView(rootView: WindowHook(workspace: newWorkspace))
            newWindow.contentView = view
            newWindow.orderBack(nil)
            view.layoutSubtreeIfNeeded()
            newWorkspace.makeText()
            if case .text(let text)? = newWorkspace.current?.payload {
                newDraft = text
                XCTAssertTrue(text.edit(.left, raw: NSRange(), replacement: "just opened"))
            }
            return .alertSecondButtonReturn
        }
        let delegate = TandemDiffDelegate()
        let accepted = try await quit(delegate)
        XCTAssertFalse(accepted)
        XCTAssertEqual(draft.pane(.left).buffer.content.string, "first window")
        let opened = try XCTUnwrap(newDraft)
        XCTAssertEqual(opened.pane(.left).buffer.content.string, "just opened")
        XCTAssertTrue(draft.editable(.left))
        XCTAssertTrue(opened.editable(.left))
        draft.promptUnsaved = { _, _ in .alertSecondButtonReturn }
        opened.promptUnsaved = { _, _ in .alertSecondButtonReturn }
        let retried = try await quit(delegate)
        XCTAssertTrue(retried)
        XCTAssertFalse(draft.isDirty)
        XCTAssertFalse(opened.isDirty)
    }

    func testTabOpenedAsFolderCopyFinishesCancelsQuitBeforeDiscard() async throws {
        let comparison = ComparisonWindow(in: directory)
        defer { comparison.window.close() }
        let left = directory.appendingPathComponent("left"), right = directory.appendingPathComponent("right")
        for root in [left, right] { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
        try Data("source".utf8).write(to: left.appendingPathComponent("file.txt"))
        comparison.workspace.makeFolders(left: left, right: right, observesFileChanges: false)
        guard case .folders(let folder)? = comparison.workspace.current?.payload else { return XCTFail("Missing folder tab") }
        try await waitUntil { folder.complete && !folder.scanning }
        folder.selection = [Data("file.txt".utf8)]
        folder.prepare(.right)
        try await waitUntil { folder.showPreview }
        let draft = comparison.draft("original")
        draft.promptUnsaved = { _, _ in
            folder.executeCopy()
            XCTAssertTrue(folder.copying)
            return .alertSecondButtonReturn
        }
        var added: TextSessionModel?
        let observation = folder.$copying.dropFirst().filter { !$0 }.first().sink { _ in added = comparison.draft("new tab") }
        defer { observation.cancel() }

        let accepted = try await quit(TandemDiffDelegate())
        XCTAssertFalse(accepted)
        XCTAssertFalse(folder.copying)
        XCTAssertEqual(draft.pane(.left).buffer.content.string, "original")
        XCTAssertTrue(draft.editable(.left))
        XCTAssertEqual(added?.pane(.left).buffer.content.string, "new tab")
        try Data("another".utf8).write(to: left.appendingPathComponent("another.txt"))
        folder.refresh()
        try await waitUntil { folder.complete && folder.entries.contains { $0.path == "another.txt" } }
    }
}
