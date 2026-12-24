import Testing
@testable import AgentBoard

struct ChatThinkingDisplayTests {
    @Test func cyclesThroughEveryMode() {
        #expect(ChatThinkingDisplay.hidden.next == .collapsed)
        #expect(ChatThinkingDisplay.collapsed.next == .expanded)
        #expect(ChatThinkingDisplay.expanded.next == .hidden)
    }
}
