import SwiftUI

@main
struct MenuMateApp: App {
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            RootTabView(appState: appState)
                .tint(Theme.orange)
                .task {
                    await appState.bootstrapIfNeeded()
                }
        }
    }
}

struct RootTabView: View {
    @Bindable var appState: AppState

    var body: some View {
        TabView(selection: $appState.selectedTab) {
            ChatView(appState: appState)
                .tabItem {
                    Label("Mandu", systemImage: "bubble.left.and.bubble.right.fill")
                }
                .tag(AppTab.chat)

            DiaryView(appState: appState)
                .tabItem {
                    Label("Diary", systemImage: "book.closed.fill")
                }
                .tag(AppTab.diary)

            TasteProfileView(appState: appState)
                .tabItem {
                    Label("My Taste", systemImage: "slider.horizontal.3")
                }
                .tag(AppTab.taste)
        }
        .sheet(item: $appState.dishSheet) { selection in
            DishDetailSheet(
                selection: selection,
                allergies: appState.userAllergies,
                onChoose: {
                    Task { await appState.chooseDish(from: selection) }
                },
                onServe: { dish in
                    appState.dishSheet = nil
                    appState.showServer = ShowServerSelection(
                        dish: dish,
                        language: selection.scan.result.restaurantLanguage
                    )
                }
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .fullScreenCover(item: $appState.showServer) { selection in
            ShowServerView(
                dish: selection.dish,
                language: selection.language,
                allergies: appState.userAllergies
            )
        }
        .sheet(isPresented: $appState.showAuthSheet) {
            AuthSheet(appState: appState)
                .presentationDetents([.medium, .large])
        }
    }
}
