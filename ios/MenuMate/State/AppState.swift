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
                    "No other matching dishes left on this menu — check the full menu below.",
                    ru: "Других подходящих блюд в этом меню не осталось — посмотри полное меню ниже.",
                    ko: "이 메뉴에 다른 추천 요리가 더 없어요 — 아래 전체 메뉴를 확인해 주세요."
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
        streamTask?.cancel()
        streamingMessageId = nil
        streamingText = ""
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

        if onboardingStep == 3,
           (text.localizedCaseInsensitiveContains("sample korean menu")
            || text.localizedCaseInsensitiveContains("пример корейского меню")
            || text.contains("샘플 한국 메뉴")) {
            await scanSampleMenu()
            return
        }

        let onboardingQuestionIndex = onboardingStep == 2 ? messages.indices.last : nil
        let onboardingQuickReplies = onboardingQuestionIndex.flatMap { messages[$0].quickReplies }
        clearQuickReplies()
        messages.append(ChatMessage(role: .user, text: text))

        if onboardingStep >= 0 && onboardingStep < 2 {
            onboardingStep += 1
            let nextQ = TasteOptions.onboardingQuestion(at: onboardingStep, for: selectedMascot)
            try? await Task.sleep(for: .milliseconds(160))
            await appendAssistantMessage(
                ChatMessage(role: .assistant, text: nextQ.text, quickReplies: nextQ.quick, mood: .happy)
            )
            return
        }

        busyLabel = onboardingStep == 2
            ? L10n.t("Saving your taste…", ru: "Сохраняю предпочтения…", ko: "취향 저장 중…")
            : L10n.t("Thinking…", ru: "Думаю…", ko: "생각 중…")

        do {
            let history = messages.compactMap { msg -> (ChatRole, String)? in
                guard let t = msg.text, !t.isEmpty else { return nil }
                return (msg.role, t)
            }

            if onboardingStep == 2 {
                let res = try await client.invokeChat(task: "onboard", messages: history, context: chatContext)
                guard res.profileSaved,
                      let uid = session?.user.id,
                      let savedProfile = try await client.getProfile(userId: uid) else {
                    throw SupabaseError.serverError("Unconfirmed profile save")
                }
                self.profile = savedProfile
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
                persistChat()
            } else {
                let res = try await client.invokeChat(task: "chat", messages: history, context: chatContext)
                if res.profileSaved, let uid = session?.user.id {
                    self.profile = try? await client.getProfile(userId: uid)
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
                    persistChat()
                }
            }
        } catch {
            busyLabel = nil
            if let questionIndex = onboardingQuestionIndex, onboardingStep == 2,
               messages.indices.contains(questionIndex), messages.count == questionIndex + 2 {
                messages.removeLast()
                messages[questionIndex].quickReplies = onboardingQuickReplies
                errorBanner = L10n.t(
                    "We couldn't confirm your preferences were saved. Please try again.",
                    ru: "Не удалось подтвердить сохранение предпочтений. Попробуй ещё раз.",
                    ko: "취향이 저장됐는지 확인하지 못했어요. 다시 시도해 주세요."
                )
                return
            }
            await appendAssistantMessage(
                ChatMessage(
                    role: .assistant,
                    text: "⚠️ \(localizedServiceError(error))",
                    mood: .warn
                )
            )
        }
    }

    // MARK: - Menu Scanning

    func scanSampleMenu() async {
        guard let data = ImageUtils.sampleMenuJPEG() else {
            messages.append(ChatMessage(
                role: .assistant,
                text: L10n.t(
                    "⚠️ Sample menu image not found in app bundle.",
                    ru: "⚠️ Пример меню не найден в приложении.",
                    ko: "⚠️ 앱에서 샘플 메뉴 이미지를 찾을 수 없습니다."
                ),
                mood: .warn
            ))
            return
        }
        await scanMenu(jpegData: data, isSample: true)
    }

    func scanMenu(image: UIImage) async {
        guard busyLabel == nil else { return }
        busyLabel = L10n.t(
            "Checking photo orientation…",
            ru: "Проверяю поворот фото…",
            ko: "사진 방향 확인 중…"
        )
        let prepared = await Task.detached(priority: .userInitiated) {
            ImageUtils.prepareMenuPhoto(from: image)
        }.value
        busyLabel = nil

        guard let prepared else {
            messages.append(ChatMessage(
                role: .assistant,
                text: L10n.t(
                    "⚠️ Could not process that photo.",
                    ru: "⚠️ Не удалось обработать это фото.",
                    ko: "⚠️ 사진을 처리할 수 없습니다."
                ),
                mood: .warn
            ))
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
            persistChat()
            return
        }
        await scanMenu(jpegData: prepared.jpegData, isSample: false, ocrBlocks: prepared.ocrBlocks)
    }

    func scanMenu(jpegData: Data, isSample: Bool, ocrBlocks: [OCRTextBlock] = []) async {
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
            let rec = try await client.invokeRecommend(path: objectPath, sample: isSample, ocrLines: ocrBlocks.map(\.text))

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
                persistChat()
                return
            }

            guard let scanId = rec.scanId, let rawResult = rec.result else {
                throw SupabaseError.serverError(
                    L10n.t("Empty menu analysis.", ru: "Пустой результат анализа меню.", ko: "메뉴 분석 결과가 비어 있습니다.")
                )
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

            let langPart = result.restaurantLanguage.map { " (\($0))" } ?? ""
            let pickCount = result.topPicks.count
            let scanSummary = pickCount == 0
                ? L10n.t(
                    "**\(result.dishes.count) dishes**\(langPart) — none strictly match your diet/allergies. Check the full menu below.",
                    ru: "**\(result.dishes.count) позиций**\(langPart) — ни одна строго не подходит под диету/аллергии. Проверь полное меню ниже.",
                    ko: "**\(result.dishes.count)개 메뉴**\(langPart) — 식단/알레르기에 꼭 맞는 요리가 없어요. 아래 전체 메뉴를 확인해 주세요."
                )
                : L10n.t(
                    "**\(result.dishes.count) dishes**\(langPart) — your **top \(pickCount)**",
                    ru: "**\(result.dishes.count) позиций**\(langPart) — твои **топ-\(pickCount)**",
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

            let flagged = result.dishes.filter { !$0.matchingAllergens(for: allergies).isEmpty }
            if !flagged.isEmpty {
                let names = flagged.prefix(3).map(\.displayName).joined(separator: ", ") + (flagged.count > 3 ? "…" : "")
                let plural = flagged.count > 1 ? "es" : ""
                await appendAssistantMessage(
                    ChatMessage(
                        role: .assistant,
                        text: L10n.t(
                            "⚠️ **\(flagged.count) dish\(plural)** may have your allergens (\(names)) — excluded.",
                            ru: "⚠️ **\(flagged.count) позиций** могут содержать твои аллергены (\(names)) — исключены.",
                            ko: "⚠️ **\(flagged.count)개 메뉴**에 알레르기 성분이 있을 수 있어 제외했어요 (\(names))."
                        ),
                        quickReplies: [otherOptionsQuickReply(), soupQuickReply()],
                        mood: .warn
                    )
                )
            }

            persistChat()
            await loadDiary()
        } catch {
            statusTask.cancel()
            busyLabel = nil
            await appendAssistantMessage(
                ChatMessage(
                    role: .assistant,
                    text: "⚠️ \(localizedServiceError(error))",
                    quickReplies: [sampleMenuQuickReply()],
                    mood: .warn
                )
            )
        }
    }

    // MARK: - Ordering a Dish

    func chooseDish(from selection: DishSheetSelection, resolvedDish: Dish? = nil) async {
        guard let dish = resolvedDish ?? selection.dish else { return }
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
                text: L10n.t(
                    "I'll order \(dish.displayName) (\(dish.originalName)). How do I order it here?",
                    ru: "Закажу \(dish.displayName) (\(dish.originalName)). Как это правильно заказать?",
                    ko: "\(dish.originalName) (\(dish.displayName)) 주문할게요. 여기서 어떻게 주문하면 될까요?"
                )
            )
        )

        busyLabel = L10n.t("Thinking…", ru: "Думаю…", ko: "생각 중…")

        do {
            let history = messages.compactMap { msg -> (ChatRole, String)? in
                guard let t = msg.text, !t.isEmpty else { return nil }
                return (msg.role, t)
            }
            let res = try await client.invokeChat(task: "chat", messages: history, context: extra)
            busyLabel = nil
            Haptics.success()
            await appendAssistantMessage(
                ChatMessage(
                    role: .assistant,
                    text: L10n.t(
                        "Saved to diary 📒\n\n\(res.reply)",
                        ru: "Сохранил в дневник 📒\n\n\(res.reply)",
                        ko: "다이어리에 저장했어요 📒\n\n\(res.reply)"
                    ),
                    quickReplies: res.quickReplies.isEmpty ? nil : res.quickReplies,
                    mood: .celebrate
                )
            )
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
            persistChat()
        } catch {
            busyLabel = nil
            await appendAssistantMessage(
                ChatMessage(
                    role: .assistant,
                    text: "⚠️ \(localizedServiceError(error))",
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
