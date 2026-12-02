import AppIntents

/// Phrases Siri understands. Siri phrases cannot contain free-form numbers or text, so
/// "Log expense" starts the intent and Siri asks "How much?" then "What was it for?".
/// In the Shortcuts app both values can be passed in directly ("Log 12 KM for groceries").
struct FinanceShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogExpenseIntent(),
            phrases: [
                "Log expense in \(.applicationName)",
                "Add expense in \(.applicationName)",
                "Log a spend in \(.applicationName)",
            ],
            shortTitle: "Log expense",
            systemImageName: "plus.circle"
        )
        AppShortcut(
            intent: OpenQuickAddIntent(),
            phrases: ["Open quick add in \(.applicationName)"],
            shortTitle: "Quick add",
            systemImageName: "keyboard"
        )
    }
}
