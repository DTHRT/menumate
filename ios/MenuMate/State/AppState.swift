import Foundation
import Observation
import UIKit

enum AppTab: Hashable {
    case chat
    case diary
    case taste
}

@MainActor
@Observable
final class AppState {
    var selectedTab: AppTab = .chat
    var session: SupabaseSession?
    var profile: Profile?
    var messages: [ChatMessage] = []
    var chatContext = ChatContext()
    var onboardingStep: Int = -1 // 0..2 = onboarding questions, 3 = ready
    var busyLabel: String?
    var errorBanner: String?

    // Diary
    var scans: [ScanRecord] = []
    var orders: [OrderRecord] = []
    var isLoadingDiary = false

    // Mascot selection (persisted in UserDefaults)
    var selectedMascot: MascotCharacter = {
        if let raw = UserDefaults.standard.string(forKey: "menumate-mascot-v1"),
           let char = MascotCharacter(rawValue: raw) {
            return char
        }
        return .bao
    }()
    var hasChosenMascot: Bool = UserDefaults.standard.bool(forKey: "menumate-mascot-chosen-v1")
    var showMascotPicker = false

    // Active sheets
    var dishSheet: DishSheetSelection?
    var showServer: ShowServerSelection?
    var showAuthSheet = false

    func selectMascot(_ mascot: MascotCharacter) {
        selectedMascot = mascot
        hasChosenMascot = true
        UserDefaults.standard.set(mascot.rawValue, forKey: "menumate-mascot-v1")
        UserDefaults.standard.set(true, forKey: "menumate-mascot-chosen-v1")

        // Refresh greeting if user hasn't answered onboarding yet
        if onboardingStep == 0, messages.count == 1, messages[0].role == .assistant {
            let q = TasteOptions.firstOnboardingQuestion(for: mascot)
            messages[0].text = q.text
        }
    }

    private var didBootstrap = false
    private let client = SupabaseClient.shared

    var isGuest: Bool {
        session?.user.isGuest ?? true
    }

    var userAllergies: [String] {
        profile?.allergies ?? []
    }

    // MARK: - Persistence

    private struct StoredChat: Codable {
        let messages: [ChatMessage]
        let context: ChatContext
    }

    private func chatStoreKey(for userId: String) -> String {
        "menumate-chat-v1-\(userId)"
    }

    private func persistChat() {
        guard onboardingStep == 3, let userId = session?.user.id else { return }
        let trimmed = messages.suffix(40).map { msg -> ChatMessage in
            var copy = msg
            if let data = copy.imageJPEG, data.count > 250_000 {
                copy.imageJPEG = nil
            }
            return copy
        }
        if let data = try? JSONEncoder().encode(StoredChat(messages: trimmed, context: chatContext)) {
            UserDefaults.standard.set(data, forKey: chatStoreKey(for: userId))
        }
    }

    private func loadPersistedChat(for userId: String) -> StoredChat? {
        guard let data = UserDefaults.standard.data(forKey: chatStoreKey(for: userId)) else { return nil }
        return try? JSONDecoder().decode(StoredChat.self, from: data)
    }

    private func clearPersistedChat(for userId: String?) {
        guard let userId else { return }
        UserDefaults.standard.removeObject(forKey: chatStoreKey(for: userId))
    }

    // MARK: - Bootstrap

    func bootstrapIfNeeded() async {
        guard !didBootstrap else { return }
        didBootstrap = true
        await reloadSessionAndState()
    }

    func reloadSessionAndState() async {
        do {
            let sess = try await client.ensureSession()
            self.session = sess
            let loadedProfile = try await client.getProfile(userId: sess.user.id)
            self.profile = loadedProfile

            if loadedProfile == nil {
                clearPersistedChat(for: sess.user.id)
                self.onboardingStep = 0
                let q = TasteOptions.firstOnboardingQuestion(for: selectedMascot)
                self.messages = [ChatMessage(role: .assistant, text: q.text, quickReplies: q.quick, mood: .happy)]
                self.chatContext = ChatContext()
            } else {
                self.onboardingStep = 3
                if let saved = loadPersistedChat(for: sess.user.id), !saved.messages.isEmpty {
                    self.messages = saved.messages
                    self.chatContext = saved.context
                } else {
                    self.messages = [welcomeBackMessage()]
                    self.chatContext = ChatContext()
                }
            }
            await loadDiary()
        } catch {
            self.messages = [
                ChatMessage(role: .assistant, text: "⚠️ \(error.localizedDescription)", mood: .warn)
            ]
        }
    }

