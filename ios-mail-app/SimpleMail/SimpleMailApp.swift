import SwiftUI

@main
struct SimpleMailApp: App {
    @State private var store = MailStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
        }
    }
}

struct RootView: View {
    @Environment(MailStore.self) private var store

    var body: some View {
        if store.account == nil {
            NavigationStack {
                SettingsView(isOnboarding: true)
            }
        } else {
            MailRootView()
        }
    }
}
