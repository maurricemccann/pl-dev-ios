import AppIntents

/// The Creator Signal from a Focus automation (his ruling 11-30: "Focus should set it; awake whenever Sleep or Do Not Disturb is
/// not active"). iOS lets no app read which Focus is on, so two Shortcuts personal automations run these: Sleep or Do Not
/// Disturb turns on -> Creator Resting; turns off -> Creator Awake. The toggle in The house still overrides it.
struct CreatorAwakeIntent: AppIntent {
    static let title: LocalizedStringResource = "Creator Awake"
    static let description: IntentDescription? = "Sets the Creator Signal to awake: the site goes light. Run it when Sleep or Do Not Disturb turns off."
    static let supportedModes: IntentModes = .background

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        try await setCreator("awake")
        return .result(dialog: "The creator is awake.")
    }
}

struct CreatorRestingIntent: AppIntent {
    static let title: LocalizedStringResource = "Creator Resting"
    static let description: IntentDescription? = "Sets the Creator Signal to resting: the site goes dark. Run it when Sleep or Do Not Disturb turns on."
    static let supportedModes: IntentModes = .background

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        try await setCreator("asleep")
        return .result(dialog: "The creator is resting.")
    }
}

/// The same call the toggle in The house makes (HouseState.setCreator).
@MainActor private func setCreator(_ status: String) async throws {
    await AppModel.shared.restoreIfNeeded()
    _ = try await Console.post("api/pldev/x/creator", ["status": status], model: AppModel.shared)
}