    private func welcomeBackMessage() -> ChatMessage {
        ChatMessage(
            role: .assistant,
            text: "Welcome back! 👋 I remember your taste.\n\n📸 **Snap or attach a photo of a menu** and I'll pick your top 3. You can also tell me anytime if your preferences change.",
            quickReplies: ["Try a sample Korean menu"],
            mood: .happy
        )
    }

    func startNewChat() {
        clearPersistedChat(for: session?.user.id)
        chatContext = ChatContext()
        if profile == nil {
            onboardingStep = 0
            let q = TasteOptions.firstOnboardingQuestion(for: selectedMascot)
            messages = [ChatMessage(role: .assistant, text: q.text, quickReplies: q.quick, mood: .happy)]
        } else {
            onboardingStep = 3
            messages = [welcomeBackMessage()]
            persistChat()
        }
    }

    // MARK: - Chat Flow

    func sendMessage(_ rawText: String) async {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, busyLabel == nil else { return }

        if onboardingStep == 3, text.localizedCaseInsensitiveContains("sample korean menu") {
            await scanSampleMenu()
            return
        }

        clearQuickReplies()
        messages.append(ChatMessage(role: .user, text: text))

        if onboardingStep >= 0 && onboardingStep < 2 {
            onboardingStep += 1
            let nextQ = TasteOptions.onboardingQuestions[onboardingStep]
            try? await Task.sleep(for: .milliseconds(300))
            messages.append(ChatMessage(role: .assistant, text: nextQ.text, quickReplies: nextQ.quick, mood: .happy))
            return
        }

        busyLabel = onboardingStep == 2 ? "Saving your taste…" : "Thinking…"
        defer { busyLabel = nil }

        do {
            let history = messages.compactMap { msg -> (ChatRole, String)? in
                guard let t = msg.text, !t.isEmpty else { return nil }
                return (msg.role, t)
            }

            if onboardingStep == 2 {
                let res = try await client.invokeChat(task: "onboard", messages: history, context: chatContext)
                if res.profileSaved, let uid = session?.user.id {
                    self.profile = try? await client.getProfile(userId: uid)
                }
                onboardingStep = 3
                Haptics.success()
                messages.append(
                    ChatMessage(
                        role: .assistant,
                        text: "✅ \(res.reply)\n\n💡 **You can change your preferences anytime** — just tell me here, e.g. \"I'm vegetarian now\".",
                        quickReplies: ["Try a sample Korean menu"],
                        mood: .celebrate
                    )
                )
                persistChat()
            } else {
                let res = try await client.invokeChat(task: "chat", messages: history, context: chatContext)
                if res.profileSaved, let uid = session?.user.id {
                    self.profile = try? await client.getProfile(userId: uid)
                }

                if let repick = res.repick, !repick.isEmpty, let scanId = chatContext.scanId {
                    busyLabel = "Picking new dishes…"
                    let rec = try await client.invokeRepick(
                        scanId: scanId,
                        requestText: repick,
                        message: text,
                        exclude: chatContext.shown ?? []
                    )
                    guard let newScanId = rec.scanId, let result = rec.result else {
                        throw SupabaseError.serverError("Could not pick new dishes.")
                    }
                    chatContext.dish = nil
                    chatContext.scanId = newScanId
                    chatContext.shown = (chatContext.shown ?? []) + result.topPicks.map(\.index)
                    messages.append(
                        ChatMessage(
                            role: .assistant,
                            text: rec.intro ?? res.reply,
                            scan: ScanPayload(id: newScanId, result: result),
                            quickReplies: ["Show me other options"],
                            mood: .happy
                        )
                    )
                    persistChat()
                    await loadDiary()
                } else {
                    let prefix = res.profileSaved ? "✅ Preferences updated.\n\n" : ""
                    messages.append(
                        ChatMessage(
                            role: .assistant,
                            text: prefix + res.reply,
                            quickReplies: res.quickReplies.isEmpty ? nil : res.quickReplies,
                            mood: .happy
                        )
                    )
                    persistChat()
                }
            }
        } catch {
            messages.append(
                ChatMessage(
                    role: .assistant,
                    text: "⚠️ \(error.localizedDescription). Please try again.",
                    mood: .warn
                )
            )
        }
    }

