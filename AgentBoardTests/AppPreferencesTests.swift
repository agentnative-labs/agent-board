import AppKit
import Foundation
import Testing
@testable import AgentBoard

@MainActor
struct AppPreferencesTests {
    private func makeDatabase() throws -> Database {
        let database = try Database(path: ":memory:")
        try MigrationRunner.migrate(database)
        return database
    }

    @Test func defaultSuffixWhenUnset() throws {
        let database = try makeDatabase()
        let preferences = AppPreferences(database: database)
        #expect(preferences.planFirstSuffix == defaultPlanFirstSuffix)
    }

    @Test func persistedSuffixSurvivesSecondInstance() throws {
        let database = try makeDatabase()
        let first = AppPreferences(database: database)
        first.planFirstSuffix = "Custom suffix"

        let second = AppPreferences(database: database)
        #expect(second.planFirstSuffix == "Custom suffix")
    }

    @Test func planFirstEnabledRoundTrips() throws {
        let database = try makeDatabase()
        let first = AppPreferences(database: database)
        #expect(first.planFirstEnabled == false)
        first.planFirstEnabled = true

        let second = AppPreferences(database: database)
        #expect(second.planFirstEnabled == true)
    }

    @Test func defaultSessionInterfaceRoundTrips() throws {
        let database = try makeDatabase()
        let first = AppPreferences(database: database)
        #expect(first.defaultSessionInterface == .terminal)
        first.defaultSessionInterface = .chat

        let second = AppPreferences(database: database)
        #expect(second.defaultSessionInterface == .chat)
    }

    @Test func projectLayoutDefaultsToBoardAndRoundTrips() throws {
        let database = try makeDatabase()
        let first = AppPreferences(database: database)
        #expect(first.projectLayout == .board)
        first.projectLayout = .list

        let second = AppPreferences(database: database)
        #expect(second.projectLayout == .list)
    }

    @Test func chatDisplayPreferencesDefaultAndRoundTrip() throws {
        let database = try makeDatabase()
        let first = AppPreferences(database: database)
        #expect(first.chatThinkingDisplay == .collapsed)
        #expect(first.chatShowsToolDetails == false)
        first.chatThinkingDisplay = .expanded
        first.chatShowsToolDetails = true

        let second = AppPreferences(database: database)
        #expect(second.chatThinkingDisplay == .expanded)
        #expect(second.chatShowsToolDetails == true)
    }

    @Test func chatEnabledDefaultsOffAndRoundTrips() throws {
        let database = try makeDatabase()
        let first = AppPreferences(database: database)
        #expect(first.chatEnabled == false)
        first.chatEnabled = true

        let second = AppPreferences(database: database)
        #expect(second.chatEnabled == true)
    }

    @Test func terminalProgressHintDismissedRoundTrips() throws {
        let database = try makeDatabase()
        let first = AppPreferences(database: database)
        #expect(first.terminalProgressHintDismissed == false)
        first.terminalProgressHintDismissed = true

        let second = AppPreferences(database: database)
        #expect(second.terminalProgressHintDismissed == true)
    }

    @Test func headlessSettingsRoundTrip() throws {
        let database = try makeDatabase()
        let first = AppPreferences(database: database)
        #expect(first.commitMessageModel == "")
        #expect(first.headlessExtensionPaths == "")
        first.commitMessageModel = "claude-bridge/claude-sonnet-5-5"
        first.headlessExtensionPaths = "/a/ext.ts\n/b/ext.js"

        let second = AppPreferences(database: database)
        #expect(second.commitMessageModel == "claude-bridge/claude-sonnet-5-5")
        #expect(second.headlessExtensionPaths == "/a/ext.ts\n/b/ext.js")
    }

    @Test func headlessOptionsNormalizeInput() throws {
        let preferences = AppPreferences(database: try makeDatabase())
        preferences.commitMessageModel = "  \n"
        preferences.headlessExtensionPaths = "  /a/ext.ts  \n\n   \n~/ext/index.ts\n"

        let options = preferences.headlessOptions
        #expect(options.model == nil)
        #expect(options.extensions == ["/a/ext.ts", NSHomeDirectory() + "/ext/index.ts"])

        preferences.commitMessageModel = " p/m "
        #expect(preferences.headlessOptions.model == "p/m")
    }

