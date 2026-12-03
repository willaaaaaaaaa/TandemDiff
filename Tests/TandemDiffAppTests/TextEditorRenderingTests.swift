import AppKit
import TandemDiffCore
import SwiftUI
import XCTest
@testable import TandemDiff

@MainActor
final class TextEditorRenderingTests: XCTestCase {
    func testSavingActiveFileAfterTransferWritesTheDestination() async throws {
        _ = NSApplication.shared
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let left = base.appendingPathComponent("left", isDirectory: true)
        let right = base.appendingPathComponent("right", isDirectory: true)
        for root in [left, right] { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
        let leftFile = left.appendingPathComponent("Source.swift"), rightFile = right.appendingPathComponent("Source.swift")
        let leftOriginal = "let mode = \"before\"\n", rightOriginal = "let mode = \"other\"\n"
        let updated = Data("let mode = \"after\"\n".utf8)
        let rightBytes = Data(rightOriginal.utf8)
        try Data(leftOriginal.utf8).write(to: leftFile)
        try rightBytes.write(to: rightFile)
        let defaults = SessionDefaults(store: try XCTUnwrap(UserDefaults(suiteName: UUID().uuidString)))
        let library = SessionLibrary(storageURL: base.appendingPathComponent("sessions.json"))
        let workspace = Workspace(registry: EditRegistry(), library: library, sessionDefaults: defaults)
        workspace.makeFolders(left: left, right: right, observesFileChanges: false)
        guard case .folders(let folder)? = workspace.current?.payload else { return XCTFail("Missing folder comparison") }
        for _ in 0..<200 where !folder.complete { try await Task.sleep(for: .milliseconds(10)) }
        folder.selection = [Data("Source.swift".utf8)]
        folder.openSelected()
        guard case .text(let model)? = workspace.current?.payload else { return XCTFail("Missing folder child editor") }
        for _ in 0..<200 where !model.canTransfer { try await Task.sleep(for: .milliseconds(10)) }
        let host = NSHostingView(rootView: HStack {
            TextNativeView(model: model, side: .left)
            TextNativeView(model: model, side: .right)
        })
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 220),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let source = try XCTUnwrap(host.textEditor(where: { $0.string == leftOriginal }))
        let destination = try XCTUnwrap(host.textEditor(where: { $0.string == rightOriginal }))
        XCTAssertTrue(window.makeFirstResponder(source))
        source.insertText("after", replacementRange: (source.string as NSString).range(of: "before"))
        let savedSource = await model.save(.left)
        XCTAssertTrue(savedSource, model.status)
        XCTAssertEqual(try Data(contentsOf: leftFile), updated)
        XCTAssertEqual(try Data(contentsOf: rightFile), rightBytes)

        for _ in 0..<200 where !model.canTransfer { try await Task.sleep(for: .milliseconds(10)) }
        model.apply(from: .left)
        XCTAssertTrue(model.pane(.right).buffer.isDirty)
        XCTAssertEqual(try Data(contentsOf: rightFile), rightBytes)
        XCTAssertTrue(window.firstResponder === destination)
        let savedActive = await model.save(model.focused)
        XCTAssertTrue(savedActive, model.status)
        XCTAssertEqual(try Data(contentsOf: leftFile), updated)
        XCTAssertEqual(try Data(contentsOf: rightFile), updated)
        XCTAssertFalse(model.pane(.right).buffer.isDirty)
    }

