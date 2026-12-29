import AppKit
import SwiftTerm
import Testing
@testable import AgentBoard

private let columns = 40
private let rows = 12
private let linesBeyondOneScreen = 30
private let scrolledBackLines = 5
private let followingOutput = 1.0
private let prompt = "$ git status"
private let promptCursorColumn = 6
// Puts the cursor in the middle of the prompt it follows.
private let moveIntoPrompt = "\u{1B}[\(promptCursorColumn + 1)G"
private let scrollRegionWithOriginMode = "\u{1B}[5;10r\u{1B}[?6h"
private let enterAlternateScreen = "\u{1B}[?1049h"
private let leaveAlternateScreen = "\u{1B}[?1049l"

struct TerminalClearKeyTests {
    @Test func commandKClears() {
        #expect(TerminalClearKey.matches(characters: "k", modifiers: .command))
        #expect(TerminalClearKey.matches(characters: "K", modifiers: .command))
    }

    @Test func deviceFlagsDoNotMatter() {
        #expect(TerminalClearKey.matches(characters: "k", modifiers: [.command, .numericPad, .function, .capsLock]))
    }

    @Test func otherCombinationsKeepTheirMeaning() {
        #expect(!TerminalClearKey.matches(characters: "m", modifiers: .command))
        #expect(!TerminalClearKey.matches(characters: nil, modifiers: .command))
        #expect(!TerminalClearKey.matches(characters: "", modifiers: .command))
        #expect(!TerminalClearKey.matches(characters: "k", modifiers: []))
        #expect(!TerminalClearKey.matches(characters: "k", modifiers: [.command, .shift]))
        #expect(!TerminalClearKey.matches(characters: "k", modifiers: [.command, .option]))
        #expect(!TerminalClearKey.matches(characters: "k", modifiers: .control))
    }

    @Test func cursorOnTheFirstRowDeletesNoLines() {
        #expect(
            TerminalClearKey.screenSequence(cursorRow: 0, cursorColumn: 7)
                == "\u{1B}[?6l\u{1B}[r\u{1B}[H\u{1B}[1;8H"
        )
    }

    @Test func linesAboveTheCursorAreDeleted() {
        #expect(
            TerminalClearKey.screenSequence(cursorRow: 5, cursorColumn: 3)
                == "\u{1B}[?6l\u{1B}[r\u{1B}[H\u{1B}[5M\u{1B}[1;4H"
        )
    }
}

@MainActor
struct TerminalClearTests {
    private func makeView() -> (AgentBoardTerminalView, CapturingTerminalDelegate) {
        let view = AgentBoardTerminalView(frame: .zero, options: .default)
        let delegate = CapturingTerminalDelegate()
        view.terminalDelegate = delegate
        view.resize(cols: columns, rows: rows)
        return (view, delegate)
    }

    private func screen(_ view: AgentBoardTerminalView) -> [String] {
        (0..<rows).map { view.getTerminal().getLine(row: $0)?.translateToString(trimRight: true) ?? "" }
    }

    private func feedHistory(_ view: AgentBoardTerminalView) {
        view.feed(text: (0..<linesBeyondOneScreen).map { "line \($0)\r\n" }.joined())
    }

    private func expectOnlyPromptLine(_ view: AgentBoardTerminalView) {
        #expect(screen(view) == [prompt] + Array(repeating: "", count: rows - 1))
        let cursor = view.getTerminal().getCursorLocation()
        #expect(cursor.x == promptCursorColumn)
        #expect(cursor.y == 0)
    }

    @Test func cursorLineBecomesTheOnlyLine() {
        let (view, _) = makeView()
        feedHistory(view)
        view.feed(text: prompt + moveIntoPrompt)
        #expect(view.canScroll)

        TerminalClearKey.clear(view)

        expectOnlyPromptLine(view)
        #expect(view.getTerminal().getTopVisibleRow() == 0)
        #expect(!view.canScroll)
    }

    @Test func cursorOnTheFirstRowStaysPut() {
        let (view, _) = makeView()
        view.feed(text: prompt + moveIntoPrompt)

        TerminalClearKey.clear(view)

        expectOnlyPromptLine(view)
    }

    @Test func leftoverScrollRegionAndOriginModeDoNotMoveTheWrongLines() {
        let (view, _) = makeView()
        view.feed(text: (0..<rows - 1).map { "line \($0)\r\n" }.joined())
        // Origin mode makes the address relative to the region, so this is screen row 6.
        view.feed(text: scrollRegionWithOriginMode + "\u{1B}[3;1H\u{1B}[2K" + prompt + moveIntoPrompt)
        #expect(view.getTerminal().getCursorLocation().y == 6)

        TerminalClearKey.clear(view)

        #expect(screen(view).first == prompt)
        #expect(view.getTerminal().getCursorLocation().x == promptCursorColumn)
        #expect(view.getTerminal().getCursorLocation().y == 0)
    }

    @Test func alternateScreenKeepsTheNormalScreenIntact() {
        let (view, _) = makeView()
        feedHistory(view)
        view.feed(text: prompt + moveIntoPrompt)
        let terminal = view.getTerminal()
        let promptCursor = terminal.getCursorLocation()
        // While following output, the top visible row is the history size.
        let historySize = terminal.getTopVisibleRow()
        #expect(historySize > 0)
        view.feed(text: enterAlternateScreen + "\u{1B}[4;1Hfull screen program")
        let fullScreen = screen(view)

        TerminalClearKey.clear(view)

        #expect(screen(view) == fullScreen)
        view.feed(text: leaveAlternateScreen)
        #expect(terminal.getCursorLocation().x == promptCursor.x)
        #expect(terminal.getCursorLocation().y == promptCursor.y)
        #expect(screen(view)[promptCursor.y] == prompt)
        #expect(terminal.getTopVisibleRow() == historySize)
    }

    @Test func nothingIsSentToTheShell() {
        let (view, delegate) = makeView()
        feedHistory(view)
        view.feed(text: prompt)
        delegate.clearSent()

        TerminalClearKey.clear(view)

        #expect(delegate.sent.isEmpty)
    }

    @Test func outputIsFollowedAfterClearingWhileScrolledBack() {
        let (view, _) = makeView()
        feedHistory(view)
        view.scrollUp(lines: scrolledBackLines)
        #expect(view.scrollPosition < followingOutput)

        TerminalClearKey.clear(view)
        feedHistory(view)

        #expect(view.scrollPosition == followingOutput)
    }
}
