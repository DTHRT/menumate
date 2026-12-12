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
    private(set) var onboardingReview: Profile?

    // ChatGPT-style character-by-character streaming state
    var streamingMessageId: String?
    var streamingText: String = ""
    private var streamTask: Task<Void, Never>?

    // Diary
    var scans: [ScanRecord] = []
    var orders: [OrderRecord] = []
    var isLoadingDiary = false
    /// The last diary fetch failed, so `scans` / `orders` may not reflect what is stored.
    var diaryLoadFailed = false
    /// Session or profile could not be loaded, so `profile == nil` does not mean "no profile yet".
    var stateLoadFailed = false
    var isRetryingLoad = false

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
    private let ocrBlocksStorageKey = "menumate-ocr-blocks-by-scan-v1"
    private var ocrBlocksByScanId: [String: [OCRTextBlock]] = {
        guard let data = UserDefaults.standard.data(forKey: "menumate-ocr-blocks-by-scan-v1"),
              let decoded = try? JSONDecoder().decode([String: [OCRTextBlock]].self, from: data) else {
            return [:]
        }
        return decoded
    }()

    private func saveOCRBlocks(_ blocks: [OCRTextBlock], for scanId: String) {
        guard !blocks.isEmpty, !scanId.isEmpty else { return }
        ocrBlocksByScanId[scanId] = blocks
        // Keep cache bounded to the most recent 10 scans.
        if ocrBlocksByScanId.count > 10, let firstKey = ocrBlocksByScanId.keys.first, firstKey != scanId {
            ocrBlocksByScanId.removeValue(forKey: firstKey)
        }
        if let data = try? JSONEncoder().encode(ocrBlocksByScanId) {
            UserDefaults.standard.set(data, forKey: ocrBlocksStorageKey)
        }
    }
    private let verifiedScansStorageKey = "menumate-verified-scans-v1"

    private var verifiedScanIds: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: verifiedScansStorageKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: verifiedScansStorageKey) }
    }

    func markScanVerified(_ scanId: String) {
        guard !scanId.isEmpty else { return }
        var ids = verifiedScanIds
        ids.insert(scanId)
        verifiedScanIds = ids
    }

    /// True only for scans created and verified on this device (via OCR grounding or the bundled sample menu).
    /// Legacy scans saved before this update have no local OCR proof and are shown read-only in Diary.
    func isScanVerified(_ scanId: String) -> Bool {
        verifiedScanIds.contains(scanId) || ocrBlocksByScanId[scanId] != nil
    }

    private func unverifiedLegacyScanMessage() -> String {
        L10n.t(
            "This older scan wasn't verified against the menu photo, so it can't be used for a new order. Please retake the menu photo.",
            ru: "Этот старый скан не проверен по тексту фото, поэтому его нельзя использовать для нового заказа. Сфотографируй меню заново.",
            ko: "이 이전 스캔은 메뉴 사진 텍스트와 대조되지 않아 새 주문에 사용할 수 없어요. 메뉴판을 다시 찍어 주세요."
        )
    }

    private let hiddenScansStorageKey = "menumate-hidden-unreliable-scans-v1"

    private var hiddenUnreliableScanIds: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: hiddenScansStorageKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: hiddenScansStorageKey) }
    }

    private func markScanUnreliable(_ scanId: String?) {
        guard let scanId, !scanId.isEmpty else { return }
        var ids = hiddenUnreliableScanIds
        ids.insert(scanId)
        hiddenUnreliableScanIds = ids
    }

    private func serverShownIndices(for picks: [DishPick], grounding: MenuGroundingOutcome) -> [Int] {
        var out = Set(grounding.removedServerIndices)
        for pick in picks {
            if pick.index >= 0 && pick.index < grounding.serverIndexByClientIndex.count {
                out.insert(grounding.serverIndexByClientIndex[pick.index])
            } else {
                out.insert(pick.index)
            }
        }
        return Array(out).sorted()
    }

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

    private func onboardingStoreKey(for userId: String) -> String {
        "menumate-onboarding-pending-v1-\(userId)"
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
            self.session = sess
            let pendingData = UserDefaults.standard.data(forKey: onboardingStoreKey(for: sess.user.id))
            if let pendingData, let pending = try? JSONDecoder().decode([ChatMessage].self, from: pendingData),
               pending.last?.role == .user {
                self.profile = nil
                onboardingStep = 2
                messages = Array(pending.dropLast())
                if let index = messages.indices.last {
                    messages[index].quickReplies = TasteOptions.onboardingQuestion(at: 2, for: selectedMascot).quick
                }
                chatContext = ChatContext()
                prepareOnboardingReview(pending, userId: sess.user.id)
                return
            }
            onboardingReview = nil
            let loadedProfile = try await client.getProfile(userId: sess.user.id)
            guard generation == chatGeneration else { return }
            self.session = sess
            self.profile = loadedProfile
            savedChats = []
            self.stateLoadFailed = false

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
            self.stateLoadFailed = true
            errorBanner = localizedServiceError(error)
        }
    }

    /// Re-runs whichever load failed: the whole session/profile bootstrap, or just the diary.
    func retryFailedLoad() async {
        guard !isRetryingLoad else { return }
        isRetryingLoad = true
        defer { isRetryingLoad = false }
        if stateLoadFailed {
            await reloadSessionAndState()
        } else if diaryLoadFailed {
            await loadDiary()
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

    private func prepareOnboardingReview(_ pending: [ChatMessage], userId: String) {
        let answers = pending.filter { $0.role == .user }.compactMap(\.text)
        let restrictions = TasteOptions.onboardingRestrictions(answers)
        let spiceOptions = TasteOptions.onboardingQuestion(at: 2, for: selectedMascot).quick
        onboardingReview = Profile(
            id: userId,
            spice: answers.last.flatMap { spiceOptions.firstIndex(of: $0) } ?? 1,
            allergies: restrictions.allergies,
            diet: restrictions.diets.count == 1 ? restrictions.diets[0] : "none",
            notes: answers.joined(separator: " | ")
        )
        errorBanner = L10n.t(
            "We couldn't confirm your preferences. Review your allergies and diet in Settings, then save them yourself.",
            ru: "Не удалось подтвердить предпочтения. Проверь аллергии и диету в настройках и сохрани их вручную.",
            ko: "취향을 확인하지 못했어요. 설정에서 알레르기와 식단을 확인한 다음 직접 저장해 주세요."
        )
    }

    func sendMessage(_ rawText: String) async {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, onboardingStep >= 0, busyLabel == nil else { return }
        let generation = chatGeneration
        errorBanner = nil

        let onboardingQuestionIndex = onboardingStep == 2 ? messages.indices.last : nil
        let onboardingQuickReplies = onboardingQuestionIndex.flatMap { messages[$0].quickReplies }
        clearQuickReplies()
        messages.append(ChatMessage(role: .user, text: text))
        let onboardingHistory = onboardingStep == 2 ? messages : []
        let onboardingUserId = onboardingStep == 2 ? session?.user.id : nil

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
                guard let uid = onboardingUserId else { throw SupabaseError.notSignedIn }
                if let data = try? JSONEncoder().encode(onboardingHistory) {
                    UserDefaults.standard.set(data, forKey: onboardingStoreKey(for: uid))
                }
                let res = try await client.invokeChat(task: "onboard", messages: history, context: chatContext)
                guard generation == chatGeneration else { return }
                let answers = onboardingHistory.filter { $0.role == .user }.compactMap(\.text)
                let restrictions = TasteOptions.onboardingRestrictions(answers)
                guard res.profileSaved, !res.reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      let savedProfile = try await client.getProfile(userId: uid),
                      generation == chatGeneration,
                      session?.user.id == uid, onboardingStep == 2,
                      restrictions.allergies.allSatisfy({ savedProfile.allergies.contains($0) }),
                      restrictions.diets.count <= 1,
                      restrictions.diets.allSatisfy({ savedProfile.diet.caseInsensitiveCompare($0) == .orderedSame }),
                      !restrictions.reportsAllergy || !savedProfile.allergies.isEmpty,
                      restrictions.explicitlyNone || !savedProfile.allergies.isEmpty
                        || !["", "none"].contains(savedProfile.diet.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) else {
                    throw SupabaseError.serverError("Unconfirmed profile save")
                }
                self.profile = savedProfile
                onboardingReview = nil
                UserDefaults.standard.removeObject(forKey: onboardingStoreKey(for: uid))
                onboardingStep = 3
                busyLabel = nil
                Haptics.success()
                await appendAssistantMessage(
                    ChatMessage(
                        role: .assistant,
                        text: L10n.t(
                            "✅ Preferences saved. You can review them in Settings or snap a menu 📸",
                            ru: "✅ Предпочтения сохранены. Проверь их в настройках или сфотографируй меню 📸",
                            ko: "✅ 취향을 저장했어요. 설정에서 확인하거나 메뉴판을 찍어 보세요 📸"
                        ),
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
                    guard let newScanId = rec.scanId, let rawRepickResult = rec.result else {
                        throw SupabaseError.serverError(
                            L10n.t("Could not pick new dishes.", ru: "Не удалось подобрать другие блюда.", ko: "다른 요리를 고르지 못했습니다.")
                        )
                    }
                    let cachedBlocks = ocrBlocksByScanId[scanId] ?? []
                    let repickGrounding: MenuGroundingOutcome
                    if cachedBlocks.isEmpty {
                        let identity = Array(0..<rawRepickResult.dishes.count)
                        repickGrounding = MenuGroundingOutcome(
                            result: rawRepickResult,
                            removedDishes: 0,
                            clearedPrices: 0,
                            unreliable: false,
                            serverIndexByClientIndex: identity,
                            removedServerIndices: []
                        )
                    } else {
                        repickGrounding = MenuGroundingVerifier.verify(result: rawRepickResult, ocrBlocks: cachedBlocks)
                    }
                    if repickGrounding.unreliable {
                        markScanUnreliable(newScanId)
                        busyLabel = nil
                        Haptics.warning()
                        await appendAssistantMessage(
                            ChatMessage(
                                role: .assistant,
                                text: unreadableMenuPrompt(),
                                mood: .warn
                            )
                        )
                        persistChat()
                        return
                    }
                    if !cachedBlocks.isEmpty {
                        saveOCRBlocks(cachedBlocks, for: newScanId)
                    }
                    if isScanVerified(scanId) || !cachedBlocks.isEmpty {
                        markScanVerified(newScanId)
                    }
                    let result = filteringUnsafePicks(repickGrounding.result)
                    chatContext.dish = nil
                    chatContext.scanId = newScanId
                    let newlyShownServer = serverShownIndices(for: result.topPicks, grounding: repickGrounding)
                    chatContext.shown = Array(Set((chatContext.shown ?? []) + newlyShownServer)).sorted()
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
                    let sanitized = sanitizeOfflineChatReply(
                        reply: res.reply,
                        quickReplies: res.quickReplies,
                        profileSaved: res.profileSaved,
                        hasScannedMenu: chatContext.scanId != nil
                    )
                    let prefix = (res.profileSaved && !sanitized.isOfflineFallback)
                        ? L10n.t("✅ Updated. ", ru: "✅ Обновлено. ", ko: "✅ 업데이트됨. ")
                        : ""
                    await appendAssistantMessage(
                        ChatMessage(
                            role: .assistant,
                            text: prefix + sanitized.text,
                            quickReplies: sanitized.quickReplies.isEmpty ? nil : sanitized.quickReplies,
                            mood: sanitized.isOfflineFallback ? .warn : .happy
                        )
                    )
                    persistChat(generation: generation)
                }
            }
        } catch {
            guard generation == chatGeneration else { return }
            busyLabel = nil
            if let questionIndex = onboardingQuestionIndex, onboardingStep == 2,
               messages.indices.contains(questionIndex), messages.count == questionIndex + 2 {
                messages.removeLast()
                messages[questionIndex].quickReplies = onboardingQuickReplies
                if let uid = onboardingUserId, session?.user.id == uid {
                    prepareOnboardingReview(onboardingHistory, userId: uid)
                }
                return
            }
            errorBanner = localizedServiceError(error)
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
        guard onboardingStep == 3, busyLabel == nil else { return }
        let generation = chatGeneration
        errorBanner = nil
        busyLabel = L10n.t(
            "Checking photo orientation…",
            ru: "Проверяю поворот фото…",
            ko: "사진 방향 확인 중…"
        )
        let prepared = await Task.detached(priority: .userInitiated) {
            ImageUtils.prepareMenuPhoto(from: image)
        }.value
        guard generation == chatGeneration else { return }
        busyLabel = nil

        guard let prepared else {
            errorBanner = L10n.t("Could not process that photo.", ru: "Не удалось обработать это фото.", ko: "사진을 처리할 수 없습니다.")
            return
        }
        if !prepared.hasReadableMenuText {
            clearQuickReplies()
            messages.append(ChatMessage(role: .user, imageJPEG: prepared.jpegData))
            Haptics.warning()
            await appendAssistantMessage(
                ChatMessage(
                    role: .assistant,
                    text: unreadableMenuPrompt(),
                    mood: .warn
                )
            )
            persistChat(generation: generation)
            return
        }
        await scanMenu(jpegData: prepared.jpegData, isSample: false, ocrBlocks: prepared.ocrBlocks)
    }

    func scanMenu(jpegData: Data, isSample: Bool, ocrBlocks: [OCRTextBlock] = []) async {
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
            let rec = try await client.invokeRecommend(path: objectPath, sample: isSample, ocrLines: ocrBlocks.map(\.text))
            guard generation == chatGeneration else { return }

            if rec.unreadable == true || rec.result?.unreadable == true {
                markScanUnreliable(rec.scanId)
                statusTask.cancel()
                busyLabel = nil
                Haptics.warning()
                await appendAssistantMessage(
                    ChatMessage(
                        role: .assistant,
                        text: unreadableMenuPrompt(),
                        mood: .warn
                    )
                )
                persistChat(generation: generation)
                return
            }

            guard let scanId = rec.scanId, let rawResult = rec.result else {
                throw SupabaseError.serverError(
                    L10n.t("Empty menu analysis.", ru: "Пустой результат анализа меню.", ko: "메뉴 분석 결과가 비어 있습니다.")
                )
            }
            guard !rawResult.dishes.isEmpty else {
                throw SupabaseError.serverError(L10n.t("No dishes were read. Try a clearer menu photo.", ru: "Не удалось прочитать блюда. Попробуй более чёткое фото меню.", ko: "메뉴 항목을 읽지 못했어요. 더 선명한 사진으로 다시 시도해 주세요."))
            }

            let grounding: MenuGroundingOutcome
            if isSample {
                let identity = Array(0..<rawResult.dishes.count)
                grounding = MenuGroundingOutcome(
                    result: rawResult,
                    removedDishes: 0,
                    clearedPrices: 0,
                    unreliable: false,
                    serverIndexByClientIndex: identity,
                    removedServerIndices: []
                )
            } else {
                grounding = MenuGroundingVerifier.verify(result: rawResult, ocrBlocks: ocrBlocks)
            }

            if grounding.unreliable {
                markScanUnreliable(scanId)
                statusTask.cancel()
                busyLabel = nil
                Haptics.warning()
                await appendAssistantMessage(
                    ChatMessage(
                        role: .assistant,
                        text: unreadableMenuPrompt(),
                        mood: .warn
                    )
                )
                persistChat()
                return
            }

            if !ocrBlocks.isEmpty {
                saveOCRBlocks(ocrBlocks, for: scanId)
            }
            markScanVerified(scanId)

            let result = filteringUnsafePicks(grounding.result)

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
                shown: serverShownIndices(for: result.topPicks, grounding: grounding)
            )

            let langPart = result.restaurantLanguage.map { " (\(TasteOptions.localizedLanguageName($0)))" } ?? ""
            let ruItems = TasteOptions.ruPlural(result.dishes.count, "позиция", "позиции", "позиций")
            let pickCount = result.topPicks.count
            let scanSummary = pickCount == 0
                ? L10n.t(
                    "**\(result.dishes.count == 1 ? "1 dish" : "\(result.dishes.count) dishes")**\(langPart) — none strictly match your diet/allergies. Check the full menu below.",
                    ru: "**\(result.dishes.count) \(ruItems)**\(langPart) — ни одна строго не подходит под диету/аллергии. Проверь полное меню ниже.",
                    ko: "**\(result.dishes.count)개 메뉴**\(langPart) — 식단/알레르기에 꼭 맞는 요리가 없어요. 아래 전체 메뉴를 확인해 주세요."
                )
                : L10n.t(
                    "**\(result.dishes.count == 1 ? "1 dish" : "\(result.dishes.count) dishes")**\(langPart) — your **top \(pickCount)**",
                    ru: "**\(result.dishes.count) \(ruItems)**\(langPart) — твои **топ-\(pickCount)**",
                    ko: "**\(result.dishes.count)개 메뉴**\(langPart) — 추천 **TOP \(pickCount)**"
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
            errorBanner = localizedServiceError(error)
        }
    }

    // MARK: - Ordering a Dish

    func chooseDish(from selection: DishSheetSelection, resolvedDish: Dish? = nil) async {
        guard busyLabel == nil, let dish = resolvedDish ?? selection.dish else { return }
        guard isScanVerified(selection.scan.id) else {
            dishSheet = nil
            errorBanner = unverifiedLegacyScanMessage()
            return
        }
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
        let displayWithPortion = dish.displayTitleWithPortion
        let serverWithPortion = dish.serverOrderTitle
        messages.append(
            ChatMessage(
                role: .user,
                text: L10n.t(
                    "I'll order \(displayWithPortion) (\(serverWithPortion)). How do I order it here?",
                    ru: "Закажу \(displayWithPortion) (\(serverWithPortion)). Как это правильно заказать?",
                    ko: "\(serverWithPortion) (\(displayWithPortion)) 주문할게요. 여기서 어떻게 주문하면 될까요?"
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
                    mood: .celebrate
                )
            )
            guard generation == chatGeneration else { return }
            await appendAssistantMessage(
                ChatMessage(
                    role: .assistant,
                    text: L10n.t("Or show your phone 👇", ru: "Или покажи экран официанту 👇", ko: "또는 직원에게 화면을 보여주세요 👇"),
                    quickReplies: res.quickReplies.isEmpty ? nil : res.quickReplies,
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
            errorBanner = [errorBanner, localizedServiceError(error)].compactMap { $0 }.joined(separator: "\n")
        }
    }

    func recordOrderQuick(scanId: String, dish: Dish) async -> Bool {
        guard isScanVerified(scanId) else {
            errorBanner = unverifiedLegacyScanMessage()
            return false
        }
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
            let hidden = hiddenUnreliableScanIds
            self.scans = fetchedScans.compactMap { record in
                guard !hidden.contains(record.id) else { return nil }
                guard let blocks = ocrBlocksByScanId[record.id], let raw = record.result else {
                    return record
                }
                let verified = MenuGroundingVerifier.verify(result: raw, ocrBlocks: blocks)
                guard !verified.unreliable else { return nil }
                return ScanRecord(id: record.id, createdAt: record.createdAt, result: verified.result)
            }
            self.orders = fetchedOrders
            self.diaryLoadFailed = false
        } catch {
            // Keep whatever was loaded before, but never present it as the full diary.
            self.diaryLoadFailed = true
        }
    }

    // MARK: - Profile

    func saveProfile(_ updated: Profile) async throws {
        guard busyLabel == nil || onboardingStep != 2 else {
            throw SupabaseError.serverError(L10n.t(
                "Wait for the current save to finish.",
                ru: "Дождитесь завершения сохранения.",
                ko: "현재 저장이 끝날 때까지 기다려 주세요."
            ))
        }
        let generation = chatGeneration
        let sess = try await client.ensureSession()
        var row = updated
        row.id = sess.user.id
        try await client.upsertProfile(row)
        guard generation == chatGeneration else { return }
        self.profile = row
        onboardingReview = nil
        errorBanner = nil
        UserDefaults.standard.removeObject(forKey: onboardingStoreKey(for: row.id))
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

    private func filteringUnsafePicks(_ result: ScanResult) -> ScanResult {
        let allergies = userAllergies
        guard !allergies.isEmpty else { return result }
        let safePicks = result.topPicks.filter { pick in
            guard pick.index >= 0 && pick.index < result.dishes.count else { return false }
            return result.dishes[pick.index].matchingAllergens(for: allergies).isEmpty
        }
        guard safePicks.count != result.topPicks.count else { return result }
        return ScanResult(
            restaurantLanguage: result.restaurantLanguage,
            currency: result.currency,
            dishes: result.dishes,
            country: result.country,
            topPicks: safePicks,
            menuNotes: result.menuNotes,
            unreadable: result.unreadable,
            unreadableReason: result.unreadableReason
        )
    }

    private func localizedServiceError(_ error: Error) -> String {
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
                return L10n.t(
                    "No internet connection. Please check your connection and try again.",
                    ru: "Нет подключения к интернету. Проверь сеть и попробуй снова.",
                    ko: "인터넷에 연결되어 있지 않습니다. 연결을 확인하고 다시 시도해 주세요."
                )
            case .timedOut:
                return L10n.t(
                    "The server took too long to respond. Please try again.",
                    ru: "Сервер слишком долго не отвечает. Попробуй ещё раз.",
                    ko: "서버 응답 시간이 초과되었습니다. 다시 시도해 주세요."
                )
            default:
                break
            }
        }
        let raw = error.localizedDescription
        let lower = raw.lowercased()
        if lower.contains("temporarily unavailable") || lower.contains("503") || lower.contains("service unavailable") {
            return L10n.t(
                "Menu reader is temporarily unavailable. I won't guess — please try again shortly or use the sample menu.",
                ru: "Сервис распознавания меню временно недоступен — гадать не буду. Попробуй чуть позже или открой пример меню.",
                ko: "메뉴 인식 서비스가 일시적으로 불안정해 추측하지 않았어요. 잠시 후 다시 시도하거나 샘플 메뉴를 사용해 주세요."
            )
        }
        return raw
    }

    private func unreadableMenuPrompt() -> String {
        L10n.t(
            "I couldn't reliably read the dishes and prices from this photo, so I won't guess. Please retake a clearer, closer photo of the menu.",
            ru: "Не удалось надёжно прочитать блюда и цены с этого фото — гадать не буду. Сделай, пожалуйста, более чёткое фото меню поближе.",
            ko: "이 사진에서 메뉴와 가격을 정확히 읽을 수 없어 추측하지 않았어요. 메뉴가 선명하게 보이도록 가까이서 다시 찍어 주세요."
        )
    }

    /// Detects template `offlineReply` responses returned by the current live `chat` function when OpenAI
    /// is unavailable, so generic fallback templates are never mistaken for confirmed menu/allergen facts.
    private func sanitizeOfflineChatReply(
        reply: String,
        quickReplies: [String],
        profileSaved: Bool,
        hasScannedMenu: Bool
    ) -> (text: String, quickReplies: [String], isOfflineFallback: Bool) {
        let lower = reply.lowercased()
        let isLightMode = lower.contains("i'm in light mode right now")
        let isGenericTasteFallback = lower.hasPrefix("got it. your taste now:")
        let isGenericOrderTemplate = lower.hasPrefix("easy: order right on the tablet")
            || lower.hasPrefix("press the bell 🔔")
            || lower.hasPrefix("no problem: raise your hand and say")

        if isLightMode {
            let honestText: String
            if hasScannedMenu {
                honestText = L10n.t(
                    "AI chat is temporarily unavailable, so I can't verify dish details, prices, or allergens from this menu right now — please check the full menu above or confirm with the server.",
                    ru: "ИИ-чат временно недоступен, поэтому я не могу подтвердить состав, цены или аллергены по этому меню и не буду гадать — проверь полное меню выше или уточни у официанта.",
                    ko: "AI 채팅이 일시적으로 불안정해 이 메뉴의 재료·가격·알레르기를 확인할 수 없어 추측하지 않았어요. 위 전체 메뉴를 보거나 직원에게 확인해 주세요."
                )
            } else {
                honestText = L10n.t(
                    "AI chat is temporarily unavailable right now — I won't guess answers. You can still update your preferences or try again shortly.",
                    ru: "ИИ-чат сейчас временно недоступен — гадать не буду. Можно обновить предпочтения в настройках или попробовать чуть позже.",
                    ko: "AI 채팅이 일시적으로 불안정해 추측하지 않았어요. 설정에서 취향을 바꾸거나 잠시 후 다시 시도해 주세요."
                )
            }
            return (honestText, [], true)
        }

        if isGenericTasteFallback && hasScannedMenu && !profileSaved {
            let honestText = L10n.t(
                "AI chat is temporarily unavailable, so I can't verify this question against the scanned menu right now. Please confirm with the server.",
                ru: "ИИ-чат временно недоступен, поэтому не могу проверить этот вопрос по отсканированному меню. Пожалуйста, уточни у официанта.",
                ko: "AI 채팅이 일시적으로 불안정해 스캔한 메뉴 기준으로 이 질문을 확인할 수 없어요. 직원에게 확인해 주세요."
            )
            return (honestText, [], true)
        }

        if isGenericOrderTemplate {
            let disclaimer = L10n.t(
                "General ordering tip (not verified against this restaurant's menu):\n\n",
                ru: "Общая подсказка по заказу (не проверено по меню этого ресторана):\n\n",
                ko: "일반 주문 안내(이 매장 메뉴 기준 확인 아님):\n\n"
            )
            return (disclaimer + reply, quickReplies, true)
        }

        return (reply, quickReplies, false)
    }

    func signOutAndRestartGuest() async {
        let oldUserId = session?.user.id
        if let oldUserId { UserDefaults.standard.removeObject(forKey: onboardingStoreKey(for: oldUserId)) }
        onboardingReview = nil
        errorBanner = nil
        diaryLoadFailed = false
        stateLoadFailed = false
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
