import AppIntents

/// Lets Shortcuts and Siri fetch new weigh-ins and write them to Health without
/// opening the app. Meant for an automation such as "When I open Health".
struct SyncReadingsIntent: AppIntent {
    static let title: LocalizedStringResource = "Sync Weigh-Ins"
    static let description = IntentDescription(
        "Fetches new readings from your YourOwnWeigh server and writes them to Apple Health."
    )
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let model = AppModel.shared
        guard model.isConfigured else {
            return .result(dialog: "Open YourOwnWeigh and connect to your server first.")
        }
        await model.sync()
        if case .failed(let message) = model.syncState {
            return .result(dialog: "\(message)")
        }
        return .result(dialog: "Weigh-ins are up to date.")
    }
}

struct YourOwnWeighShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SyncReadingsIntent(),
            phrases: ["Sync weigh-ins in \(.applicationName)", "Sync my weight with \(.applicationName)"],
            shortTitle: "Sync Weigh-Ins",
            systemImageName: "arrow.triangle.2.circlepath"
        )
    }
}