    func testCharacterDetailsStayWithTheirAlignmentAcrossFiltersAndEdits() async throws {
        let model = TextSessionModel(left: nil, right: nil, writer: FileWriter())
        let left = "🧭 AAA\nanchor\n", right = "🧭 BBB\nanchor\nadded"
        XCTAssertTrue(model.edit(.left, raw: NSRange(), replacement: left))
        XCTAssertTrue(model.edit(.right, raw: NSRange(), replacement: right))
        for _ in 0..<200 where model.aligning { try await Task.sleep(for: .milliseconds(10)) }
        let original = try XCTUnwrap(model.characterDetails)
        XCTAssertEqual(original.spans(at: 0)?.left, [NSRange(location: 3, length: 3)])
        XCTAssertEqual(original.spans(at: 0)?.right, [NSRange(location: 3, length: 3)])
        XCTAssertEqual(original.spans(at: 2)?.left, [])
        XCTAssertEqual(original.spans(at: 2)?.right, [NSRange(location: 0, length: 5)])
        model.updateSettings { $0.mode = .changes }
        XCTAssertTrue(model.characterDetails === original)

        XCTAssertTrue(model.edit(.right, raw: NSRange(location: 3, length: 3), replacement: "AAB"))
        XCTAssertNil(model.characterDetails)
        for _ in 0..<200 where model.aligning { try await Task.sleep(for: .milliseconds(10)) }
        let updated = try XCTUnwrap(model.characterDetails)
        XCTAssertFalse(updated === original)
        XCTAssertEqual(updated.spans(at: 0)?.left, [NSRange(location: 5, length: 1)])
        XCTAssertEqual(updated.spans(at: 0)?.right, [NSRange(location: 5, length: 1)])

        let a = String(repeating: "A", count: 400), b = String(repeating: "B", count: 400)
        XCTAssertTrue(model.edit(.left, raw: NSRange(location: 0, length: left.utf16.count), replacement: a + "x" + a))
        XCTAssertTrue(model.edit(.right, raw: NSRange(location: 0, length: right.utf16.count), replacement: b + "x" + b))
        for _ in 0..<200 where model.aligning { try await Task.sleep(for: .milliseconds(10)) }
        let limited = try XCTUnwrap(model.characterDetails)
        XCTAssertNil(limited.spans(at: 0))
        XCTAssertNil(limited.spans(at: 0))
    }

