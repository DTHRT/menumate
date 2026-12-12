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
    private(set) var activeChatID = UUID()
    private var chatGeneration = UUID()
    private var savedChats: [StoredChat] = []

    // ChatGPT-style character-by-character streaming state
    var streamingMessageId: String?
    var streamingText: String = ""
    private var streamTask: Task<Void, Never>?

    // Diary
    var scans: [ScanRecord] = []
    var orders: [OrderRecord] = []
    var isLoadingDiary = false

    // Mascot selection (persisted in UserDefaults)
    private var savedMascot: MascotCharacter = {
        if let raw = UserDefaults.standard.string(forKey: "menumate-mascot-v1"),
           let char = MascotCharacter(rawValue: raw) {
            return char
        }
        return .mochi
    }()
    var selectedMascot: MascotCharacter {
        MascotCharacter.available.contains(savedMascot) ? savedMascot : .mochi
    }
    var hasChosenMascot: Bool = UserDefaults.standard.bool(forKey: "menumate-mascot-chosen-v1")
    var showMascotPicker = false

    // Active sheets
    var dishSheet: DishSheetSelection?
    var showServer: ShowServerSelection?
    var showAuthSheet = false
    var showMenuPhotoSheet = false

    func selectMascot(_ mascot: MascotCharacter) {
        guard MascotCharacter.available.contains(mascot) else { return }
        savedMascot = mascot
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

    private struct LegacyChat: Codable {
        let messages: [ChatMessage]
        let context: ChatContext
    }

    private struct StoredChat: Codable, Identifiable {
        let id: UUID
        let messages: [ChatMessage]
        let context: ChatContext

        @MainActor var title: String {
            if let text = messages.first(where: { $0.role == .user && $0.text != nil })?.text {
                return text
            }
            if messages.contains(where: { $0.imageJPEG != nil || $0.scan != nil }) {
                return L10n.t("Menu photo", ru: "Фото меню", ko: "메뉴 사진")
            }
            return L10n.t("New chat", ru: "Новый чат", ko: "새 채팅")
        }
    }

    private struct ChatArchive: Codable {
        let activeID: UUID
        let chats: [StoredChat]
    }

    var chatHistory: [(id: UUID, title: String)] {
        savedChats.filter { $0.id != activeChatID }.map { ($0.id, $0.title) }
    }

    private func archiveURL(for userId: String) -> URL {
        URL.applicationSupportDirectory.appending(path: "menumate-chats-\(userId).json")
    }

    private func persistChat(generation: UUID? = nil) {
        guard onboardingStep == 3, let userId = session?.user.id,
              generation == nil || generation == chatGeneration else { return }
        if messages.contains(where: { $0.role == .user }) {
            savedChats.removeAll { $0.id == activeChatID }
            savedChats.insert(StoredChat(id: activeChatID, messages: messages, context: chatContext), at: 0)
        }
        do {
            let url = archiveURL(for: userId)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(ChatArchive(activeID: activeChatID, chats: savedChats))
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            UserDefaults.standard.removeObject(forKey: "menumate-chat-v1-\(userId)")
        } catch {
            errorBanner = L10n.t("Could not save chat history.", ru: "Не удалось сохранить историю чатов.", ko: "채팅 기록을 저장할 수 없습니다.")
        }
    }

    private func loadPersistedChats(for userId: String) {
        let url = archiveURL(for: userId)
        if FileManager.default.fileExists(atPath: url.path) {
            do {
                let archive = try JSONDecoder().decode(ChatArchive.self, from: Data(contentsOf: url))
                savedChats = archive.chats
                activateChat(archive.chats.first { $0.id == archive.activeID }, id: archive.activeID)
            } catch {
                errorBanner = L10n.t("Could not load chat history.", ru: "Не удалось загрузить историю чатов.", ko: "채팅 기록을 불러올 수 없습니다.")
            }
        } else if let data = UserDefaults.standard.data(forKey: "menumate-chat-v1-\(userId)"),
                  let legacy = try? JSONDecoder().decode(LegacyChat.self, from: data) {
            activateChat(StoredChat(id: UUID(), messages: legacy.messages, context: legacy.context))
            persistChat()
        }
    }

    private func resetChatActivity() {
        chatGeneration = UUID()
        streamTask?.cancel()
        streamTask = nil
        streamingMessageId = nil
        streamingText = ""
        busyLabel = nil
        errorBanner = nil
    }

    private func activateChat(_ chat: StoredChat?, id: UUID = UUID()) {
        resetChatActivity()
        dishSheet = nil
        showServer = nil
        showMenuPhotoSheet = false
        activeChatID = chat?.id ?? id
        messages = chat?.messages ?? [welcomeBackMessage()]
        chatContext = chat?.context ?? ChatContext()
    }

    // MARK: - Bootstrap

    func bootstrapIfNeeded() async {
        guard !didBootstrap else { return }
        didBootstrap = true
        await reloadSessionAndState()
    }

    func reloadSessionAndState() async {
        resetChatActivity()
        let generation = chatGeneration
        do {
            let sess = try await client.ensureSession()
            guard generation == chatGeneration else { return }
            let loadedProfile = try await client.getProfile(userId: sess.user.id)
            guard generation == chatGeneration else { return }
            self.session = sess
            self.profile = loadedProfile
            savedChats = []

            if loadedProfile == nil {
                self.onboardingStep = 0
                let q = TasteOptions.firstOnboardingQuestion(for: selectedMascot)
                self.messages = [ChatMessage(role: .assistant, text: q.text, quickReplies: q.quick, mood: .happy)]
                self.chatContext = ChatContext()
            } else {
                self.onboardingStep = 3
                activateChat(nil)
                loadPersistedChats(for: sess.user.id)
            }
            await loadDiary()
        } catch {
            guard generation == chatGeneration else { return }
            errorBanner = error.localizedDescription
        }
    }

    private func sampleMenuQuickReply() -> String {
        L10n.t("Try a sample Korean menu", ru: "Попробовать пример корейского меню", ko: "샘플 한국 메뉴 체험하기")
    }

    private func otherOptionsQuickReply() -> String {
        L10n.t("Other options", ru: "Другие варианты", ko: "다른 메뉴 보기")
    }

    private func soupQuickReply() -> String {
        L10n.t("Soup", ru: "Суп", ko: "국물 요리")
    }

    private func normalizedRepickRequest(_ raw: String, userMessage: String) -> String {
        let candidates = [raw, userMessage].map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        let genericOtherSet: Set<String> = [
            "other options", "other", "other dishes", "different", "different dishes",
            "different options", "more options", "something else",
            "другие варианты", "другие", "другие блюда", "другое",
            "ещё варианты", "еще варианты", "покажи другое", "что-нибудь другое",
            "다른 메뉴 보기", "다른 메뉴", "다른 옵션", "다른 요리",
        ]
        if candidates.contains(where: { genericOtherSet.contains($0) }) {
            return "different dishes"
        }
        if candidates.contains(where: { $0 == "국물 요리" || $0 == "국물" || $0 == "수프" }) {
            return "soup"
        }
        return raw
    }

    private func localizedRepickIntro(_ intro: String?, noMatches: Bool, fallbackReply: String) -> String {
        let trimmed = intro?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if noMatches {
            if trimmed.isEmpty || trimmed.lowercased().hasPrefix("no ") {
                return L10n.t(
                    "No other recommendations from this menu — check the full menu below.",
                    ru: "Других рекомендаций по этому меню нет — посмотри полное меню ниже.",
                    ko: "이 메뉴에서 추가 추천이 없어요 — 아래 전체 메뉴를 확인해 주세요."
                )
            }
            return trimmed
        }
        if trimmed.isEmpty || trimmed == "Other picks from this menu" {
            return L10n.t(
                "Other picks from this menu",
                ru: "Другие подходящие блюда из этого меню",
                ko: "이 메뉴의 다른 추천 요리예요"
            )
        }
        return trimmed
    }

    private func welcomeBackMessage() -> ChatMessage {
        ChatMessage(
            role: .assistant,
            text: L10n.t(
                "Ready whenever you are. Snap a menu 📸",
                ru: "Готов помочь! Сфотографируй меню 📸",
                ko: "준비됐어! 메뉴판을 찍어줘 📸"
            ),
            quickReplies: [sampleMenuQuickReply()],
            mood: .happy
        )
    }

    /// Appends an assistant message and streams its text character-by-character like ChatGPT.
    func appendAssistantMessage(_ message: ChatMessage, stream: Bool = true) async {
        streamTask?.cancel()
        streamTask = nil
        messages.append(message)

        guard stream, let fullText = message.text, !fullText.isEmpty else {
            streamingMessageId = nil
            streamingText = ""
            return
        }

        streamingMessageId = message.id
        streamingText = ""

        let chars = Array(fullText)
        // Adaptive crisp pacing: ~14ms per step, 1-2 chars per tick so short replies finish in ~0.6-1.1s
        let stepSize = chars.count > 160 ? 2 : 1
        let delayMs: UInt64 = chars.count > 120 ? 11 : 16

        let task = Task { @MainActor in
            var idx = 0
            while idx < chars.count {
                if Task.isCancelled { break }
                let end = min(idx + stepSize, chars.count)
                streamingText.append(contentsOf: chars[idx..<end])
                idx = end
                try? await Task.sleep(for: .milliseconds(delayMs))
            }
            if streamingMessageId == message.id {
                streamingText = fullText
                streamingMessageId = nil
            }
        }
        streamTask = task
        await task.value
    }

    func refreshLocalizedChrome() {
        // Re-localize an untouched welcome or first onboarding message when the user switches UI language.
        guard messages.count == 1, messages[0].role == .assistant, messages[0].scan == nil else { return }
        if onboardingStep == 0 {
            let q = TasteOptions.firstOnboardingQuestion(for: selectedMascot)
            messages[0] = ChatMessage(role: .assistant, text: q.text, quickReplies: q.quick, mood: .happy)
        } else if onboardingStep == 3 {
            messages[0] = welcomeBackMessage()
            persistChat()
        }
    }

    func startNewChat() {
        guard onboardingStep == 3 else { return }
        persistChat()
        activateChat(nil)
        persistChat()
    }

    func openChat(_ id: UUID) {
        guard onboardingStep == 3, id != activeChatID,
              let chat = savedChats.first(where: { $0.id == id }) else { return }
        persistChat()
        activateChat(chat)
        persistChat()
    }

    // MARK: - Chat Flow

    func sendMessage(_ rawText: String) async {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, onboardingStep >= 0, busyLabel == nil else { return }
        let generation = chatGeneration
        errorBanner = nil

        clearQuickReplies()
        messages.append(ChatMessage(role: .user, text: text))

        if onboardingStep >= 0 && onboardingStep < 2 {
            onboardingStep += 1
            let nextQ = TasteOptions.onboardingQuestion(at: onboardingStep, for: selectedMascot)
            await appendAssistantMessage(
                ChatMessage(role: .assistant, text: nextQ.text, quickReplies: nextQ.quick, mood: .happy)
            )
            return
        }

        busyLabel = onboardingStep == 2
            ? L10n.t("Saving your taste…", ru: "Сохраняю предпочтения…", ko: "취향 저장 중…")
            : L10n.t("Thinking…", ru: "Думаю…", ko: "생각 중…")
        persistChat()

        do {
            let history = messages.compactMap { msg -> (ChatRole, String)? in
                guard let t = msg.text, !t.isEmpty else { return nil }
                return (msg.role, t)
            }

            if onboardingStep == 2 {
                let res = try await client.invokeChat(task: "onboard", messages: history, context: chatContext)
                guard generation == chatGeneration else { return }
                guard res.profileSaved, let uid = session?.user.id else {
                    throw SupabaseError.serverError(L10n.t("Your preferences weren’t saved. Please try again.", ru: "Не удалось сохранить предпочтения. Попробуйте снова.", ko: "취향을 저장하지 못했습니다. 다시 시도하세요."))
                }
                let updatedProfile = try await client.getProfile(userId: uid)
                guard generation == chatGeneration else { return }
                guard let updatedProfile else {
                    throw SupabaseError.serverError(L10n.t("Could not verify saved preferences. Please try again.", ru: "Не удалось проверить сохранённые предпочтения. Попробуйте снова.", ko: "저장된 취향을 확인하지 못했습니다. 다시 시도하세요."))
                }
                self.profile = updatedProfile
                onboardingStep = 3
                busyLabel = nil
                Haptics.success()
                await appendAssistantMessage(
                    ChatMessage(
                        role: .assistant,
                        text: "✅ \(res.reply)",
                        quickReplies: [sampleMenuQuickReply()],
                        mood: .celebrate
                    )
                )
                persistChat(generation: generation)
            } else {
                let res = try await client.invokeChat(task: "chat", messages: history, context: chatContext)
                guard generation == chatGeneration else { return }
                if res.profileSaved, let uid = session?.user.id {
                    let updatedProfile = try? await client.getProfile(userId: uid)
                    guard generation == chatGeneration else { return }
                    if let updatedProfile { self.profile = updatedProfile }
                }

                if let repick = res.repick, !repick.isEmpty, let scanId = chatContext.scanId {
                    busyLabel = L10n.t("Picking new dishes…", ru: "Подбираю другие блюда…", ko: "다른 요리 고르는 중…")
                    let normalizedRequest = normalizedRepickRequest(repick, userMessage: text)
                    let rec = try await client.invokeRepick(
                        scanId: scanId,
                        requestText: normalizedRequest,
                        message: text,
                        exclude: chatContext.shown ?? []
                    )
                    guard generation == chatGeneration else { return }
                    guard let newScanId = rec.scanId, let result = rec.result else {
                        throw SupabaseError.serverError(
                            L10n.t("Could not pick new dishes.", ru: "Не удалось подобрать другие блюда.", ko: "다른 요리를 고르지 못했습니다.")
                        )
                    }
                    chatContext.dish = nil
                    chatContext.scanId = newScanId
                    chatContext.shown = (chatContext.shown ?? []) + result.topPicks.map(\.index)
                    busyLabel = nil
                    let noMatches = result.topPicks.isEmpty
                    await appendAssistantMessage(
                        ChatMessage(
                            role: .assistant,
                            text: localizedRepickIntro(rec.intro, noMatches: noMatches, fallbackReply: res.reply),
                            scan: ScanPayload(id: newScanId, result: result),
                            quickReplies: noMatches ? nil : [otherOptionsQuickReply()],
                            mood: noMatches ? .warn : .happy
                        )
                    )
                    guard generation == chatGeneration else { return }
                    persistChat()
                    await loadDiary()
                } else {
                    busyLabel = nil
                    let prefix = res.profileSaved
                        ? L10n.t("✅ Updated. ", ru: "✅ Обновлено. ", ko: "✅ 업데이트됨. ")
                        : ""
                    await appendAssistantMessage(
                        ChatMessage(
                            role: .assistant,
                            text: prefix + res.reply,
                            quickReplies: res.quickReplies.isEmpty ? nil : res.quickReplies,
                            mood: .happy
                        )
                    )
                    persistChat(generation: generation)
                }
            }
        } catch {
            guard generation == chatGeneration else { return }
            busyLabel = nil
            errorBanner = error.localizedDescription
        }
    }

    // MARK: - Menu Scanning

    func sendQuickReply(_ reply: String) async {
        if onboardingStep == 3, reply == sampleMenuQuickReply() {
            await scanSampleMenu()
        } else {
            await sendMessage(reply)
        }
    }

    func scanSampleMenu() async {
        guard let data = ImageUtils.sampleMenuJPEG() else {
            errorBanner = L10n.t("Sample menu image not found in app bundle.", ru: "Пример меню не найден в приложении.", ko: "앱에서 샘플 메뉴 이미지를 찾을 수 없습니다.")
            return
        }
        await scanMenu(jpegData: data, isSample: true)
    }

    func scanMenu(image: UIImage) async {
        guard let jpeg = ImageUtils.prepareMenuJPEG(from: image) else {
            errorBanner = L10n.t("Could not process that photo.", ru: "Не удалось обработать это фото.", ko: "사진을 처리할 수 없습니다.")
            return
        }
        await scanMenu(jpegData: jpeg, isSample: false)
    }

    func scanMenu(jpegData: Data, isSample: Bool) async {
        guard onboardingStep == 3, busyLabel == nil else { return }
        let generation = chatGeneration
        errorBanner = nil
        clearQuickReplies()
        messages.append(ChatMessage(role: .user, imageJPEG: jpegData))
        persistChat()

        let statuses = TasteOptions.scanStatuses
        busyLabel = statuses[0]
        let statusTask = Task { @MainActor in
            var idx = 1
            while !Task.isCancelled && generation == chatGeneration {
                try? await Task.sleep(for: .milliseconds(2200))
                guard !Task.isCancelled, generation == chatGeneration else { return }
                self.busyLabel = statuses[idx % statuses.count]
                idx += 1
            }
        }
        defer { statusTask.cancel() }

        do {
            let sess = try await client.ensureSession()
            guard generation == chatGeneration else { return }
            guard sess.user.id == session?.user.id else { throw SupabaseError.notSignedIn }
            let objectPath = try await client.uploadMenuImage(userId: sess.user.id, jpegData: jpegData)
            guard generation == chatGeneration else { return }
            let rec = try await client.invokeRecommend(path: objectPath, sample: isSample)
            guard generation == chatGeneration else { return }
            guard let scanId = rec.scanId, let result = rec.result else {
                throw SupabaseError.serverError(
                    L10n.t("Empty menu analysis.", ru: "Пустой результат анализа меню.", ko: "메뉴 분석 결과가 비어 있습니다.")
                )
            }
            guard !result.dishes.isEmpty else {
                throw SupabaseError.serverError(L10n.t("No dishes were read. Try a clearer menu photo.", ru: "Не удалось прочитать блюда. Попробуй более чёткое фото меню.", ko: "메뉴 항목을 읽지 못했어요. 더 선명한 사진으로 다시 시도해 주세요."))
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
            let pickCount = result.topPicks.count
            let scanSummary = pickCount == 0
                ? L10n.t(
                    "**Menu items: \(result.dishes.count)**\(langPart) — no recommendations. Check the full menu below.",
                    ru: "**Позиций в меню: \(result.dishes.count)**\(langPart) — рекомендаций нет. Проверь полное меню ниже.",
                    ko: "**메뉴 항목: \(result.dishes.count)개**\(langPart) — 추천 메뉴가 없어요. 아래 전체 메뉴를 확인해 주세요."
                )
                : L10n.t(
                    "**Menu items: \(result.dishes.count)**\(langPart) — your **top \(pickCount)**",
                    ru: "**Позиций в меню: \(result.dishes.count)**\(langPart) — твои **топ-\(pickCount)**",
                    ko: "**메뉴 항목: \(result.dishes.count)개**\(langPart) — 추천 **TOP \(pickCount)**"
                )
            statusTask.cancel()
            busyLabel = nil
            if risky || pickCount == 0 { Haptics.warning() } else { Haptics.success() }
            await appendAssistantMessage(
                ChatMessage(
                    role: .assistant,
                    text: scanSummary,
                    scan: ScanPayload(id: scanId, result: result),
                    quickReplies: [otherOptionsQuickReply(), soupQuickReply()],
                    mood: (risky || pickCount == 0) ? .warn : .celebrate
                )
            )
            guard generation == chatGeneration else { return }

            let flagged = result.dishes.filter { !$0.matchingAllergens(for: allergies).isEmpty }
            if !flagged.isEmpty {
                let names = flagged.prefix(3).map(\.displayName).joined(separator: ", ") + (flagged.count > 3 ? "…" : "")
                await appendAssistantMessage(
                    ChatMessage(
                        role: .assistant,
                        text: L10n.t(
                            "⚠️ Possible allergens in: **\(names)**. Confirm ingredients with the server.",
                            ru: "⚠️ Возможные аллергены: **\(names)**. Уточни состав у официанта.",
                            ko: "⚠️ 알레르기 유발 성분이 있을 수 있는 메뉴: **\(names)**. 직원에게 재료를 확인해 주세요."
                        ),
                        quickReplies: [otherOptionsQuickReply(), soupQuickReply()],
                        mood: .warn
                    )
                )
            }

            guard generation == chatGeneration else { return }
            persistChat()
            await loadDiary()
        } catch {
            guard generation == chatGeneration else { return }
            statusTask.cancel()
            busyLabel = nil
            errorBanner = error.localizedDescription
        }
    }

    // MARK: - Ordering a Dish

    func chooseDish(from selection: DishSheetSelection, resolvedDish: Dish? = nil) async {
        guard busyLabel == nil, let dish = resolvedDish ?? selection.dish else { return }
        let generation = chatGeneration
        errorBanner = nil
        dishSheet = nil
        selectedTab = .chat

        let extra = ChatContext(
            dish: dish,
            country: selection.scan.result.country,
            language: selection.scan.result.restaurantLanguage,
            scanId: selection.scan.id,
            shown: chatContext.scanId == selection.scan.id ? chatContext.shown : selection.scan.result.topPicks.map(\.index)
        )
        chatContext = extra

        clearQuickReplies()
        messages.append(
            ChatMessage(
                role: .user,
                text: L10n.t(
                    "I'll order \(dish.displayName) (\(dish.originalName)). How do I order it here?",
                    ru: "Закажу \(dish.displayName) (\(dish.originalName)). Как это правильно заказать?",
                    ko: "\(dish.originalName) (\(dish.displayName)) 주문할게요. 여기서 어떻게 주문하면 될까요?"
                )
            )
        )

        busyLabel = L10n.t("Thinking…", ru: "Думаю…", ko: "생각 중…")
        persistChat()

        do {
            let orderSaved: Bool
            do {
                try await client.insertOrder(scanId: selection.scan.id, dish: dish)
                orderSaved = true
            } catch {
                guard generation == chatGeneration else { return }
                orderSaved = false
                errorBanner = L10n.t("Could not save to the diary: \(error.localizedDescription)", ru: "Не удалось сохранить в дневник: \(error.localizedDescription)", ko: "일기에 저장하지 못했습니다: \(error.localizedDescription)")
            }
            guard generation == chatGeneration else { return }
            let history = messages.compactMap { msg -> (ChatRole, String)? in
                guard let t = msg.text, !t.isEmpty else { return nil }
                return (msg.role, t)
            }
            let res = try await client.invokeChat(task: "chat", messages: history, context: extra)
            guard generation == chatGeneration else { return }
            busyLabel = nil
            Haptics.success()
            await appendAssistantMessage(
                ChatMessage(
                    role: .assistant,
                    text: orderSaved ? L10n.t(
                        "Saved to diary 📒\n\n\(res.reply)",
                        ru: "Сохранил в дневник 📒\n\n\(res.reply)",
                        ko: "다이어리에 저장했어요 📒\n\n\(res.reply)"
                    ) : res.reply,
                    quickReplies: res.quickReplies.isEmpty ? nil : res.quickReplies,
                    mood: .celebrate
                )
            )
            guard generation == chatGeneration else { return }
            await appendAssistantMessage(
                ChatMessage(
                    role: .assistant,
                    text: L10n.t("Or show your phone 👇", ru: "Или покажи экран официанту 👇", ko: "또는 직원에게 화면을 보여주세요 👇"),
                    mood: .happy,
                    serveDish: dish,
                    serveLang: selection.scan.result.restaurantLanguage
                ),
                stream: false
            )
            persistChat(generation: generation)
            if orderSaved { await loadDiary() }
        } catch {
            guard generation == chatGeneration else { return }
            busyLabel = nil
            errorBanner = [errorBanner, error.localizedDescription].compactMap { $0 }.joined(separator: "\n")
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
        let userID = session?.user.id
        isLoadingDiary = true
        defer { isLoadingDiary = false }
        do {
            async let s = client.fetchScans(limit: 20)
            async let o = client.fetchOrders(limit: 30)
            let (fetchedScans, fetchedOrders) = try await (s, o)
            guard userID == session?.user.id else { return }
            self.scans = fetchedScans
            self.orders = fetchedOrders
        } catch {
            // Non-fatal
        }
    }

    // MARK: - Profile

    func saveProfile(_ updated: Profile) async throws {
        let generation = chatGeneration
        let sess = try await client.ensureSession()
        var row = updated
        row.id = sess.user.id
        try await client.upsertProfile(row)
        guard generation == chatGeneration else { return }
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
        if session?.user.id != sess.user.id { resetAccountState() }
        self.session = sess
        showAuthSheet = false
        await reloadSessionAndState()
    }

    func signIn(email: String, password: String) async throws {
        let sess = try await client.signIn(email: email, password: password)
        if session?.user.id != sess.user.id { resetAccountState() }
        self.session = sess
        showAuthSheet = false
        await reloadSessionAndState()
    }

    func signOutAndRestartGuest() async {
        resetAccountState()
        await client.signOut()
        await reloadSessionAndState()
    }

    private func resetAccountState() {
        activateChat(nil)
        savedChats = []
        session = nil
        profile = nil
        scans = []
        orders = []
        messages = []
        onboardingStep = -1
    }

    private func clearQuickReplies() {
        for idx in messages.indices {
            messages[idx].quickReplies = nil
        }
    }
}