    // MARK: - Menu Scanning

    func scanSampleMenu() async {
        guard let data = ImageUtils.sampleMenuJPEG() else {
            messages.append(ChatMessage(role: .assistant, text: "⚠️ Sample menu image not found in app bundle.", mood: .warn))
            return
        }
        await scanMenu(jpegData: data, isSample: true)
    }

    func scanMenu(image: UIImage) async {
        guard let jpeg = ImageUtils.prepareMenuJPEG(from: image) else {
            messages.append(ChatMessage(role: .assistant, text: "⚠️ Could not process that photo.", mood: .warn))
            return
        }
        await scanMenu(jpegData: jpeg, isSample: false)
    }

    func scanMenu(jpegData: Data, isSample: Bool) async {
        guard busyLabel == nil else { return }
        clearQuickReplies()
        messages.append(ChatMessage(role: .user, imageJPEG: jpegData))

        let statusTask = Task { @MainActor in
            var idx = 0
            while !Task.isCancelled {
                self.busyLabel = TasteOptions.scanStatuses[idx % TasteOptions.scanStatuses.count]
                idx += 1
                try? await Task.sleep(for: .milliseconds(2200))
            }
        }
        defer {
            statusTask.cancel()
            busyLabel = nil
        }

        do {
            let sess = try await client.ensureSession()
            self.session = sess
            let objectPath = try await client.uploadMenuImage(userId: sess.user.id, jpegData: jpegData)
            let rec = try await client.invokeRecommend(path: objectPath, sample: isSample)
            guard let scanId = rec.scanId, let result = rec.result else {
                throw SupabaseError.serverError("Empty menu analysis.")
            }

            let allergies = userAllergies
            let risky = result.topPicks.contains { pick in
                guard pick.index >= 0 && pick.index < result.dishes.count else { return false }
                return !result.dishes[pick.index].matchingAllergens(for: allergies).isEmpty
            }

            chatContext = ChatContext(
                dish: nil,
                country: result.country,
                language: result.restaurantLanguage,
                scanId: scanId,
                shown: result.topPicks.map(\.index)
            )

            let langPart = result.restaurantLanguage.map { " (\($0))" } ?? ""
            if risky { Haptics.warning() } else { Haptics.success() }
            messages.append(
                ChatMessage(
                    role: .assistant,
                    text: "I read **\(result.dishes.count) dishes**\(langPart). Here are my **top \(result.topPicks.count) for you** 👇 Tap a card for details.",
                    scan: ScanPayload(id: scanId, result: result),
                    quickReplies: ["Show me other options", "I want a soup 🍲"],
                    mood: risky ? .warn : .celebrate
                )
            )

            let flagged = result.dishes.filter { !$0.matchingAllergens(for: allergies).isEmpty }
            if !flagged.isEmpty {
                let names = flagged.prefix(3).map(\.englishName).joined(separator: ", ") + (flagged.count > 3 ? "…" : "")
                let plural = flagged.count > 1 ? "es" : ""
                messages.append(
                    ChatMessage(
                        role: .assistant,
                        text: "Heads up: **\(flagged.count) dish\(plural)** on this menu may contain your allergens (\(names)). I kept them out of your picks.",
                        quickReplies: ["Show me other options", "I want a soup 🍲"],
                        mood: .warn
                    )
                )
            }

            persistChat()
            await loadDiary()
        } catch {
            messages.append(
                ChatMessage(
                    role: .assistant,
                    text: "⚠️ \(error.localizedDescription)",
                    quickReplies: ["Try a sample Korean menu"],
                    mood: .warn
                )
            )
        }
    }

