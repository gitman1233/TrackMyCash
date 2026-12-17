import AppIntents

/// То, что вешается на Action Button: показать или скрыть быструю продажу в островке.
struct ToggleQuickSaleIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Быстрая продажа"
    static let description = IntentDescription("Показывает или скрывает быструю продажу в Dynamic Island.")
    static let openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        try await QuickSaleService.toggle()
        return .result()
    }
}

struct TrackMyCashShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ToggleQuickSaleIntent(),
            phrases: [
                "Быстрая продажа в \(.applicationName)",
                "Продажа в \(.applicationName)",
            ],
            shortTitle: "Быстрая продажа",
            systemImageName: "cart.badge.plus"
        )
    }
}
