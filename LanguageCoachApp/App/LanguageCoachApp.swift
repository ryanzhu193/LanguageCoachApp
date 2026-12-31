import SwiftUI

@main
struct LanguageCoachApp: App {
    @State private var dependencies = AppDependencies()

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(dependencies)
        }
    }
}