    // MARK: - Ordering a Dish

    func chooseDish(from selection: DishSheetSelection) async {
        guard let dish = selection.dish else { return }
        dishSheet = nil
        selectedTab = .chat

        Task {
            try? await client.insertOrder(scanId: selection.scan.id, dish: dish)
            await loadDiary()
        }

        let extra = ChatContext(
            dish: dish,
            country: selection.scan.result.country,
            language: selection.scan.result.restaurantLanguage,
            scanId: selection.scan.id,
            shown: chatContext.shown
        )
        chatContext = extra

        clearQuickReplies()
        messages.append(
            ChatMessage(
                role: .user,
                text: "I'll order \(dish.englishName) (\(dish.originalName)). How do I order it here?"
            )
        )

        busyLabel = "Thinking…"
        defer { busyLabel = nil }

        do {
            let history = messages.compactMap { msg -> (ChatRole, String)? in
                guard let t = msg.text, !t.isEmpty else { return nil }
                return (msg.role, t)
            }
            let res = try await client.invokeChat(task: "chat", messages: history, context: extra)
            Haptics.success()
            messages.append(
                ChatMessage(
                    role: .assistant,
                    text: "Great choice — saved to your food diary 📒\n\n\(res.reply)",
                    quickReplies: res.quickReplies.isEmpty ? nil : res.quickReplies,
                    mood: .celebrate
                )
            )
            messages.append(
                ChatMessage(
                    role: .assistant,
                    text: "Or just **show your phone to the server** 👇",
                    mood: .happy,
                    serveDish: dish,
                    serveLang: selection.scan.result.restaurantLanguage
                )
            )
            persistChat()
        } catch {
            messages.append(
                ChatMessage(
                    role: .assistant,
                    text: "⚠️ \(error.localizedDescription)",
                    mood: .warn
                )
            )
        }
    }

    func recordOrderQuick(scanId: String, dish: Dish) async -> Bool {
        do {
            try await client.insertOrder(scanId: scanId, dish: dish)
            await loadDiary()
            return true
        } catch {
            return false
        }
    }

    // MARK: - Diary

    func loadDiary() async {
        isLoadingDiary = true
        defer { isLoadingDiary = false }
        do {
            async let s = client.fetchScans(limit: 20)
            async let o = client.fetchOrders(limit: 30)
            let (fetchedScans, fetchedOrders) = try await (s, o)
            self.scans = fetchedScans
            self.orders = fetchedOrders
        } catch {
            // Non-fatal
        }
    }

    // MARK: - Profile

    func saveProfile(_ updated: Profile) async throws {
        let sess = try await client.ensureSession()
        var row = updated
        row.id = sess.user.id
        try await client.upsertProfile(row)
        self.profile = row
        if onboardingStep < 3 {
            onboardingStep = 3
            messages = [welcomeBackMessage()]
            persistChat()
        }
    }

    // MARK: - Auth Actions

    func signUpOrUpgrade(email: String, password: String) async throws {
        let sess: SupabaseSession
        if let current = session, current.user.isGuest {
            sess = try await client.upgradeAnonymousUser(email: email, password: password)
        } else {
            sess = try await client.signUp(email: email, password: password)
        }
        self.session = sess
        showAuthSheet = false
        await reloadSessionAndState()
    }

    func signIn(email: String, password: String) async throws {
        let sess = try await client.signIn(email: email, password: password)
        self.session = sess
        showAuthSheet = false
        await reloadSessionAndState()
    }

    func signOutAndRestartGuest() async {
        let oldUserId = session?.user.id
        clearPersistedChat(for: oldUserId)
        await client.signOut()
        self.session = nil
        self.profile = nil
        self.scans = []
        self.orders = []
        self.messages = []
        self.chatContext = ChatContext()
        await reloadSessionAndState()
    }

    private func clearQuickReplies() {
        for idx in messages.indices {
            messages[idx].quickReplies = nil
        }
    }
}