    func testChangedGlyphsAndMissingRowsInBothViewModes() async throws {
        _ = NSApplication.shared
        let model = TextSessionModel(left: nil, right: nil, writer: FileWriter())
        XCTAssertTrue(model.edit(.left, raw: NSRange(), replacement: "header\n🧭 common AAAA suffix\nanchor\n"))
        XCTAssertTrue(model.edit(.right, raw: NSRange(), replacement: "header\n🧭 common BBBB suffix\nanchor\nright only"))
        for _ in 0..<200 where model.aligning { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(model.hunks.count, 2)
        for mode in [TextViewMode.all, .changes] {
            model.updateSettings { $0.mode = mode }
            for side in TextSide.allCases {
                let host = NSHostingView(rootView: TextNativeView(model: model, side: side))
                let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 220),
                                      styleMask: [.borderless], backing: .buffered, defer: false)
                window.appearance = NSAppearance(named: mode == .all ? .aqua : .darkAqua)
                window.contentView = host
                host.layoutSubtreeIfNeeded()
                let editor = try XCTUnwrap(host.textEditor())
                let layout = try XCTUnwrap(editor.layoutManager), container = try XCTUnwrap(editor.textContainer)
                layout.ensureLayout(for: container)
                let origin = editor.textContainerOrigin
                func pixels(in text: String) throws -> [NSColor] {
                    let characters = (editor.string as NSString).range(of: text)
                    XCTAssertNotEqual(characters.location, NSNotFound)
                    let glyphs = layout.glyphRange(forCharacterRange: characters, actualCharacterRange: nil)
                    let crop = layout.boundingRect(forGlyphRange: glyphs, in: container).offsetBy(dx: origin.x, dy: origin.y)
                    return try self.pixels(editor, in: crop)
                }
                func isRedInk(_ color: NSColor) -> Bool {
                    color.redComponent - color.greenComponent > 0.20 && color.redComponent - color.blueComponent > 0.18
                }
                let changedPixels = try pixels(in: side == .left ? "AAAA" : "BBBB")
                XCTAssertTrue(changedPixels.contains(where: isRedInk), "\(mode) \(side) changed text")
                XCTAssertFalse(try pixels(in: "common").contains(where: isRedInk))
                XCTAssertFalse(try pixels(in: "suffix").contains(where: isRedInk))
                if side == .right {
                    XCTAssertTrue(try pixels(in: "right only").contains(where: isRedInk), "\(mode) \(side) sole text")
                } else {
                    let y = origin.y + layout.extraLineFragmentRect.midY
                    let stripe = try self.pixels(editor, in: NSRect(x: 90, y: y, width: 100, height: 2))
                    let brightness = stripe.map(\.greenComponent)
                    XCTAssertGreaterThan((brightness.max() ?? 0) - (brightness.min() ?? 0), 0.03, "The missing side should show diagonal hatching")
                }
            }
        }
    }

    func testInlineSeparatorDisplayFindPasteTransferAndSavePreserveRawText() async throws {
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let left = root.appendingPathComponent("left.txt"), right = root.appendingPathComponent("right.txt")
        let first = "🧭\u{0085}A\u{2028}B\u{2029}C ␤↵¶", end = "\r\nnext\rlast"
        let leftRaw = first + end, rightRaw = "old" + end
        try Data(leftRaw.utf8).write(to: left)
        try TextKind.utf16BE.encode(rightRaw).write(to: right)
        let model = TextSessionModel(left: left, right: right, writer: FileWriter())
        for _ in 0..<200 where !model.canTransfer { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(model.canTransfer, model.status)
        let host = NSHostingView(rootView: HStack {
            TextNativeView(model: model, side: .left)
            TextNativeView(model: model, side: .right)
        })
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 650, height: 200), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let source = try XCTUnwrap(host.textEditor(where: { $0.string == first + "\nnext\nlast" }))
        let destination = try XCTUnwrap(host.textEditor(where: { $0.string == "old\nnext\nlast" }))
        XCTAssertEqual(try visualLineStarts(source), [0, first.utf16.count + 1, first.utf16.count + 6])
        XCTAssertEqual(try visualLineStarts(destination).count, 3)

        XCTAssertTrue(window.makeFirstResponder(source))
        model.term = "\u{2028}"
        model.find()
        let match = NSRange(location: 4, length: 1)
        XCTAssertEqual(source.selectedRange(), match)
        XCTAssertEqual(source.accessibilitySelectedText(), "\u{2028}")
        XCTAssertEqual(source.accessibilityString(for: match), "\u{2028}")
        XCTAssertEqual(source.accessibilityAttributedString(for: match)?.string, "\u{2028}")
        XCTAssertEqual(source.accessibilityValue(), first + "\nnext\nlast")
        source.setSelectedRange(NSRange(location: 0, length: first.utf16.count + 1))
        XCTAssertEqual(source.accessibilitySelectedText(), first + "\n")
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        XCTAssertTrue(source.writeSelection(to: board, types: source.writablePasteboardTypes), "\(source.writablePasteboardTypes)")
        XCTAssertEqual(board.string(forType: .string) ?? board.string(forType: .init("NSStringPboardType")), first + "\n")

        destination.setSelectedRange(NSRange(location: 0, length: 4))
        _ = destination.readSelection(from: board)
        XCTAssertEqual(model.pane(.right).buffer.content.string, leftRaw)
        model.history(.right, redo: false)
        XCTAssertEqual(model.pane(.right).buffer.content.string, rightRaw)
        for _ in 0..<200 where !model.canTransfer { try await Task.sleep(for: .milliseconds(10)) }
        model.go(0)
        model.apply(from: .left)
        XCTAssertEqual(model.pane(.right).buffer.content.string, leftRaw)
        model.history(.right, redo: false)
        XCTAssertEqual(model.pane(.right).buffer.content.string, rightRaw)
        model.history(.right, redo: true)
        XCTAssertEqual(model.pane(.right).buffer.content.string, leftRaw)

        let saved = await model.save(.right)
        XCTAssertTrue(saved, model.status)
        XCTAssertEqual(try Data(contentsOf: left), Data(leftRaw.utf8))
        XCTAssertEqual(try Data(contentsOf: right), try TextKind.utf16BE.encode(leftRaw))
    }

    func testConsecutiveSeparatorsAndSeparatorsBeforeJoinersEachDrawAMarker() async throws {
        _ = NSApplication.shared
        let source = "A\u{0085}\u{0085}B\u{2028}\u{2028}C\u{2029}\u{2029}D\u{2028}\u{200D}E\u{2029}\u{200D}F"
        let visible = "A␤␤B↵↵C¶¶D↵\u{200D}E¶\u{200D}F"
        let model = TextSessionModel(left: nil, right: nil, writer: FileWriter())
        XCTAssertTrue(model.edit(.left, raw: NSRange(), replacement: source))
        XCTAssertTrue(model.edit(.right, raw: NSRange(), replacement: visible))
        for _ in 0..<200 where model.aligning { try await Task.sleep(for: .milliseconds(10)) }
        let host = NSHostingView(rootView: HStack {
            TextNativeView(model: model, side: .left)
            TextNativeView(model: model, side: .right)
        })
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 650, height: 120), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let text = try XCTUnwrap(host.textEditor(where: { $0.string == source }))
        let literal = try XCTUnwrap(host.textEditor(where: { $0.string == visible }))
        let layout = try XCTUnwrap(text.layoutManager), reference = try XCTUnwrap(literal.layoutManager)
        for showWhitespace in [false, true] {
            layout.showsInvisibleCharacters = showWhitespace
            reference.showsInvisibleCharacters = showWhitespace
            XCTAssertEqual(try visualLineStarts(text), [0])
            XCTAssertEqual(try visualLineStarts(literal), [0])
            for (offset, codeUnit) in source.utf16.enumerated() where codeUnit != 0x200D {
                let glyph = layout.glyphIndexForCharacter(at: offset)
                let expected = reference.glyphIndexForCharacter(at: offset)
                XCTAssertEqual(layout.cgGlyph(at: glyph), reference.cgGlyph(at: expected), "Character \(offset)")
                XCTAssertEqual(layout.location(forGlyphAt: glyph).x, reference.location(forGlyphAt: expected).x, accuracy: 0.5, "Character \(offset)")
            }
        }
    }

    func testInlineSeparatorDetailsHighlightAndCopyOriginalCharacters() async throws {
        _ = NSApplication.shared
        let model = TextSessionModel(left: nil, right: nil, writer: FileWriter())
        let source = "🧭\u{0085}A\u{2028}\u{FE0F}B\u{2029}\u{0301}C"
        let target = "🧭\u{0085}X\u{2028}\u{FE0F}B\u{2028}\u{0301}D"
        XCTAssertTrue(model.edit(.left, raw: NSRange(), replacement: source))
        XCTAssertTrue(model.edit(.right, raw: NSRange(), replacement: target))
        for _ in 0..<200 where !model.canTransfer { try await Task.sleep(for: .milliseconds(10)) }
        let library = SessionLibrary(storageURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let workspace = Workspace(registry: EditRegistry(), library: library)
        let host = NSHostingView(rootView: TextSessionView(model: model, workspace: workspace))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 380), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let detail = try XCTUnwrap(host.textEditor(where: { !$0.isEditable && $0.string == source }))
        XCTAssertEqual(try visualLineStarts(detail), [0])
        let layout = try XCTUnwrap(detail.layoutManager)
        let separator = (source as NSString).range(of: "\u{2028}", options: .literal).location
        let marker = layout.glyphIndexForCharacter(at: separator)
        let next = layout.glyphIndexForCharacter(at: separator + 2)
        XCTAssertGreaterThan(layout.location(forGlyphAt: next).x, layout.location(forGlyphAt: marker).x)
        let storage = try XCTUnwrap(detail.textStorage)
        for character in ["A", "\u{2029}", "C"] {
            let range = (source as NSString).range(of: character, options: .literal)
            XCTAssertNotNil(storage.attribute(.backgroundColor, at: range.location, effectiveRange: nil), character)
        }
        XCTAssertNil(storage.attribute(.backgroundColor, at: (source as NSString).range(of: "B").location, effectiveRange: nil))
        detail.setSelectedRange(NSRange(location: 0, length: source.utf16.count))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        XCTAssertTrue(detail.writeSelection(to: board, types: detail.writablePasteboardTypes))
        XCTAssertEqual(board.string(forType: .string), source)
    }

    func testNativeInputForSwappedFilesDoesNotChangeEitherFile() async throws {
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let left = directory.appendingPathComponent("left.txt"), right = directory.appendingPathComponent("right.txt")
        try Data("left".utf8).write(to: left)
        try Data("rght".utf8).write(to: right)
        let model = TextSessionModel(left: left, right: right, writer: FileWriter())
        for _ in 0..<200 where !model.canTransfer { try await Task.sleep(for: .milliseconds(10)) }
        let host = NSHostingView(rootView: TextNativeView(model: model, side: .left))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 350, height: 120), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let editor = try XCTUnwrap(host.textEditor())
        let first = NSRange(location: 0, length: 1), implicit = NSRange(location: NSNotFound, length: 0)
        XCTAssertEqual(editor.string, "left")
        model.swap()
        editor.insertText("X", replacementRange: first)
        XCTAssertEqual(editor.string, "rght")
        XCTAssertEqual(model.pane(.left).buffer.content.string, "rght")

        model.swap()
        editor.setMarkedText("pin", selectedRange: NSRange(location: 3, length: 0), replacementRange: first)
        editor.insertText("拼", replacementRange: implicit)
        XCTAssertEqual(editor.string, "left")
        XCTAssertFalse(model.isDirty)
        let savedLeft = await model.save(.left), savedRight = await model.save(.right)
        XCTAssertTrue(savedLeft && savedRight, model.status)
        XCTAssertEqual(try Data(contentsOf: left), Data("left".utf8))
        XCTAssertEqual(try Data(contentsOf: right), Data("rght".utf8))

        XCTAssertTrue(model.edit(.right, raw: NSRange(), replacement: "draft "))
        XCTAssertTrue(window.makeFirstResponder(editor))
        let undo = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                                                  windowNumber: window.windowNumber, context: nil, characters: "z",
                                                  charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6))
        model.swap()
        XCTAssertTrue(editor.performKeyEquivalent(with: undo))
        XCTAssertEqual(model.pane(.left).buffer.content.string, "draft rght")
        XCTAssertTrue(editor.performKeyEquivalent(with: undo))
        XCTAssertEqual(model.pane(.left).buffer.content.string, "rght")
    }

    func testRetiredEditorCannotCommitOrCancelTheReplacementEditorsMarkedText() async throws {
        _ = NSApplication.shared
        let model = TextSessionModel(left: nil, right: nil, writer: FileWriter())
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 350, height: 120), styleMask: [.borderless], backing: .buffered, defer: false)
        let host = NSHostingView(rootView: AnyView(TextNativeView(model: model, side: .left).id(1)))
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let old = try XCTUnwrap(host.textEditor())
        let implicit = NSRange(location: NSNotFound, length: 0), caret = NSRange(location: 1, length: 0)
        old.setMarkedText("旧", selectedRange: caret, replacementRange: implicit)
        XCTAssertTrue(old.hasMarkedText())
        XCTAssertTrue(model.composing.contains(.left))
        host.rootView = AnyView(TextNativeView(model: model, side: .left).id(2))
        host.layoutSubtreeIfNeeded()
        let new = try XCTUnwrap(host.textEditor())
        XCTAssertFalse(old === new)
        new.setMarkedText("新", selectedRange: caret, replacementRange: implicit)
        old.insertText("旧", replacementRange: implicit)
        old.unmarkText()
        try await Task.sleep(for: .milliseconds(10))
        XCTAssertTrue(new.hasMarkedText())
        XCTAssertTrue(model.composing.contains(.left))
        XCTAssertFalse(model.isDirty)
        new.insertText("新", replacementRange: implicit)
        XCTAssertEqual(model.pane(.left).buffer.content.string, "新")
        XCTAssertTrue(model.composing.isEmpty)
        model.history(.left, redo: false)
        XCTAssertFalse(model.isDirty)
    }

    func testMarkedTextStaysInlineAndPreservesLiteralMarkerGlyphs() async throws {
        _ = NSApplication.shared
        let model = TextSessionModel(left: nil, right: nil, writer: FileWriter())
        XCTAssertTrue(model.edit(.left, raw: NSRange(), replacement: "A\u{2028}BC"))
        for _ in 0..<200 where model.aligning { try await Task.sleep(for: .milliseconds(10)) }
        let host = NSHostingView(rootView: TextNativeView(model: model, side: .left))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 350, height: 120), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let editor = try XCTUnwrap(host.textEditor())
        let implicit = NSRange(location: NSNotFound, length: 0)
        let markedCaret = NSRange(location: 1, length: 0)
        editor.setSelectedRange(NSRange(location: 3, length: 0))
        editor.setMarkedText("日", selectedRange: markedCaret, replacementRange: implicit)
        XCTAssertEqual(try visualLineStarts(editor), [0])
        editor.setMarkedText("日本", selectedRange: markedCaret, replacementRange: implicit)
        XCTAssertEqual(try visualLineStarts(editor), [0])
        editor.insertText("日本", replacementRange: implicit)
        XCTAssertEqual(try visualLineStarts(editor), [0])
        XCTAssertEqual(model.pane(.left).buffer.content.string, "A\u{2028}B日本C")
        model.history(.left, redo: false)
        for _ in 0..<200 where model.aligning { try await Task.sleep(for: .milliseconds(10)) }
        // A model-level undo bypasses the editor's synchronous render; focus refreshes it so the composition binds an owner.
        model.editors[.left]?.focus()
        editor.setSelectedRange(NSRange(location: 1, length: 0))
        editor.setMarkedText("↵", selectedRange: markedCaret, replacementRange: implicit)
        XCTAssertEqual(editor.accessibilityValue(), "A↵\u{2028}BC")
        editor.insertText("↵", replacementRange: implicit)
        XCTAssertEqual(model.pane(.left).buffer.content.string, "A↵\u{2028}BC")
        editor.setSelectedRange(NSRange(location: 2, length: 1))
        editor.setMarkedText("↵", selectedRange: markedCaret, replacementRange: implicit)
        editor.insertText("↵", replacementRange: implicit)
        XCTAssertEqual(model.pane(.left).buffer.content.string, "A↵↵BC")
    }

    func testNativeTextTransformationsNeverTurnSeparatorsIntoLiteralMarkers() async throws {
        _ = NSApplication.shared
        let model = TextSessionModel(left: nil, right: nil, writer: FileWriter())
        XCTAssertTrue(model.edit(.left, raw: NSRange(), replacement: "a\u{0085}b↵c"))
        for _ in 0..<200 where model.aligning { try await Task.sleep(for: .milliseconds(10)) }
        let host = NSHostingView(rootView: TextNativeView(model: model, side: .left))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 350, height: 120), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let editor = try XCTUnwrap(host.textEditor())
        editor.setSelectedRange(NSRange(location: 0, length: editor.string.utf16.count))
        editor.uppercaseWord(nil)
        XCTAssertEqual(model.pane(.left).buffer.content.string, "A\u{0085}B↵C")
        editor.setSelectedRange(NSRange(location: 1, length: 0))
        editor.transpose(nil)
        XCTAssertTrue(model.pane(.left).buffer.content.string.unicodeScalars.contains("\u{0085}"))
        XCTAssertFalse(model.pane(.left).buffer.content.string.contains("␤"))
        XCTAssertEqual(editor.string, model.pane(.left).buffer.content.string)
    }

    private func visualLineStarts(_ editor: NSTextView) throws -> [Int] {
        let layout = try XCTUnwrap(editor.layoutManager), container = try XCTUnwrap(editor.textContainer)
        layout.ensureLayout(for: container)
        var starts = [Int]()
        layout.enumerateLineFragments(forGlyphRange: layout.glyphRange(for: container)) { _, _, _, range, _ in
            starts.append(layout.characterIndexForGlyph(at: range.location))
        }
        return starts
    }

    func testHunkArrowsFollowScrolledRowsAndApplyAnUnselectedBlock() async throws {
        _ = NSApplication.shared
        let model = TextSessionModel(left: nil, right: nil, writer: FileWriter())
        let long = "header " + String(repeating: "x", count: 150)
        let shared = (1...40).map { "shared \($0)" }.joined(separator: "\n")
        let left = "\(long)\nleft first\nanchor\nleft second\nleft third\nend\n\(shared)\n"
        let right = "\(long)\nright first\nanchor\nright second\nend\n\(shared)\nright only"
        XCTAssertTrue(model.edit(.left, raw: NSRange(), replacement: left))
        XCTAssertTrue(model.edit(.right, raw: NSRange(), replacement: right))
        for _ in 0..<200 where model.aligning { try await Task.sleep(for: .milliseconds(10)) }
        model.go(1)

        let host = NSHostingView(rootView: TextNativeView(model: model, side: .left, showLineNumbers: false))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 350, height: 160), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let editor = try XCTUnwrap(host.textEditor())
        let scroll = try XCTUnwrap(editor.enclosingScrollView)
        XCTAssertFalse(scroll.rulersVisible)
        XCTAssertEqual(host.buttons.count, 2)
        XCTAssertTrue(host.buttons.allSatisfy { $0.accessibilityRole() == .button && $0.isEnabled })

        scroll.contentView.scroll(to: NSPoint(x: 180, y: 0))
        scroll.reflectScrolledClipView(scroll.contentView)
        host.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(scroll.contentView.bounds.minX, 0)
        XCTAssertEqual(host.buttons.count, 2)

        let bottom = editor.bounds.height - scroll.contentView.bounds.height
        XCTAssertGreaterThan(bottom, 0)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: bottom))
        scroll.reflectScrolledClipView(scroll.contentView)
        host.layoutSubtreeIfNeeded()
        let last = try XCTUnwrap(host.buttons.first)
        XCTAssertEqual(host.buttons.count, 1)
        XCTAssertTrue(last.toolTip?.hasPrefix(L("Remove change from", "从")) == true)

        scroll.contentView.scroll(to: .zero)
        scroll.reflectScrolledClipView(scroll.contentView)
        host.layoutSubtreeIfNeeded()
        let lower = try XCTUnwrap(host.buttons.min { $0.convert($0.bounds, to: nil).midY < $1.convert($1.bounds, to: nil).midY })
        XCTAssertEqual(host.buttons.count, 2)
        XCTAssertEqual(model.currentNumber, 1)
        let point = lower.convert(NSPoint(x: lower.bounds.midX, y: lower.bounds.midY), to: host.superview)
        XCTAssertTrue(host.hitTest(point) === lower)
        XCTAssertTrue(lower.accessibilityPerformPress())
        XCTAssertEqual(model.pane(.right).buffer.content.string, "\(long)\nright first\nanchor\nleft second\nleft third\nend\n\(shared)\nright only")
    }

    func testHunkArrowsOfferBothDirectionsWhenOnePaneIsEmpty() async throws {
        _ = NSApplication.shared
        let model = TextSessionModel(left: nil, right: nil, writer: FileWriter())
        XCTAssertTrue(model.edit(.right, raw: NSRange(), replacement: "right only"))
        for _ in 0..<200 where model.aligning { try await Task.sleep(for: .milliseconds(10)) }
        let host = NSHostingView(rootView: HStack(spacing: 0) {
            TextNativeView(model: model, side: .left)
            TextNativeView(model: model, side: .right)
        })
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 180), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()

        XCTAssertEqual(host.buttons.count, 2)
        let remove = try XCTUnwrap(host.buttons.first { $0.toolTip?.hasPrefix(L("Remove change from", "从")) == true })
        let copy = try XCTUnwrap(host.buttons.first { $0.toolTip?.hasPrefix(L("Copy change to", "复制差异到")) == true })
        XCTAssertEqual(remove.convert(remove.bounds, to: nil).midY, copy.convert(copy.bounds, to: nil).midY, accuracy: 1.0)
        XCTAssertTrue(copy.accessibilityPerformPress())
        XCTAssertEqual(model.pane(.left).buffer.content.string, "right only")
        XCTAssertEqual(model.pane(.right).buffer.content.string, "right only")
    }

    private func pixels(_ editor: NSTextView, in rect: NSRect) throws -> [NSColor] {
        let crop = rect.integral
        let bitmap = try XCTUnwrap(editor.bitmapImageRepForCachingDisplay(in: crop))
        editor.cacheDisplay(in: crop, to: bitmap)
        return (0..<bitmap.pixelsHigh).flatMap { y in
            (0..<bitmap.pixelsWide).compactMap { x in bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) }
        }
    }

    func testEditorDoesNotPaintOverAdjacentContent() async throws {
        _ = NSApplication.shared
        let model = TextSessionModel(left: nil, right: nil, writer: FileWriter())
        let host = NSHostingView(rootView: VStack(spacing: 0) {
            Color.red.frame(height: 40)
            TextNativeView(model: model, side: .left)
            Color.red.frame(height: 40)
        })
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 300),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        for y in [bitmap.pixelsHigh / 15, bitmap.pixelsHigh * 14 / 15] {
            let color = try XCTUnwrap(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: y)?.usingColorSpace(.sRGB))
            XCTAssertGreaterThan(color.redComponent - color.greenComponent, 0.5, "The editor painted over the adjacent red bar")
        }
    }
}

private extension NSView {
    func textEditor(where matches: (NSTextView) -> Bool = { _ in true }) -> NSTextView? {
        if let editor = self as? NSTextView, matches(editor) { return editor }
        for view in subviews {
            if let editor = view.textEditor(where: matches) { return editor }
        }
        return nil
    }

    var buttons: [NSButton] {
        if let button = self as? NSButton { return [button] }
        return subviews.flatMap(\.buttons)
    }
}