    @Test func terminalDefaultsWhenUnset() throws {
        let preferences = AppPreferences(database: try makeDatabase())
        #expect(preferences.terminalFontName == TerminalFontChoice.systemMonospaced)
        #expect(preferences.terminalFontSize == TerminalFontChoice.defaultSize)
        #expect(preferences.terminalLineHeightMultiplier == TerminalLineHeight.defaultMultiplier)
        #expect(preferences.terminalCursorStyle == .default)
        #expect(preferences.terminalScrollbackLines == TerminalScrollback.defaultLines)
        #expect(preferences.terminalOptionAsMeta == TerminalOptionAsMeta.defaultValue)
        #expect(preferences.terminalSelectsWithoutShift == TerminalSelectsWithoutShift.defaultValue)
        #expect(preferences.terminalCopyOnSelect == TerminalCopyOnSelect.defaultValue)
    }

    @Test func terminalPreferencesRoundTrip() throws {
        let database = try makeDatabase()
        let first = AppPreferences(database: database)
        first.terminalFontName = "Menlo"
        first.terminalFontSize = 16
        first.terminalLineHeightMultiplier = 1.2
        first.terminalCursorStyle = .steadyBar
        first.terminalScrollbackLines = 250_000
        first.terminalOptionAsMeta = false
        first.terminalSelectsWithoutShift = true
        first.terminalCopyOnSelect = true

        let second = AppPreferences(database: database)
        #expect(second.terminalFontName == "Menlo")
        #expect(second.terminalFontSize == 16)
        #expect(second.terminalLineHeightMultiplier == 1.2)
        #expect(second.terminalCursorStyle == .steadyBar)
        #expect(second.terminalScrollbackLines == 250_000)
        #expect(second.terminalOptionAsMeta == false)
        #expect(second.terminalSelectsWithoutShift == true)
        #expect(second.terminalCopyOnSelect == true)
    }

    @Test func terminalFontSizeIsClampedOnSet() throws {
        let database = try makeDatabase()
        let preferences = AppPreferences(database: database)

        preferences.terminalFontSize = 100
        #expect(preferences.terminalFontSize == TerminalFontChoice.sizeRange.upperBound)
        #expect(AppPreferences(database: database).terminalFontSize == TerminalFontChoice.sizeRange.upperBound)

        preferences.terminalFontSize = 1
        #expect(preferences.terminalFontSize == TerminalFontChoice.sizeRange.lowerBound)
    }

    @Test func outOfRangeStoredFontSizeIsClampedOnLoad() throws {
        let database = try makeDatabase()
        try SettingsRepository(database: database).setDouble(.terminalFontSize, value: 3)
        #expect(AppPreferences(database: database).terminalFontSize == TerminalFontChoice.sizeRange.lowerBound)
    }

    @Test func unknownStoredScrollbackFallsBackToDefault() throws {
        let database = try makeDatabase()
        try SettingsRepository(database: database).setInt(.terminalScrollbackLines, value: 123)
        #expect(AppPreferences(database: database).terminalScrollbackLines == TerminalScrollback.defaultLines)
    }

    @Test func changesPanelWidthDefaultsWhenUnset() throws {
        let preferences = AppPreferences(database: try makeDatabase())
        #expect(preferences.changesPanelWidth == ChangesPanelWidth.defaultValue)
    }

    @Test func changesPanelWidthRoundTrips() throws {
        let database = try makeDatabase()
        AppPreferences(database: database).changesPanelWidth = 600
        #expect(AppPreferences(database: database).changesPanelWidth == 600)
    }

    @Test func changesPanelWidthIsClampedOnSet() throws {
        let database = try makeDatabase()
        let preferences = AppPreferences(database: database)

        preferences.changesPanelWidth = 99_999
        #expect(preferences.changesPanelWidth == ChangesPanelWidth.maximum)
        #expect(AppPreferences(database: database).changesPanelWidth == ChangesPanelWidth.maximum)

        preferences.changesPanelWidth = 10
        #expect(preferences.changesPanelWidth == ChangesPanelWidth.minimum)
    }

