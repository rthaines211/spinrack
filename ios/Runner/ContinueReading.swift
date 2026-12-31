import AppIntents

/// "Continue reading", for Siri, the Shortcuts app, Spotlight and the iPhone's
/// Action button. It names no comic, here or in what it says: which one to open
/// is decided in the app (`WidgetLinks`, `lib/services/widgets/widget_links.dart`),
/// which passes over a locked or privately read one.
struct ContinueReadingIntent: AppIntent {
  static let title: LocalizedStringResource = "Continue reading"
  static let description = IntentDescription("Opens the comic you read last, at your page.")

  // iOS 26 has `supportedModes` for this; the lowest here is iOS 17.
  static let openAppWhenRun = true

  @MainActor
  func perform() async throws -> some IntentResult {
    // Kept until Dart listens, when this is what starts the app.
    WidgetBridge.shared.open("spinrack://continue")
    return .result()
  }
}

/// Ready to use without setting anything up. Every phrase must hold the app's
/// name, or the build leaves it out.
struct SpinRackShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: ContinueReadingIntent(),
      phrases: [
        "Continue reading in \(.applicationName)",
        "Continue reading my comic in \(.applicationName)",
        "Keep reading in \(.applicationName)",
        "Open my comic in \(.applicationName)",
      ],
      shortTitle: "Continue reading",
      systemImageName: "book"
    )
  }
}
