import AppKit
import SwiftTerm

/// Cmd+K in the project shell, as in Terminal.app: the cursor line survives, everything above it
/// and the scrollback go. Only the emulator changes; the shell receives nothing.
enum TerminalClearKey {
    private static let clearCharacter = "k"
    private static let chordModifiers: NSEvent.ModifierFlags = [.option, .command, .control, .shift]
    private static let controlSequenceIntroducer = "\u{1B}["
    private static let originModeOffCommand = "?6l"
    private static let fullScrollRegionCommand = "r"
    private static let cursorPositionCommand = "H"
    private static let deleteLinesCommand = "M"
    private static let parameterSeparator = ";"
    private static let followOutputScrollPosition = 1.0

    /// Matches the character, as menu key equivalents do, so the chord follows the keyboard layout.
    static func matches(characters: String?, modifiers: NSEvent.ModifierFlags) -> Bool {
        characters?.caseInsensitiveCompare(clearCharacter) == .orderedSame
            && modifiers.intersection(chordModifiers) == .command
    }

    /// Moves the zero-based cursor line to the first row and keeps the cursor's column.
    static func screenSequence(cursorRow: Int, cursorColumn: Int) -> String {
        // A killed full-screen program can leave either set, which would shift or delete the wrong lines.
        let fullScreen = controlSequenceIntroducer + originModeOffCommand
            + controlSequenceIntroducer + fullScrollRegionCommand
        let home = controlSequenceIntroducer + cursorPositionCommand
        // A delete count of 0 means 1 to the emulator.
        let deleteAbove = cursorRow > 0 ? "\(controlSequenceIntroducer)\(cursorRow)\(deleteLinesCommand)" : ""
        let restore = "\(controlSequenceIntroducer)1\(parameterSeparator)\(cursorColumn + 1)\(cursorPositionCommand)"
        return fullScreen + home + deleteAbove + restore
    }

    /// Clears the focused project shell; false leaves the event alone.
    @MainActor
    static func clear(_ event: NSEvent, shells: ShellSessions) -> Bool {
        guard matches(characters: event.characters, modifiers: event.modifierFlags),
              let terminalView = event.window?.firstResponder as? AgentBoardTerminalView,
              shells.owns(terminalView)
        else { return false }
        clear(terminalView)
        return true
    }

    @MainActor
    static func clear(_ terminalView: AgentBoardTerminalView) {
        let terminal = terminalView.getTerminal()
        // Trimming history under a full-screen program would shift the normal screen's saved cursor.
        guard !terminal.isCurrentBufferAlternate else { return }
        terminalView.selectNone()
        let cursor = terminal.getCursorLocation()
        terminalView.feed(text: screenSequence(cursorRow: cursor.y, cursorColumn: cursor.x))
        terminalView.clearScrollback()
        // Clearing leaves the view's scrolled-back flag set, which would stop it following new output.
        terminalView.scroll(toPosition: followOutputScrollPosition)
    }
}