    @Test func outOfRangeStoredChangesPanelWidthIsClampedOnLoad() throws {
        let database = try makeDatabase()
        let repository = SettingsRepository(database: database)
        try repository.setDouble(.changesPanelWidth, value: 10)
        #expect(AppPreferences(database: database).changesPanelWidth == ChangesPanelWidth.minimum)
        try repository.setDouble(.changesPanelWidth, value: 99_999)
        #expect(AppPreferences(database: database).changesPanelWidth == ChangesPanelWidth.maximum)
    }

    @Test func terminalDrawerHeightDefaultsWhenUnset() throws {
        let preferences = AppPreferences(database: try makeDatabase())
        #expect(preferences.terminalDrawerHeight == TerminalDrawerHeight.defaultValue)
    }

    @Test func terminalDrawerHeightRoundTrips() throws {
        let database = try makeDatabase()
        AppPreferences(database: database).terminalDrawerHeight = 400
        #expect(AppPreferences(database: database).terminalDrawerHeight == 400)
    }

    @Test func terminalDrawerHeightIsClampedOnSet() throws {
        let database = try makeDatabase()
        let preferences = AppPreferences(database: database)

        preferences.terminalDrawerHeight = 99_999
        #expect(preferences.terminalDrawerHeight == TerminalDrawerHeight.maximum)
        #expect(AppPreferences(database: database).terminalDrawerHeight == TerminalDrawerHeight.maximum)

        preferences.terminalDrawerHeight = 10
        #expect(preferences.terminalDrawerHeight == TerminalDrawerHeight.minimum)
    }

    private static let sampleShortcut = KeyboardShortcut(
        keyCode: 42,
        modifiers: NSEvent.ModifierFlags.command.rawValue,
        display: "⌘\\"
    )

    @Test func shortcutsDefaultToEmpty() throws {
        #expect(AppPreferences(database: try makeDatabase()).keyboardShortcuts.isEmpty)
    }

    @Test func shortcutsRoundTrip() throws {
        let database = try makeDatabase()
        AppPreferences(database: database).setShortcut(Self.sampleShortcut, for: .toggleTerminal)

        let second = AppPreferences(database: database)
        #expect(second.shortcut(for: .toggleTerminal) == Self.sampleShortcut)
    }

    @Test func malformedShortcutsLoadAsEmpty() throws {
        let database = try makeDatabase()
        try SettingsRepository(database: database).set(.keyboardShortcuts, value: "not json")
        #expect(AppPreferences(database: database).keyboardShortcuts.isEmpty)
    }

    @Test func settingNilShortcutRemovesIt() throws {
        let database = try makeDatabase()
        let preferences = AppPreferences(database: database)
        preferences.setShortcut(Self.sampleShortcut, for: .toggleTerminal)
        preferences.setShortcut(nil, for: .toggleTerminal)
        #expect(preferences.shortcut(for: .toggleTerminal) == nil)
        #expect(AppPreferences(database: database).keyboardShortcuts.isEmpty)
    }

    @Test func promptTemplatesRoundTrip() throws {
        let database = try makeDatabase()
        let preferences = AppPreferences(database: database)
        #expect(preferences.promptTemplates.isEmpty)

        let templates = [PromptTemplate(name: "One", text: "first"), PromptTemplate(name: "Two", text: "second")]
        preferences.promptTemplates = templates

        #expect(AppPreferences(database: database).promptTemplates == templates)
    }

    @Test func invalidStoredTemplatesAreIgnored() throws {
        let database = try makeDatabase()
        try SettingsRepository(database: database).set(.promptTemplates, value: "not json")

        #expect(AppPreferences(database: database).promptTemplates.isEmpty)
    }

    @Test func enabledAgentsDefaultToAllButAgentCLI() throws {
        let preferences = AppPreferences(database: try makeDatabase())
        #expect(preferences.enabledAgents == [.pi, .opencode, .claudeCode])
        #expect(preferences.agentChoices == AgentKind.enabledByDefault)
    }

