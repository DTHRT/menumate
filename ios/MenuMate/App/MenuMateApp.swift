import SwiftUI

@main
struct MenuMateApp: App {
    @State private var appState = AppState()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            Group {
                if !MascotCharacter.canChoose || appState.hasChosenMascot {
                    RootTabView(appState: appState)
                        .transition(.opacity.combined(with: .scale(scale: 0.98)))
                } else {
                    MascotPickerView(appState: appState, isFirstLaunch: true)
                        .transition(.opacity)
                }
            }
            .animation(.spring(response: 0.45, dampingFraction: 0.85), value: appState.hasChosenMascot)
            .tint(Theme.green)
            .preferredColorScheme(.light)
            .task {
                await appState.bootstrapIfNeeded()
            }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                Task { await appState.retryFailedLoad() }
            }
        }
    }
}

struct RootTabView: View {
    @Bindable var appState: AppState
    @State private var dishSheetDetent: PresentationDetent = .large

    private static let chatDishDetent: PresentationDetent = .fraction(0.86)

    var body: some View {
        TabView(selection: $appState.selectedTab) {
            ChatView(appState: appState)
                .id(appState.activeChatID)
                .tabItem {
                    Label(appState.selectedMascot.displayName, systemImage: "bubble.left")
                }
                .tag(AppTab.chat)

            DiaryView(appState: appState)
                .tabItem {
                    Label(L10n.t("Diary", ru: "Дневник", ko: "일기"), systemImage: "book.pages")
                }
                .tag(AppTab.diary)

            TasteProfileView(appState: appState)
                .tabItem {
                    Label(L10n.t("Settings", ru: "Настройки", ko: "설정"), systemImage: "gearshape")
                }
                .tag(AppTab.taste)
        }
        .onChange(of: appState.dishSheet?.id) { _, id in
            if id == nil {
                dishSheetDetent = appState.selectedTab == .chat ? Self.chatDishDetent : .large
            }
        }
        .onChange(of: appState.selectedTab, initial: true) {
            dishSheetDetent = appState.selectedTab == .chat ? Self.chatDishDetent : .large
        }
        .sheet(item: $appState.dishSheet) { selection in
            DishDetailSheet(
                selection: selection,
                mascot: appState.selectedMascot,
                allergies: appState.userAllergies,
                diet: appState.profile?.diet,
                canOrder: appState.isScanVerified(selection.scan.id),
                onChoose: { chosenDish in
                    Task { await appState.chooseDish(from: selection, resolvedDish: chosenDish) }
                },
                onServe: { dish in
                    appState.dishSheet = nil
                    appState.showServer = ShowServerSelection(
                        dish: dish,
                        language: selection.scan.result.restaurantLanguage
                    )
                }
            )
            .presentationDetents(
                appState.selectedTab == .chat ? [Self.chatDishDetent, .large] : [.large],
                selection: $dishSheetDetent
            )
            .presentationContentInteraction(.resizes)
            .presentationDragIndicator(.visible)
        }
        .fullScreenCover(item: $appState.showServer) { selection in
            ShowServerView(
                items: selection.items,
                language: selection.language,
                allergies: appState.userAllergies
            )
        }
        .sheet(isPresented: $appState.showAuthSheet) {
            AuthSheet(appState: appState)
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $appState.showMascotPicker) {
            if MascotCharacter.canChoose {
                MascotPickerView(appState: appState, isFirstLaunch: false)
                    .presentationDetents([.large])
            }
        }
        .overlay {
            if appState.showMenuPhotoSheet {
                let chatID = appState.activeChatID
                MenuPhotoAttachmentOverlay(
                    isPresented: $appState.showMenuPhotoSheet,
                    onImagePicked: { image in
                        Task {
                            guard appState.activeChatID == chatID else { return }
                            await appState.scanMenu(image: image)
                        }
                    },
                    onSampleMenu: {
                        Task {
                            guard appState.activeChatID == chatID else { return }
                            await appState.scanSampleMenu()
                        }
                    }
                )
                .zIndex(999)
            }
        }
    }
}
