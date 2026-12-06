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
            intent: AddShoppingItemIntent(),
            phrases: [
                "Add to the shopping list in \(.applicationName)",
                "Add to shopping list in \(.applicationName)",
            ],
            shortTitle: "Shopping list",
            systemImageName: "cart.badge.plus"
        )
        AppShortcut(
            intent: MyTasksIntent(),
            phrases: [
                "What is on my to-do in \(.applicationName)",
                "Any tasks for me in \(.applicationName)",
                "What are my tasks in \(.applicationName)",
                "What chores do I have left in \(.applicationName)",
                "What are my chores in \(.applicationName)",
                "What tasks are left in \(.applicationName)",
                "What are my obligations in \(.applicationName)",
                "What do I still have to do in \(.applicationName)",
                "Hi, what do I have left in \(.applicationName)",
            ],
            shortTitle: "My tasks",
            systemImageName: "checklist"
        )
        AppShortcut(
            intent: AddTaskIntent(),
            phrases: [
                "Add a task in \(.applicationName)",
                "Add task for someone in \(.applicationName)",
                "Give someone a task in \(.applicationName)",
            ],
            shortTitle: "Add task",
            systemImageName: "checklist.checked"
        )
        AppShortcut(
            intent: AddChoreIntent(),
            phrases: [
                "Add a chore in \(.applicationName)",
                "Add chore for a child in \(.applicationName)",
                "Give a chore in \(.applicationName)",
            ],
            shortTitle: "Add chore",
            systemImageName: "sparkles"
        )
        AppShortcut(
            intent: CalendarQueryIntent(),
            phrases: [
                "What is on the calendar in \(.applicationName)",
                "What is on the calendar \(\.$day) in \(.applicationName)",
            ],
            shortTitle: "Calendar",
            systemImageName: "calendar"
        )
        AppShortcut(
            intent: ReadShoppingListIntent(),
            phrases: ["What is on the shopping list in \(.applicationName)"],
            shortTitle: "Read shopping list",
            systemImageName: "cart"
        )
        AppShortcut(
            intent: WhatsForDinnerIntent(),
            phrases: ["What is for dinner in \(.applicationName)"],
            shortTitle: "Dinner",
            systemImageName: "fork.knife"
        )
        AppShortcut(
            intent: OpenSayItIntent(),
            phrases: [
                "Say it in \(.applicationName)",
                "Tell \(.applicationName) something",
                "Add by voice in \(.applicationName)",
            ],
            shortTitle: "Say it",
            systemImageName: "mic.fill"
        )
        AppShortcut(
            intent: OpenQuickAddIntent(),
            phrases: ["Open quick add in \(.applicationName)"],
            shortTitle: "Quick add",
            systemImageName: "keyboard"
        )
    }
}