    @Test func aStoredSetWithoutAgentCLIKeepsItOff() throws {
        let database = try makeDatabase()
        try SettingsRepository(database: database).set(.enabledAgents, value: "[\"claude-code\",\"opencode\",\"pi\"]")

        #expect(AppPreferences(database: database).enabledAgents == [.pi, .opencode, .claudeCode])
    }

    @Test func enablingAgentCLISurvivesAReload() throws {
        let database = try makeDatabase()
        AppPreferences(database: database).enabledAgents.insert(.agentCLI)

        let reloaded = AppPreferences(database: database)
        #expect(reloaded.enabledAgents == Set(AgentKind.toggleable))
        #expect(reloaded.agentChoices == AgentKind.toggleable)
    }

    @Test func agentCLIIsListedOnlyWhileEnabled() throws {
        let preferences = AppPreferences(database: try makeDatabase())
        #expect(preferences.listedAgents == [.pi, .opencode, .claudeCode])

        preferences.enabledAgents = [.agentCLI]
        #expect(preferences.listedAgents == [.pi, .opencode, .claudeCode, .agentCLI])

        preferences.enabledAgents = [.pi]
        #expect(preferences.listedAgents == [.pi, .opencode, .claudeCode])
    }

    @Test func commitMessageAgentFollowsToAgentCLIWhenItIsTheOnlyEnabledOne() throws {
        let database = try makeDatabase()
        let preferences = AppPreferences(database: database)

        preferences.enabledAgents = [.agentCLI]

        #expect(preferences.commitMessageAgent == .agentCLI)
        #expect(AppPreferences(database: database).commitMessageAgent == .agentCLI)
    }

    @Test func aStoredCommitAgentThatCannotGenerateIsReplacedOnInit() throws {
        let database = try makeDatabase()
        let settings = SettingsRepository(database: database)
        try settings.set(.enabledAgents, value: "[\"opencode\"]")
        try settings.set(.commitMessageAgent, value: AgentKind.custom.rawValue)

        #expect(AppPreferences(database: database).commitMessageAgent == .opencode)
        #expect(settings.get(.commitMessageAgent) == AgentKind.opencode.rawValue)
    }

    @Test func customAgentIsOfferedOnlyWhileAvailable() throws {
        let preferences = AppPreferences(database: try makeDatabase())
        #expect(!preferences.agentChoices.contains(.custom))
        #expect(!preferences.listedAgents.contains(.custom))

        preferences.isCustomAgentAvailable = true
        #expect(preferences.agentChoices == AgentKind.enabledByDefault + [.custom])
        #expect(preferences.listedAgents == AgentKind.enabledByDefault + [.custom])
        #expect(!preferences.commitMessageAgentChoices.contains(.custom))
    }

    @Test func storedCustomAgentIsNotAnEnabledToggle() throws {
        let database = try makeDatabase()
        try SettingsRepository(database: database).set(.enabledAgents, value: "[\"custom\",\"pi\"]")
        #expect(AppPreferences(database: database).enabledAgents == [.pi])
    }

    @Test func enabledAgentsRoundTrip() throws {
        let database = try makeDatabase()
        let preferences = AppPreferences(database: database)
        preferences.enabledAgents = [AgentKind.default]

        let reloaded = AppPreferences(database: database)
        #expect(reloaded.enabledAgents == [AgentKind.default])
        #expect(reloaded.agentChoices == [AgentKind.default])
    }

    @Test func piCanBeDisabledWhenAnotherAgentIsEnabled() throws {
        let database = try makeDatabase()
        let preferences = AppPreferences(database: database)
        preferences.enabledAgents.remove(.pi)

        #expect(!preferences.enabledAgents.contains(.pi))
        #expect(!AppPreferences(database: database).enabledAgents.contains(.pi))
    }

    @Test func theLastEnabledAgentCannotBeDisabled() throws {
        let database = try makeDatabase()
        let preferences = AppPreferences(database: database)
        preferences.enabledAgents = [.claudeCode]
        preferences.enabledAgents.remove(.claudeCode)
        #expect(preferences.enabledAgents == [.claudeCode])

        preferences.enabledAgents = []
        #expect(preferences.enabledAgents == [.claudeCode])
        #expect(AppPreferences(database: database).enabledAgents == [.claudeCode])
    }

