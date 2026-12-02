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

/// The bedtime way (his 12-02 6:30 AM pick): Settings > Focus > Sleep > Focus Filters > PL DEV > Creator Signal, Resting on.
/// iOS runs this when Sleep starts with his setting, and again when it ends with nothing set, so the site goes light by itself.
/// Only the Focus he adds it to drives it; his phone stays the one writer (pl-cron x/creator).
struct CreatorFocusFilter: SetFocusFilterIntent {
    static let title: LocalizedStringResource = "Creator Signal"
    static let description: IntentDescription? = "Sets the site dark while this Focus is on, and light again when it ends."

    // No default on purpose: iOS re-runs this with the parameters reset when the Focus ends, so nil must mean awake.
    @Parameter(title: "Creator resting while this Focus is on") var resting: Bool?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: resting == true ? "Creator resting" : "Creator awake")
    }

    @MainActor func perform() async throws -> some IntentResult {
        try await setCreator(resting == true ? "asleep" : "awake")
        return .result()
    }
}