    @Test func defaultAgentFollowsTheEnabledSet() throws {
        let preferences = AppPreferences(database: try makeDatabase())
        #expect(preferences.defaultAgent == AgentKind.allCases.first)

        preferences.enabledAgents = [.claudeCode, .opencode]
        #expect(preferences.defaultAgent == AgentKind.allCases.first { preferences.enabledAgents.contains($0) })

        preferences.enabledAgents = [.claudeCode]
        #expect(preferences.defaultAgent == .claudeCode)
    }

    private func project(defaultAgent: AgentKind) -> Project {
        Project(id: UUID(), name: "P", path: URL(fileURLWithPath: "/tmp/p"), defaultAgent: defaultAgent, createdAt: Date(), updatedAt: Date())
    }

    @Test func newTaskAgentFallsBackWhenTheProjectDefaultIsDisabled() throws {
        let preferences = AppPreferences(database: try makeDatabase())
        preferences.enabledAgents = [.claudeCode]

        #expect(preferences.newTaskAgent(for: project(defaultAgent: .pi)) == .claudeCode)
    }

    @Test func newTaskAgentKeepsAnEnabledProjectDefault() throws {
        let preferences = AppPreferences(database: try makeDatabase())
        preferences.enabledAgents = [.pi, .claudeCode]

        #expect(preferences.newTaskAgent(for: project(defaultAgent: .claudeCode)) == .claudeCode)
    }

    @Test func storedEnabledAgentsKeepTheirExactSet() throws {
        let database = try makeDatabase()
        try SettingsRepository(database: database).set(.enabledAgents, value: "[\"claude-code\"]")
        #expect(AppPreferences(database: database).enabledAgents == [.claudeCode])
    }

    @Test func aMissingCommitAgentFollowsTheStoredEnabledSetOnInit() throws {
        let database = try makeDatabase()
        try SettingsRepository(database: database).set(.enabledAgents, value: "[\"claude-code\"]")

        #expect(AppPreferences(database: database).commitMessageAgent == .claudeCode)
        #expect(SettingsRepository(database: database).get(.commitMessageAgent) == AgentKind.claudeCode.rawValue)
    }

    @Test func invalidStoredEnabledAgentsFallBackToTheDefault() throws {
        for stored in ["not json", "[]", "[\"unknown\"]"] {
            let database = try makeDatabase()
            try SettingsRepository(database: database).set(.enabledAgents, value: stored)
            #expect(AppPreferences(database: database).enabledAgents == Set(AgentKind.enabledByDefault))
        }
    }

    @Test func executablePathRoundTripsAndTrims() throws {
        let database = try makeDatabase()
        let first = AppPreferences(database: database)
        #expect(first.executablePath(for: .claudeCode) == nil)
        first.setExecutablePath("  /opt/claude\n", for: .claudeCode)

        let second = AppPreferences(database: database)
        #expect(second.executablePath(for: .claudeCode) == "/opt/claude")
        #expect(second.executablePath(for: .opencode) == nil)
    }

    @Test func whitespaceOnlyExecutablePathRemovesTheEntry() throws {
        let database = try makeDatabase()
        let preferences = AppPreferences(database: database)
        preferences.setExecutablePath("/opt/claude", for: .claudeCode)
        preferences.setExecutablePath(" \n", for: .claudeCode)

        #expect(preferences.executablePath(for: .claudeCode) == nil)
        #expect(AppPreferences(database: database).executablePath(for: .claudeCode) == nil)
    }

    @Test func decodeExecutablePathsDropsUnknownKindsAndEmptyValues() {
        let json = "{\"\(AgentKind.opencode.rawValue)\":\"/a\",\"unknown\":\"/b\",\"\(AgentKind.claudeCode.rawValue)\":\"\"}"

        #expect(AppPreferences.decodeExecutablePaths(json) == [.opencode: "/a"])
        #expect(AppPreferences.decodeExecutablePaths(nil).isEmpty)
        #expect(AppPreferences.decodeExecutablePaths("not json").isEmpty)
    }

    @Test func commitMessageAgentDefaultsToPiAndRoundTrips() throws {
        let database = try makeDatabase()
        let first = AppPreferences(database: database)
        #expect(first.commitMessageAgent == .pi)
        first.commitMessageAgent = .opencode

        #expect(AppPreferences(database: database).commitMessageAgent == .opencode)
    }

    @Test func claudeCommitMessageModelRoundTripsAndNormalizes() throws {
        let database = try makeDatabase()
        let first = AppPreferences(database: database)
        #expect(first.claudeCommitMessageModel == "")
        first.claudeCommitMessageModel = "  \n"
        #expect(first.claudeHeadlessModel == nil)
        first.claudeCommitMessageModel = " x "
        #expect(first.claudeHeadlessModel == "x")

        #expect(AppPreferences(database: database).claudeCommitMessageModel == " x ")
    }

    @Test func claudeDefaultAgentRoundTripsAndNormalizes() throws {
        let database = try makeDatabase()
        let first = AppPreferences(database: database)
        #expect(first.launchAgentProfile(for: .claudeCode) == nil)
        first.claudeDefaultAgent = "  \n"
        #expect(first.launchAgentProfile(for: .claudeCode) == nil)
        first.claudeDefaultAgent = " architect "
        #expect(first.launchAgentProfile(for: .claudeCode) == "architect")

        #expect(AppPreferences(database: database).claudeDefaultAgent == " architect ")
    }

    @Test func agentCLICommitMessageModelRoundTripsAndNormalizes() throws {
        let database = try makeDatabase()
        let first = AppPreferences(database: database)
        #expect(first.agentCLICommitMessageModel == "")
        first.agentCLICommitMessageModel = "  \n"
        #expect(first.agentCLIHeadlessModel == nil)
        first.agentCLICommitMessageModel = " x "
        #expect(first.agentCLIHeadlessModel == "x")

        #expect(AppPreferences(database: database).agentCLICommitMessageModel == " x ")
    }

    @Test func agentCLIDefaultAgentRoundTripsAndNormalizes() throws {
        let database = try makeDatabase()
        let first = AppPreferences(database: database)
        #expect(first.launchAgentProfile(for: .agentCLI) == nil)
        first.agentCLIDefaultAgent = "  \n"
        #expect(first.launchAgentProfile(for: .agentCLI) == nil)
        first.agentCLIDefaultAgent = " reviewer "
        #expect(first.launchAgentProfile(for: .agentCLI) == "reviewer")

        let reloaded = AppPreferences(database: database)
        #expect(reloaded.agentCLIDefaultAgent == " reviewer ")
        #expect(reloaded.claudeDefaultAgent == "")
    }

    @Test func onlyToolsWithNamedAgentsHaveALaunchProfile() throws {
        let preferences = AppPreferences(database: try makeDatabase())
        preferences.claudeDefaultAgent = "architect"
        preferences.agentCLIDefaultAgent = "reviewer"

        for kind in [AgentKind.pi, .opencode, .custom] {
            #expect(preferences.launchAgentProfile(for: kind) == nil)
        }
    }

    @Test func disablingPiMovesTheCommitMessageAgentToTheFirstEnabled() throws {
        let preferences = AppPreferences(database: try makeDatabase())
        #expect(preferences.commitMessageAgent == .pi)

        preferences.enabledAgents = [.claudeCode]

        #expect(preferences.commitMessageAgent == .claudeCode)
    }

    @Test func disablingTheCommitMessageAgentFallsBackToDefault() throws {
        let preferences = AppPreferences(database: try makeDatabase())
        preferences.commitMessageAgent = .claudeCode

        preferences.enabledAgents.remove(.claudeCode)

        #expect(preferences.commitMessageAgent == .pi)
    }

    @Test func cursorStyleComposesFromShapeAndBlink() {
        for style in TerminalCursorStyleChoice.allCases {
            #expect(TerminalCursorStyleChoice(shape: style.shape, blinks: style.blinks) == style)
        }
    }
}
