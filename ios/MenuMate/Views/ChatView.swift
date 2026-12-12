import PhotosUI
import SwiftUI

struct ChatView: View {
    @Bindable var appState: AppState

    @State private var inputText = ""
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var showPhotoPicker = false
    @State private var showCamera = false
    @State private var viewingPhoto: ViewedPhoto?
    @State private var showChatHistory = false
    @State private var expandedMenus: Set<String> = []
    @State private var selectedMenuCategory: [String: MenuCategory] = [:]
    @State private var selectedOrderQuantities: [String: [Int: Int]] = [:]
    @State private var isAutoScrollEnabled = true
    @State private var didSetInitialScroll = false
    @State private var userIsDragging = false
    @State private var isNearBottom = true
    @State private var scrollOffsetY: CGFloat = 0
    @State private var companionRestScrollY: CGFloat = 0
    @State private var scrollTask: Task<Void, Never>?
    @State private var lastStreamScrollAt: Date = .distantPast
    @State private var companionHasArrived = false
    @State private var companionIsOffscreen = false
    @State private var companionTargetId: String?
    @State private var companionMessageIndex: Int = 0
    @State private var companionX: CGFloat = -84
    @State private var companionY: CGFloat = 180
    @State private var companionMode: CompanionTravelMode = .standing
    @State private var companionStandingMood: MascotMood = .happy
    @State private var companionMoveTask: Task<Void, Never>?
    @State private var companionScanTask: Task<Void, Never>?
    @State private var companionSettleTask: Task<Void, Never>?
    @State private var latestAnchors: [CompanionAnchor] = []
    @State private var latestStageHeight: CGFloat = 0
    @State private var companionScanOffsetY: CGFloat = 0
    @FocusState private var isInputFocused: Bool

    private enum CompanionTravelMode {
        case standing
        case walking
        case inspecting
    }

    private var activeCompanionMood: MascotMood {
        switch companionMode {
        case .standing: return companionStandingMood
        case .walking: return .walk
        case .inspecting: return .inspect
        }
    }

    var body: some View {
        NavigationStack {
            GeometryReader { stageGeo in
                let chatTopPadding: CGFloat = 76
                ZStack(alignment: .topLeading) {
                    AmbientGreenBackdrop()

                    ScrollViewReader { proxy in
                    ZStack(alignment: .bottomTrailing) {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 16) {
                                if appState.isGuest {
                                    guestBanner
                                        .padding(.horizontal, 16)
                                }

                                ForEach(Array(appState.messages.enumerated()), id: \.element.id) { idx, message in
                                    messageRow(message, index: idx)
                                    if message.role == .assistant,
                                       appState.streamingMessageId != message.id,
                                       let scan = message.scan,
                                       !scan.result.dishes.isEmpty {
                                        fullMenuAccordion(scan: scan, messageId: message.id, scrollProxy: proxy)
                                            .id("full-menu-\(message.id)")
                                            .padding(.horizontal, 16)
                                    }
                                }

                                if let busy = appState.busyLabel {
                                    thinkingRow(busy)
                                        .padding(.horizontal, 16)
                                        .id("busy-indicator")
                                }

                                if let error = appState.errorBanner {
                                    Label(error, systemImage: "exclamationmark.triangle")
                                        .font(.subheadline)
                                        .foregroundStyle(Theme.textPrimary)
                                        .padding(12)
                                        .mmGlassCard(cornerRadius: 14, tint: .orange.opacity(0.12))
                                        .padding(.horizontal, 16)
                                }

                                Color.clear
                                    .frame(height: 12)
                                    .id("bottom-anchor")
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .frame(minHeight: max(0, stageGeo.size.height - chatTopPadding), alignment: .top)
                            .background {
                                Color.clear
                                    .contentShape(Rectangle())
                                    .onTapGesture { isInputFocused = false }
                            }
                        }
                        .safeAreaPadding(.top, chatTopPadding)
                        .clipped()
                        .scrollDismissesKeyboard(.interactively)
                        .mmChatScrollTracking(
                            isNearBottom: $isNearBottom,
                            userIsDragging: $userIsDragging,
                            isAutoScrollEnabled: $isAutoScrollEnabled,
                            scrollOffsetY: $scrollOffsetY
                        )
                        .onAppear {
                            guard !didSetInitialScroll else { return }
                            didSetInitialScroll = true
                            scheduleScrollToBottom(proxy, animated: false, delayMs: 0)
                        }
                        .onChange(of: appState.errorBanner) { _, error in
                            if error != nil {
                                scheduleScrollToBottom(proxy, animated: true, delayMs: 60)
                            }
                        }
                        .onChange(of: appState.messages.count) { _, _ in
                            // The user's own new message always brings the chat back to the latest reply.
                            if appState.messages.last?.role == .user {
                                isAutoScrollEnabled = true
                            }
                            scheduleScrollToBottom(proxy, animated: true, delayMs: 60)
                        }
                        .onChange(of: appState.busyLabel) { _, _ in
                            scheduleScrollToBottom(proxy, animated: true, delayMs: 60)
                        }
                        .onChange(of: appState.streamingText) { _, _ in
                            guard isAutoScrollEnabled, !userIsDragging else { return }
                            let now = Date()
                            if now.timeIntervalSince(lastStreamScrollAt) >= 0.12 {
                                lastStreamScrollAt = now
                                proxy.scrollTo("bottom-anchor", anchor: .bottom)
                            }
                        }
                        .onChange(of: appState.streamingMessageId) { _, newId in
                            if newId == nil {
                                scheduleScrollToBottom(proxy, animated: true, delayMs: 50)
                            }
                        }
                        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
                            if isAutoScrollEnabled && !userIsDragging {
                                scheduleScrollToBottom(proxy, animated: true, delayMs: 30)
                            }
                        }

                        if !isNearBottom {
                            Button {
                                Haptics.light()
                                isAutoScrollEnabled = true
                                userIsDragging = false
                                withAnimation(.easeOut(duration: 0.25)) {
                                    proxy.scrollTo("bottom-anchor", anchor: .bottom)
                                }
                            } label: {
                                Image(systemName: "arrow.down")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(Theme.greenDark)
                                    .frame(width: 38, height: 38)
                                    .mmGlassCircle(tint: Theme.green.opacity(0.14), interactive: true)
                            }
                            .buttonStyle(BouncyButtonStyle(scale: 0.92))
                            .contentShape(Circle())
                            .padding(.trailing, 18)
                            .padding(.bottom, 12)
                            .zIndex(2)
                            .transition(.scale(scale: 0.85).combined(with: .opacity))
                            .accessibilityLabel(L10n.t("Scroll to latest message", ru: "К последнему сообщению", ko: "최신 메시지로 이동"))
                        }
                    }
                        .animation(.easeOut(duration: 0.2), value: isNearBottom)
                    }

                    // ONE single living companion in the chat — perches calmly above the left edge of its message block
                    // (zero reserved side gap!), steps off-screen on fast/long scrolls and walks back in once settled,
                    // and walks right up to active menu photos with a magnifying glass to read them line by line!
                    if companionHasArrived {
                        MascotView(
                            character: appState.selectedMascot,
                            mood: activeCompanionMood,
                            size: companionMode == .inspecting ? 66 : 54,
                            animated: true,
                            shape: .plain
                        )
                        .offset(x: companionX, y: companionY + companionScanOffsetY)
                        .allowsHitTesting(false)
                        .zIndex(5)
                    }
                }
                .coordinateSpace(name: "chat-stage")
                .onPreferenceChange(CompanionAnchorKey.self) { anchors in
                    latestAnchors = anchors
                    latestStageHeight = stageGeo.size.height
                    handleAnchorsChanged(anchors, stageHeight: stageGeo.size.height)
                }
                .onChange(of: userIsDragging) { _, dragging in
                    if !dragging {
                        scheduleCompanionSettle(delayMs: 120)
                    }
                }
            }
            .overlay(alignment: .top) {
                ZStack(alignment: .top) {
                    TopProgressiveBlurOverlay()

                    ZStack {
                        if MascotCharacter.canChoose {
                            Button {
                                Haptics.light()
                                appState.showMascotPicker = true
                            } label: {
                                mascotHeaderLabel(showsChevron: true)
                            }
                            .buttonStyle(BouncyButtonStyle(scale: 0.94))
                            .accessibilityLabel(L10n.t("Switch mascot (\(appState.selectedMascot.displayName))", ru: "Сменить компаньона (\(appState.selectedMascot.displayName))", ko: "캐릭터 변경 (\(appState.selectedMascot.displayName))"))
                        } else {
                            mascotHeaderLabel(showsChevron: false)
                        }

                        if appState.onboardingStep == 3 {
                            HStack {
                                if !appState.chatHistory.isEmpty {
                                    Button {
                                        isInputFocused = false
                                        showChatHistory = true
                                    } label: {
                                        Image(systemName: "clock.arrow.circlepath")
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundStyle(Theme.greenDark)
                                            .frame(width: 38, height: 38)
                                            .mmGlassCircle(interactive: true)
                                    }
                                    .buttonStyle(BouncyButtonStyle(scale: 0.92))
                                    .accessibilityLabel(L10n.t("Chat history", ru: "История чатов", ko: "채팅 기록"))
                                }
                                Spacer()
                                Button {
                                    Haptics.light()
                                    isAutoScrollEnabled = true
                                    appState.startNewChat()
                                } label: {
                                    Image(systemName: "square.and.pencil")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(Theme.greenDark)
                                        .frame(width: 38, height: 38)
                                        .mmGlassCircle(interactive: true)
                                }
                                .buttonStyle(BouncyButtonStyle(scale: 0.92))
                                .accessibilityLabel(L10n.t("New chat", ru: "Новый чат", ko: "새 채팅"))
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 8) {
                    if let activeOrderBar = activeMultiOrderContext {
                        floatingOrderBar(
                            messageId: activeOrderBar.messageId,
                            scan: activeOrderBar.scan,
                            quantities: activeOrderBar.quantities
                        )
                        .padding(.horizontal, 14)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    if shouldShowStartPhotoCTA {
                        startPhotoCTABar
                            .padding(.horizontal, 16)
                            .padding(.top, 8)
                            .padding(.bottom, 12)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    composerBar
                        .padding(.horizontal, 14)
                        .padding(.top, activeMultiOrderContext == nil && !shouldShowStartPhotoCTA ? 8 : 0)
                        .padding(.bottom, 10)
                }
                .animation(.spring(response: 0.32, dampingFraction: 0.84), value: activeMultiOrderContext?.totalCount ?? 0)
                .animation(.spring(response: 0.34, dampingFraction: 0.86), value: shouldShowStartPhotoCTA)
            }
            .toolbar(.hidden, for: .navigationBar)
            .alert(
                L10n.t("Couldn’t confirm save", ru: "Сохранение не подтверждено", ko: "저장 확인 실패"),
                isPresented: Binding(
                    get: { appState.errorBanner != nil },
                    set: { if !$0 { appState.errorBanner = nil } }
                ),
                presenting: appState.errorBanner
            ) { _ in
                Button(L10n.t("Review in Settings", ru: "Проверить в настройках", ko: "설정에서 확인")) {
                    appState.selectedTab = .taste
                }
                Button(L10n.t("Cancel", ru: "Отмена", ko: "취소"), role: .cancel) {}
            } message: { error in
                Text(error)
            }
            .onDisappear {
                scrollTask?.cancel()
                companionMoveTask?.cancel()
                companionScanTask?.cancel()
                companionSettleTask?.cancel()
            }
            .sheet(isPresented: $showChatHistory) {
                NavigationStack {
                    List {
                        ForEach(appState.chatHistory, id: \.id) { chat in
                            Button {
                                showChatHistory = false
                                appState.openChat(chat.id)
                            } label: {
                                Text(chat.title)
                                    .lineLimit(2)
                            }
                        }
                    }
                    .navigationTitle(L10n.t("Chat history", ru: "История чатов", ko: "채팅 기록"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(L10n.t("Done", ru: "Готово", ko: "완료")) { showChatHistory = false }
                        }
                    }
                }
                .presentationDetents([.medium, .large])
            }
            .photosPicker(isPresented: $showPhotoPicker, selection: $selectedPhotoItem, matching: .images)
            .onChange(of: selectedPhotoItem) { _, newItem in
                guard let newItem else { return }
                Task {
                    defer { selectedPhotoItem = nil }
                    if let data = try? await newItem.loadTransferable(type: Data.self),
                       let image = UIImage(data: data) {
                        isAutoScrollEnabled = true
                        await appState.scanMenu(image: image)
                    }
                }
            }
            .sheet(isPresented: $showCamera) {
                CameraPicker { image in
                    isAutoScrollEnabled = true
                    Task { await appState.scanMenu(image: image) }
                }
            }
            .fullScreenCover(item: $viewingPhoto) { item in
                MenuPhotoViewer(image: item.image) {
                    viewingPhoto = nil
                }
            }
        }
    }

    private func mascotHeaderLabel(showsChevron: Bool) -> some View {
        VStack(spacing: 3) {
            Image(appState.selectedMascot == .mochi
                  ? "mascot_mochi_portrait"
                  : appState.selectedMascot.assetName(for: .happy))
                .resizable()
                .scaledToFit()
                .frame(width: 46, height: 46)
                .background(Theme.greenSoft, in: Circle())
                .clipShape(Circle())
                .accessibilityHidden(true)
            HStack(spacing: 3) {
                Text(appState.selectedMascot.displayName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                if showsChevron {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func handleAnchorsChanged(_ anchors: [CompanionAnchor], stageHeight: CGFloat) {
        guard !anchors.isEmpty, stageHeight > 100 else { return }

        // First entrance: arrive immediately
        if !companionHasArrived {
            updateCompanionPosition(anchors: anchors, stageHeight: stageHeight)
            return
        }

        // If an active menu photo scan just started, walk over to inspect it immediately without waiting for scroll settle
        if appState.busyLabel != nil,
           let lastMsg = appState.messages.last,
           lastMsg.role == .user,
           lastMsg.imageJPEG != nil,
           anchors.contains(where: { $0.id == "photo-\(lastMsg.id)" }),
           companionTargetId != "photo-\(lastMsg.id)" {
            companionSettleTask?.cancel()
            updateCompanionPosition(anchors: anchors, stageHeight: stageHeight)
            return
        }

        // While user is scrolling fast / far, calmly step off the left edge and wait for scroll to stop!
        let topBound: CGFloat = 76
        let bottomBound: CGFloat = max(topBound + 80, stageHeight - 24)
        if userIsDragging,
           !companionIsOffscreen,
           companionMode != .inspecting,
           abs(scrollOffsetY - companionRestScrollY) >= 240 {
            companionIsOffscreen = true
            companionMoveTask?.cancel()
            companionScanTask?.cancel()
            companionMode = .walking
            withAnimation(.easeIn(duration: 0.45)) {
                companionX = -82
            }
        } else if !companionIsOffscreen,
                  let currentId = companionTargetId,
                  let current = anchors.first(where: { $0.id == currentId }),
                  current.minY >= topBound - 30 && current.minY <= bottomBound + 20,
                  companionMode == .standing || companionMode == .inspecting {
            let perchY = current.isPhoto
                ? min(max(current.minY + 14, topBound), bottomBound - 50)
                : min(max(current.minY - 46, topBound), bottomBound - 36)
            if abs(perchY - companionY) > 1.5 {
                companionY = perchY
            }
        }

        // Debounce target switching until scroll stops moving for 260ms (and finger is lifted)
        if !userIsDragging {
            scheduleCompanionSettle(delayMs: 260)
        } else {
            companionSettleTask?.cancel()
        }
    }

    private func scheduleCompanionSettle(delayMs: Int) {
        companionSettleTask?.cancel()
        companionSettleTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(delayMs))
            guard !Task.isCancelled, !userIsDragging else { return }
            updateCompanionPosition(anchors: latestAnchors, stageHeight: latestStageHeight)
        }
    }

    private func updateCompanionPosition(anchors: [CompanionAnchor], stageHeight: CGFloat) {
        guard stageHeight > 180, !anchors.isEmpty else { return }

        let topBound: CGFloat = 76
        let bottomBound: CGFloat = max(topBound + 80, stageHeight - 24)
        let visible = anchors.filter { $0.minY >= topBound + 12 && $0.minY <= bottomBound }
        // If no message bubble is in the safe viewport (e.g. reading a tall expanded "Full translated menu"),
        // calmly step off the left edge so the companion never overlaps the menu title or dish rows!
        guard !visible.isEmpty else {
            if companionHasArrived && !companionIsOffscreen {
                companionIsOffscreen = true
                companionMoveTask?.cancel()
                companionScanTask?.cancel()
                companionMode = .walking
                withAnimation(.easeIn(duration: 0.45)) {
                    companionX = -82
                }
            }
            return
        }

        // Only inspect a photo when it is the ACTIVE scan (the latest message in chat is that photo!)
        let activeScanPhotoId: String? = {
            guard appState.busyLabel != nil,
                  let lastMsg = appState.messages.last,
                  lastMsg.role == .user,
                  lastMsg.imageJPEG != nil else { return nil }
            return "photo-\(lastMsg.id)"
        }()

        let target: CompanionAnchor
        if let activePhotoId = activeScanPhotoId,
           let photoAnchor = visible.first(where: { $0.id == activePhotoId }) {
            target = photoAnchor
        } else if appState.busyLabel != nil,
                  let busy = visible.first(where: { $0.id == "busy-indicator" }) {
            target = busy
        } else {
            let textAnchors = visible.filter { !$0.isPhoto }
            guard !textAnchors.isEmpty else {
                if companionHasArrived && !companionIsOffscreen {
                    companionIsOffscreen = true
                    companionMoveTask?.cancel()
                    companionScanTask?.cancel()
                    companionMode = .walking
                    withAnimation(.easeIn(duration: 0.45)) {
                        companionX = -82
                    }
                }
                return
            }
            if isNearBottom,
               let latest = textAnchors.max(by: { $0.minY < $1.minY }) {
                target = latest
            } else {
                let focusY = stageHeight * 0.44
                target = textAnchors.min(by: { abs($0.minY - focusY) < abs($1.minY - focusY) }) ?? textAnchors[0]
            }
        }

        // Perch directly above the left edge of its own message bubble (zero side gap, never covers text),
        // or right at the left edge of the actual uploaded photo during active scan!
        let perchY = target.isPhoto
            ? min(max(target.minY + 14, topBound), bottomBound - 50)
            : min(max(target.minY - 46, topBound), bottomBound - 36)
        let desiredX: CGFloat = target.isPhoto ? max(8, target.minX - 62) : 20

        // First entrance: walk calmly in from left edge onto the perch above its message
        if !companionHasArrived {
            companionHasArrived = true
            companionIsOffscreen = false
            companionTargetId = target.id
            companionMessageIndex = target.messageIndex
            companionRestScrollY = scrollOffsetY
            companionStandingMood = target.mood
            companionY = perchY
            companionX = -82
            companionMode = .walking

            withAnimation(.easeInOut(duration: 1.35)) {
                companionX = desiredX
            }
            companionMoveTask?.cancel()
            companionMoveTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(1380))
                guard !Task.isCancelled else { return }
                if target.isPhoto {
                    startPhotoInspection()
                } else {
                    companionMode = .standing
                }
            }
            return
        }

        // Same target moving while scrolling (and still on screen): stay smoothly perched above it
        if target.id == companionTargetId && !companionIsOffscreen {
            companionStandingMood = target.mood
            if abs(perchY - companionY) > 1.5 {
                companionY = perchY
            }
            if companionMode == .standing && abs(companionX - desiredX) > 2 {
                withAnimation(.easeInOut(duration: 0.45)) {
                    companionX = desiredX
                }
            }
            return
        }

        // Switching to a new target (or returning from off-screen after a fast/long scroll settled)
        let viewportDistance = abs(perchY - companionY)
        let scrollTravelDistance = abs(scrollOffsetY - companionRestScrollY)
        let messageJump = abs(target.messageIndex - companionMessageIndex)
        let wasOffscreen = companionIsOffscreen
        companionTargetId = target.id
        companionMessageIndex = target.messageIndex
        companionRestScrollY = scrollOffsetY
        companionStandingMood = target.mood
        companionMoveTask?.cancel()
        companionScanTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) {
            companionScanOffsetY = 0
        }

        if target.isPhoto {
            // Walk calmly right up to the actual menu photo's left edge, then read it line by line with magnifying glass!
            companionIsOffscreen = false
            companionMode = .walking
            if wasOffscreen {
                companionY = perchY
            }
            let walkSecs = min(1.50, max(1.05, Double(viewportDistance + abs(desiredX - companionX)) / 155.0))
            companionMoveTask = Task { @MainActor in
                withAnimation(.easeInOut(duration: walkSecs)) {
                    companionX = desiredX
                    companionY = perchY
                }
                try? await Task.sleep(for: .milliseconds(Int(walkSecs * 1000) + 50))
                guard !Task.isCancelled else { return }
                startPhotoInspection()
            }
        } else if wasOffscreen || messageJump >= 3 || scrollTravelDistance >= 360 {
            // Fast / long scroll: exit off the left edge (if not already offscreen), then calmly walk back in above the settled message!
            companionMode = .walking
            companionMoveTask = Task { @MainActor in
                if !wasOffscreen {
                    companionIsOffscreen = true
                    withAnimation(.easeIn(duration: 0.48)) {
                        companionX = -82
                    }
                    try? await Task.sleep(for: .milliseconds(500))
                    guard !Task.isCancelled else { return }
                }

                // Reposition vertically while off-screen, then walk calmly back in onto the bubble's top-left perch
                companionY = perchY
                companionX = -82
                companionIsOffscreen = false
                withAnimation(.easeOut(duration: 0.95)) {
                    companionX = desiredX
                }
                try? await Task.sleep(for: .milliseconds(980))
                guard !Task.isCancelled else { return }
                companionMode = .standing
            }
        } else {
            // Nearby message -> calm, readable multi-step walk onto the new bubble's top-left perch
            companionIsOffscreen = false
            companionMode = .walking
            let walkSecs = min(1.55, max(1.05, Double(viewportDistance) / 145.0))
            companionMoveTask = Task { @MainActor in
                withAnimation(.easeInOut(duration: walkSecs)) {
                    companionX = desiredX
                    companionY = perchY
                }
                try? await Task.sleep(for: .milliseconds(Int(walkSecs * 1000) + 50))
                guard !Task.isCancelled else { return }
                companionMode = .standing
            }
        }
    }

    private func startPhotoInspection() {
        companionMode = .inspecting
        companionScanTask?.cancel()
        companionScanTask = Task { @MainActor in
            let scanOffsets: [CGFloat] = [0, 26, 52, 22]
            var idx = 0
            while !Task.isCancelled && companionMode == .inspecting {
                withAnimation(.easeInOut(duration: 0.98)) {
                    companionScanOffsetY = scanOffsets[idx % scanOffsets.count]
                }
                idx += 1
                try? await Task.sleep(for: .milliseconds(1150))
            }
            withAnimation(.easeOut(duration: 0.25)) {
                companionScanOffsetY = 0
            }
        }
    }

    private func scheduleScrollToBottom(
        _ proxy: ScrollViewProxy,
        animated: Bool,
        delayMs: UInt64 = 50
    ) {
        guard isAutoScrollEnabled, !userIsDragging else { return }
        scrollTask?.cancel()
        scrollTask = Task { @MainActor in
            if delayMs > 0 {
                try? await Task.sleep(for: .milliseconds(delayMs))
            }
            guard !Task.isCancelled, isAutoScrollEnabled, !userIsDragging else { return }
            if animated {
                withAnimation(.easeOut(duration: 0.22)) {
                    proxy.scrollTo("bottom-anchor", anchor: .bottom)
                }
            } else {
                proxy.scrollTo("bottom-anchor", anchor: .bottom)
            }
        }
    }

    // MARK: - Guest Banner (Liquid Glass)

    private var guestBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "sparkles")
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.green)
            Text(LocalizedStringKey(L10n.t(
                "Trying as guest. **Sign up** to sync your taste profile & diary.",
                ru: "Гостевой режим. **Создай аккаунт**, чтобы сохранить предпочтения и дневник.",
                ko: "게스트 모드입니다. **가입**하면 취향과 다이어리가 동기화돼요."
            )))
                .font(.footnote)
                .foregroundStyle(Theme.textPrimary)
            Spacer(minLength: 4)
            Button(L10n.t("Sign up", ru: "Регистрация", ko: "가입")) {
                Haptics.light()
                appState.showAuthSheet = true
            }
            .font(.footnote.weight(.bold))
            .controlSize(.small)
            .mmProminentGlassButton()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .mmGlassCard(cornerRadius: 18, tint: Theme.green.opacity(0.12), interactive: false)
    }

    // MARK: - Message Row

    @ViewBuilder
    private func messageRow(_ message: ChatMessage, index: Int) -> some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 52)
                if let jpeg = message.imageJPEG, let uiImage = UIImage(data: jpeg) {
                    Button {
                        Haptics.light()
                        isInputFocused = false
                        viewingPhoto = ViewedPhoto(id: message.id, image: uiImage)
                    } label: {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: 230, maxHeight: 240)
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: "arrow.up.left.and.arrow.down.right")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.white)
                                    .padding(7)
                                    .background(.black.opacity(0.48), in: Circle())
                                    .padding(8)
                            }
                            .overlay(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .stroke(Theme.green.opacity(0.30), lineWidth: 1)
                            )
                            .shadow(color: Theme.greenDark.opacity(0.12), radius: 10, y: 4)
                    }
                    .buttonStyle(BouncyButtonStyle(scale: 0.97))
                    .accessibilityLabel(L10n.t("View menu photo", ru: "Открыть фото меню", ko: "메뉴 사진 보기"))
                    .background(
                        GeometryReader { geo in
                            Color.clear.preference(
                                key: CompanionAnchorKey.self,
                                value: [
                                    CompanionAnchor(
                                        id: "photo-\(message.id)",
                                        minX: geo.frame(in: .named("chat-stage")).minX,
                                        minY: geo.frame(in: .named("chat-stage")).minY,
                                        mood: .inspect,
                                        messageIndex: index,
                                        isPhoto: true
                                    )
                                ]
                            )
                        }
                    )
                } else if let text = message.text {
                    Text(text)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 15)
                        .padding(.vertical, 10)
                        .background(Theme.greenGradient, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .shadow(color: Theme.green.opacity(0.20), radius: 8, y: 3)
                        .contentShape(Rectangle())
                        .onTapGesture { isInputFocused = false }
                }
            }
            .padding(.horizontal, 16)
        } else {
            let mood: MascotMood = message.mood ?? ((message.text?.hasPrefix("⚠️") == true) ? .warn : .happy)
            let isStreaming = appState.streamingMessageId == message.id
            let shownText = isStreaming ? appState.streamingText : (message.text ?? "")

            VStack(alignment: .leading, spacing: 12) {
                // Assistant bubble row — flush-left (zero reserved side gap!), with steady top breathing room
                // so the single companion perches cleanly above the left edge of its bubble without covering text or jumping layout
                VStack(alignment: .leading, spacing: 10) {
                    if !shownText.isEmpty || isStreaming {
                        MarkdownTextView(text: isStreaming ? streamingMarkdown(shownText) : shownText)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .mmGlassCard(cornerRadius: 18, tint: mood == .warn ? Color.orange.opacity(0.12) : nil)
                            .contentShape(Rectangle())
                            .simultaneousGesture(TapGesture().onEnded { isInputFocused = false })
                    }

                    if !isStreaming, let serveDish = message.serveDish {
                        Button {
                            Haptics.medium()
                            appState.showServer = ShowServerSelection(dish: serveDish, language: message.serveLang)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Label(L10n.t("SHOW THE SERVER", ru: "ПОКАЗАТЬ ОФИЦИАНТУ", ko: "직원에게 보여주기"), systemImage: "hand.raised.fill")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(Theme.mintGlow)
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(serveDish.serverOrderTitle)
                                        .font(.title3.weight(.bold))
                                        .foregroundStyle(.white)
                                    if !appState.userAllergies.isEmpty {
                                        Text(L10n.t("+ allergy note", ru: "+ про аллергию", ko: "+ 알레르기 안내"))
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(Color(red: 1.0, green: 0.75, blue: 0.75))
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .background(
                                LinearGradient(
                                    colors: [Theme.textPrimary, Theme.greenDark],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                            )
                            .shadow(color: Theme.greenDark.opacity(0.20), radius: 10, y: 4)
                        }
                        .buttonStyle(BouncyButtonStyle())
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    GeometryReader { geo in
                        Color.clear.preference(
                            key: CompanionAnchorKey.self,
                            value: [
                                CompanionAnchor(
                                    id: message.id,
                                    minX: geo.frame(in: .named("chat-stage")).minX,
                                    minY: geo.frame(in: .named("chat-stage")).minY,
                                    mood: mood,
                                    messageIndex: index
                                )
                            ]
                        )
                    }
                )
                .padding(.top, 34)
                .padding(.horizontal, 16)

                // Full-bleed edge-to-edge native snapping carousel (never clipped on left!)
                if !isStreaming, let scan = message.scan {
                    if !scan.result.topPicks.isEmpty {
                        DishPicksCarouselView(
                            scan: scan,
                            userAllergies: appState.userAllergies,
                            onSelect: { pick, rank in
                                Haptics.light()
                                appState.dishSheet = DishSheetSelection(scan: scan, pick: pick, rank: rank)
                            }
                        )
                    }
                }

                // Quick reply chips
                if !isStreaming,
                   message.id == appState.messages.last?.id,
                   appState.busyLabel == nil,
                   let replies = message.quickReplies, !replies.isEmpty {
                    GlassGroup(spacing: 8) {
                        FlowLayout(spacing: 8) {
                            ForEach(replies, id: \.self) { chip in
                                let label = localizedQuickReply(chip)
                                Button {
                                    Haptics.light()
                                    isAutoScrollEnabled = true
                                    Task { await appState.sendQuickReply(label) }
                                } label: {
                                    Text(label)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Theme.greenDark)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .mmGlassCapsule(tint: Theme.green.opacity(0.16), interactive: true)
                                }
                                .buttonStyle(BouncyButtonStyle(scale: 0.94))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 16)
                }
            }
        }
    }

    // MARK: - Full Translated Menu Accordion

    private struct ActiveOrderContext {
        let messageId: String
        let scan: ScanPayload
        let quantities: [Int: Int]
        var totalCount: Int { quantities.values.reduce(0, +) }
    }

    private var activeMultiOrderContext: ActiveOrderContext? {
        for message in appState.messages.reversed() {
            guard let scan = message.scan,
                  let qtyMap = selectedOrderQuantities[message.id],
                  !qtyMap.isEmpty else { continue }
            return ActiveOrderContext(messageId: message.id, scan: scan, quantities: qtyMap)
        }
        return nil
    }

    private func toggleDishSelection(messageId: String, dishIndex: Int) {
        Haptics.light()
        var map = selectedOrderQuantities[messageId] ?? [:]
        if map[dishIndex] != nil {
            map.removeValue(forKey: dishIndex)
        } else {
            map[dishIndex] = 1
        }
        if map.isEmpty {
            selectedOrderQuantities.removeValue(forKey: messageId)
        } else {
            selectedOrderQuantities[messageId] = map
        }
    }

    private func adjustDishQuantity(messageId: String, dishIndex: Int, delta: Int) {
        Haptics.light()
        var map = selectedOrderQuantities[messageId] ?? [:]
        let next = (map[dishIndex] ?? 0) + delta
        if next <= 0 {
            map.removeValue(forKey: dishIndex)
        } else {
            map[dishIndex] = min(20, next)
        }
        if map.isEmpty {
            selectedOrderQuantities.removeValue(forKey: messageId)
        } else {
            selectedOrderQuantities[messageId] = map
        }
    }

    private func openMultiOrderSheet(scan: ScanPayload, quantities: [Int: Int]) {
        Haptics.medium()
        let items: [OrderItem] = quantities.keys.sorted().compactMap { idx in
            guard idx >= 0 && idx < scan.result.dishes.count,
                  let qty = quantities[idx], qty > 0 else { return nil }
            return OrderItem(dish: scan.result.dishes[idx], quantity: qty)
        }
        guard !items.isEmpty else { return }
        appState.showServer = ShowServerSelection(
            items: items,
            language: scan.result.restaurantLanguage
        )
    }

    private func formattedSubtotal(scan: ScanPayload, quantities: [Int: Int]) -> String? {
        var total: Double = 0
        var selectedCount = 0
        for (idx, qty) in quantities where qty > 0 {
            guard idx >= 0 && idx < scan.result.dishes.count,
                  let unit = scan.result.dishes[idx].numericPrice else {
                // Never show a misleading partial sum when any selected item lacks a parseable price.
                return nil
            }
            total += unit * Double(qty)
            selectedCount += qty
        }
        guard selectedCount > 0, total > 0 else { return nil }
        let rounded = (total * 100).rounded() / 100
        let hasFraction = abs(rounded.truncatingRemainder(dividingBy: 1)) > 0.001
        let nf = NumberFormatter()
        nf.numberStyle = .decimal
        nf.minimumFractionDigits = hasFraction ? 2 : 0
        nf.maximumFractionDigits = hasFraction ? 2 : 0
        let formatted = nf.string(from: NSNumber(value: rounded)) ?? "\(rounded)"
        if scan.result.currency?.uppercased() == "KRW" || scan.result.restaurantLanguage == "Korean" {
            return "\(formatted)원"
        }
        if let currency = scan.result.currency, !currency.isEmpty {
            return "\(formatted) \(currency)"
        }
        return formatted
    }

    private func floatingOrderBar(messageId: String, scan: ScanPayload, quantities: [Int: Int]) -> some View {
        let totalCount = quantities.values.reduce(0, +)
        let subtotal = formattedSubtotal(scan: scan, quantities: quantities)

        return HStack(spacing: 10) {
            Button {
                Haptics.light()
                selectedOrderQuantities.removeValue(forKey: messageId)
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 28, height: 28)
                    .background(Color.black.opacity(0.06), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.t("Clear selection", ru: "Очистить выбор", ko: "선택 초기화"))

            VStack(alignment: .leading, spacing: 1) {
                Text(L10n.t(
                    "\(totalCount) selected",
                    ru: "Выбрано: \(totalCount)",
                    ko: "\(totalCount)개 선택됨"
                ))
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.textPrimary)

                if let subtotal {
                    Text(subtotal)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.greenDark)
                }
            }

            Spacer(minLength: 6)

            Button {
                openMultiOrderSheet(scan: scan, quantities: quantities)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "text.bubble.fill")
                        .font(.caption.weight(.bold))
                    Text(L10n.t(
                        "Order (\(totalCount))",
                        ru: "Заказать (\(totalCount))",
                        ko: "주문하기 (\(totalCount))"
                    ))
                    .font(.subheadline.weight(.bold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Theme.green, in: Capsule())
            }
            .buttonStyle(BouncyButtonStyle(scale: 0.95))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .mmGlassCard(cornerRadius: 22, tint: Theme.green.opacity(0.10))
        .shadow(color: Theme.greenDark.opacity(0.12), radius: 12, y: 4)
    }

    private func fullMenuAccordion(scan: ScanPayload, messageId: String, scrollProxy: ScrollViewProxy) -> some View {
        let isOpen = expandedMenus.contains(messageId)
        let activeCategory = selectedMenuCategory[messageId] ?? .all
        let quantities = selectedOrderQuantities[messageId] ?? [:]

        // Build ordered category tabs containing only categories present in this menu
        let indexedDishes = Array(scan.result.dishes.enumerated())
        var categoryCounts: [MenuCategory: Int] = [:]
        for (_, dish) in indexedDishes {
            categoryCounts[dish.resolvedCategory, default: 0] += 1
        }
        let availableCategories: [MenuCategory] = [.all] + MenuCategory.allCases.filter {
            $0 != .all && (categoryCounts[$0] ?? 0) > 0
        }
        let filteredDishes = activeCategory == .all
            ? indexedDishes
            : indexedDishes.filter { $0.element.resolvedCategory == activeCategory }

        return VStack(spacing: 0) {
            Button {
                Haptics.light()
                withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                    if isOpen {
                        expandedMenus.remove(messageId)
                    } else {
                        expandedMenus.insert(messageId)
                        isAutoScrollEnabled = false
                    }
                }
                if !isOpen {
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(60))
                        withAnimation(.easeInOut(duration: 0.36)) {
                            scrollProxy.scrollTo("full-menu-\(messageId)", anchor: .top)
                        }
                        try? await Task.sleep(for: .milliseconds(220))
                        withAnimation(.easeInOut(duration: 0.25)) {
                            scrollProxy.scrollTo("full-menu-\(messageId)", anchor: .top)
                        }
                        try? await Task.sleep(for: .milliseconds(280))
                        scheduleCompanionSettle(delayMs: 80)
                    }
                }
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "list.bullet.rectangle.portrait")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.green)
                    Text(L10n.t(
                        "Full translated menu (\(scan.result.dishes.count))",
                        ru: "Всё меню (\(scan.result.dishes.count))",
                        ko: "전체 번역 메뉴 (\(scan.result.dishes.count))"
                    ))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.greenDark)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.green)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .padding(.horizontal, 15)
                .padding(.vertical, 13)
            }
            .buttonStyle(.plain)

            if isOpen {
                Divider()

                if let notes = scan.result.menuNotes, !notes.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(notes, id: \.self) { note in
                            HStack(alignment: .top, spacing: 6) {
                                Image(systemName: "info.circle.fill")
                                    .font(.caption2)
                                    .foregroundStyle(Theme.greenDark)
                                    .padding(.top, 2)
                                Text(note)
                                    .font(.caption)
                                    .foregroundStyle(Theme.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Theme.greenSoft.opacity(0.45))
                    Divider()
                }

                if availableCategories.count > 2 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            ForEach(availableCategories) { cat in
                                let count = cat == .all ? scan.result.dishes.count : (categoryCounts[cat] ?? 0)
                                let isSelected = activeCategory == cat
                                Button {
                                    Haptics.light()
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                                        selectedMenuCategory[messageId] = cat
                                    }
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: cat.icon)
                                            .font(.caption2.weight(.semibold))
                                        Text("\(cat.label) (\(count))")
                                            .font(.caption.weight(.semibold))
                                    }
                                    .foregroundStyle(isSelected ? .white : Theme.greenDark)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 7)
                                    .background(
                                        isSelected
                                            ? AnyShapeStyle(Theme.green)
                                            : AnyShapeStyle(Theme.greenSoft.opacity(0.65)),
                                        in: Capsule()
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                    }
                    Divider()
                }

                VStack(spacing: 0) {
                    ForEach(Array(filteredDishes.enumerated()), id: \.element.offset) { rowPos, pair in
                        let idx = pair.offset
                        let dish = pair.element
                        let rank = scan.result.topPicks.firstIndex { $0.index == idx } ?? -1
                        let pick = rank >= 0 ? scan.result.topPicks[rank] : DishPick(index: idx)
                        let hit = dish.matchingAllergens(for: appState.userAllergies)
                        let dietWarn = dish.dietViolation(for: appState.profile?.diet)
                        let qty = quantities[idx] ?? 0
                        let isChecked = qty > 0
                        let isBeverage = dish.resolvedCategory == .drinks || dish.resolvedCategory == .alcohol

                        HStack(spacing: 10) {
                            // Multi-select checkbox
                            Button {
                                toggleDishSelection(messageId: messageId, dishIndex: idx)
                            } label: {
                                Image(systemName: isChecked ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 22, weight: .semibold))
                                    .foregroundStyle(isChecked ? Theme.green : Theme.textSecondary.opacity(0.45))
                                    .frame(width: 28, height: 36)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(isChecked
                                ? L10n.t("Deselect \(dish.displayName)", ru: "Снять выбор: \(dish.displayName)", ko: "\(dish.displayName) 선택 해제")
                                : L10n.t("Select \(dish.displayName)", ru: "Выбрать: \(dish.displayName)", ko: "\(dish.displayName) 선택"))

                            Button {
                                Haptics.light()
                                appState.dishSheet = DishSheetSelection(scan: scan, pick: pick, rank: rank)
                            } label: {
                                HStack(spacing: 10) {
                                    DishPhotoView(
                                        dish: dish,
                                        imageURLString: pick.image,
                                        height: 50,
                                        cornerRadius: 12,
                                        smallPlaceholder: true
                                    )
                                    .frame(width: 50, height: 50)

                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(alignment: .firstTextBaseline) {
                                            Text(dish.displayName)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(Theme.textPrimary)
                                                .lineLimit(1)
                                            Spacer(minLength: 4)
                                            if !dish.price.isEmpty {
                                                Text(dish.price)
                                                    .font(.caption.weight(.semibold))
                                                    .foregroundStyle(Theme.textSecondary)
                                            }
                                        }
                                        HStack(spacing: 4) {
                                            Text(dish.originalName)
                                                .lineLimit(1)
                                            if let portion = dish.portion, !portion.isEmpty {
                                                Text("· \(portion)")
                                                    .foregroundStyle(Theme.greenDark)
                                                    .lineLimit(1)
                                            } else if !isBeverage || dish.spice > 0 {
                                                Text("·")
                                                PeppersView(level: dish.spice)
                                            }
                                            if rank >= 0 {
                                                Text("#\(rank + 1)")
                                                    .font(.caption2.weight(.bold))
                                                    .foregroundStyle(Theme.greenDark)
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 1)
                                                    .background(Theme.greenSoft, in: Capsule())
                                            }
                                        }
                                        .font(.caption)
                                        .foregroundStyle(Theme.textSecondary)

                                        if !hit.isEmpty {
                                            Label(
                                                L10n.t(
                                                    "Contains \(TasteOptions.localizedAllergenList(hit))",
                                                    ru: "Содержит: \(TasteOptions.localizedAllergenList(hit))",
                                                    ko: "포함: \(TasteOptions.localizedAllergenList(hit))"
                                                ),
                                                systemImage: "exclamationmark.triangle.fill"
                                            )
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(.red)
                                        } else if let dietWarn {
                                            Label(TasteOptions.localizedDietWarning(dietWarn), systemImage: "exclamationmark.triangle.fill")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(.orange)
                                        } else if !dish.description.isEmpty {
                                            Text(dish.description)
                                                .font(.caption)
                                                .foregroundStyle(Theme.textSecondary)
                                                .lineLimit(1)
                                        }
                                    }
                                }
                            }
                            .buttonStyle(.plain)

                            if isChecked {
                                HStack(spacing: 4) {
                                    Button {
                                        adjustDishQuantity(messageId: messageId, dishIndex: idx, delta: -1)
                                    } label: {
                                        Image(systemName: "minus")
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(Theme.greenDark)
                                            .frame(width: 30, height: 30)
                                            .background(Theme.greenSoft, in: Circle())
                                            .contentShape(Circle())
                                    }
                                    .buttonStyle(.plain)

                                    Text("\(qty)")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(Theme.textPrimary)
                                        .frame(minWidth: 16)

                                    Button {
                                        adjustDishQuantity(messageId: messageId, dishIndex: idx, delta: 1)
                                    } label: {
                                        Image(systemName: "plus")
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(.white)
                                            .frame(width: 30, height: 30)
                                            .background(Theme.green, in: Circle())
                                            .contentShape(Circle())
                                    }
                                    .buttonStyle(.plain)
                                }
                                .transition(.scale(scale: 0.85).combined(with: .opacity))
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(isChecked ? Theme.green.opacity(0.06) : Color.clear)

                        if rowPos < filteredDishes.count - 1 {
                            Divider().padding(.leading, 50)
                        }
                    }
                }
            }
        }
        .mmGlassCard(cornerRadius: 18)
    }

    // MARK: - Thinking Indicator

    private func thinkingRow(_ label: String) -> some View {
        HStack(spacing: 8) {
            ProgressView()
                .tint(Theme.green)
            Text(label)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.greenDark)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .mmGlassCapsule(tint: Theme.green.opacity(0.12))
        .background(
            GeometryReader { geo in
                Color.clear.preference(
                    key: CompanionAnchorKey.self,
                    value: [
                        CompanionAnchor(
                            id: "busy-indicator",
                            minX: geo.frame(in: .named("chat-stage")).minX,
                            minY: geo.frame(in: .named("chat-stage")).minY,
                            mood: .think,
                            messageIndex: appState.messages.count
                        )
                    ]
                )
            }
        )
        .padding(.top, 34)
    }

    // MARK: - Welcome Green CTA ("Add menu photo") & Floating Liquid Glass Composer Bar

    private var shouldShowStartPhotoCTA: Bool {
        appState.onboardingStep == 3
            && appState.busyLabel == nil
            && !isInputFocused
            && appState.messages.count == 1
            && appState.messages.first?.role == .assistant
    }

    private var startPhotoCTABar: some View {
        Button {
            Haptics.medium()
            isInputFocused = false
            isAutoScrollEnabled = true
            appState.showMenuPhotoSheet = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "camera.fill")
                    .font(.system(size: 17, weight: .semibold))
                Text(L10n.t("Add menu photo", ru: "Добавить фото меню", ko: "메뉴 사진 추가"))
                    .font(.headline.weight(.semibold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(
                LinearGradient(
                    colors: [Theme.green, Theme.greenDark],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: Capsule()
            )
            .shadow(color: Theme.greenDark.opacity(0.28), radius: 14, y: 6)
        }
        .buttonStyle(BouncyButtonStyle(scale: 0.96))
        .accessibilityLabel(L10n.t("Add menu photo", ru: "Добавить фото меню", ko: "메뉴 사진 추가"))
    }

    private var composerBar: some View {
        GlassGroup(spacing: 10) {
            HStack(alignment: .bottom, spacing: 10) {
                Button {
                    Haptics.light()
                    isInputFocused = false
                    isAutoScrollEnabled = true
                    appState.showMenuPhotoSheet = true
                } label: {
                    Image(systemName: "camera")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(appState.onboardingStep == 3 && appState.busyLabel == nil ? Theme.greenDark : .secondary)
                        .frame(width: 42, height: 42)
                        .mmGlassCircle(
                            tint: appState.onboardingStep == 3 ? Theme.green.opacity(0.18) : nil,
                            interactive: true
                        )
                }
                .buttonStyle(BouncyButtonStyle(scale: 0.92))
                .disabled(appState.onboardingStep != 3 || appState.busyLabel != nil)
                .accessibilityLabel(L10n.t("Add menu photo", ru: "Добавить фото меню", ko: "메뉴 사진 추가"))

                TextField(
                    appState.onboardingStep == 3
                        ? L10n.t(
                            "Ask \(appState.selectedMascot.displayName) or snap a menu…",
                            ru: "Спроси \(appState.selectedMascot.displayName) или сфоткай меню…",
                            ko: "\(appState.selectedMascot.displayName)에게 물어보거나 메뉴를 찍어보세요…"
                        )
                        : L10n.t("Type your answer…", ru: "Введите ответ…", ko: "답변을 입력하세요…"),
                    text: $inputText,
                    axis: .vertical
                )
                .lineLimit(1...4)
                .focused($isInputFocused)
                .padding(.horizontal, 15)
                .padding(.vertical, 10)
                .mmGlassCapsule()

                Button {
                    Haptics.light()
                    isAutoScrollEnabled = true
                    let text = inputText
                    inputText = ""
                    isInputFocused = false
                    Task { await appState.sendMessage(text) }
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 42, height: 42)
                        .mmGlassCircle(
                            tint: canSend ? Theme.green : Color(.systemGray3),
                            interactive: true
                        )
                        .contentShape(Circle())
                }
                .disabled(!canSend)
                .buttonStyle(BouncyButtonStyle(scale: 0.92))
                .accessibilityLabel(L10n.t("Send", ru: "Отправить", ko: "보내기"))
            }
        }
    }

    /// Maps previously persisted default English quick-reply chips into the active UI language.
    private func localizedQuickReply(_ raw: String) -> String {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "try a sample korean menu":
            return L10n.t("Try a sample Korean menu", ru: "Попробовать пример корейского меню", ko: "샘플 한국 메뉴 체험하기")
        case "other options":
            return L10n.t("Other options", ru: "Другие варианты", ko: "다른 메뉴 보기")
        case "soup":
            return L10n.t("Soup", ru: "Суп", ko: "국물 요리")
        default:
            return raw
        }
    }

    /// Auto-closes an in-progress `**bold**` span while streaming so raw asterisks never flicker.
    private func streamingMarkdown(_ partial: String) -> String {
        let trimmed = partial.hasSuffix("*") && !partial.hasSuffix("**")
            ? String(partial.dropLast())
            : partial
        let boldMarkers = trimmed.components(separatedBy: "**").count - 1
        let closed = boldMarkers.isMultiple(of: 2) ? trimmed : (trimmed + "**")
        return closed + " ●"
    }

    private var headerMood: MascotMood {
        if appState.busyLabel != nil { return .think }
        if let lastMood = appState.messages.last(where: { $0.role == .assistant })?.mood {
            return lastMood
        }
        return .happy
    }

    private var canSend: Bool {
        appState.onboardingStep >= 0
            && !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && appState.busyLabel == nil
    }
}

// MARK: - Apple-Style Full-Bleed Snapping Dish Carousel

private struct DishPicksCarouselView: View {
    let scan: ScanPayload
    let userAllergies: [String]
    let onSelect: (DishPick, Int) -> Void

    @State private var activeRank: Int? = 0

    private let cardWidth: CGFloat = 276
    private let cardRadius: CGFloat = 22

    var body: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(Array(scan.result.topPicks.enumerated()), id: \.offset) { rank, pick in
                        if pick.index >= 0 && pick.index < scan.result.dishes.count {
                            let dish = scan.result.dishes[pick.index]
                            let hit = dish.matchingAllergens(for: userAllergies)
                            dishCard(dish: dish, pick: pick, rank: rank, hit: hit)
                                .id(rank)
                                .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                                    content
                                        .scaleEffect(phase.isIdentity ? 1.0 : 0.96)
                                        .opacity(phase.isIdentity ? 1.0 : 0.90)
                                }
                        }
                    }
                }
                .scrollTargetLayout()
                .padding(.vertical, 8)
            }
            .contentMargins(.horizontal, 18, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollBounceBehavior(.always)
            .scrollPosition(id: $activeRank)
            .scrollClipDisabled()
            .onChange(of: activeRank) { _, newValue in
                if newValue != nil {
                    Haptics.selection()
                }
            }

            if scan.result.topPicks.count > 1 {
                HStack(spacing: 6) {
                    ForEach(0..<scan.result.topPicks.count, id: \.self) { idx in
                        let isCurrent = (activeRank ?? 0) == idx
                        Capsule()
                            .fill(isCurrent ? Theme.green : Theme.greenBorder)
                            .frame(width: isCurrent ? 18 : 6, height: 6)
                            .animation(.spring(response: 0.28, dampingFraction: 0.78), value: activeRank)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func dishCard(dish: Dish, pick: DishPick, rank: Int, hit: [String]) -> some View {
        Button {
            onSelect(pick, rank)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .topLeading) {
                    DishPhotoView(dish: dish, imageURLString: pick.image, height: 158)
                        .frame(width: cardWidth, height: 158)
                        .clipped()

                    Text(L10n.t("#\(rank + 1) Pick", ru: "Выбор #\(rank + 1)", ko: "추천 #\(rank + 1)"))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Theme.green.opacity(0.92), in: Capsule())
                        .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
                        .padding(12)
                }

                VStack(alignment: .leading, spacing: 6) {
                    if !pick.reason.isEmpty {
                        HStack(spacing: 4) {
                            Image(systemName: "sparkles")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Theme.green)
                            Text(pick.reason)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Theme.greenDark)
                                .lineLimit(2)
                        }
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(dish.displayName)
                            .font(.headline.weight(.bold))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if !dish.price.isEmpty {
                            Text(dish.price)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }

                    HStack(spacing: 5) {
                        Text(dish.originalName)
                            .lineLimit(1)
                        Text("·")
                        PeppersView(level: dish.spice)
                        if let kcal = dish.kcal {
                            Text(L10n.t("· ~\(kcal) kcal", ru: "· ~\(kcal) ккал", ko: "· ~\(kcal) kcal"))
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)

                    if !hit.isEmpty {
                        Label(
                            L10n.t(
                                "Contains \(TasteOptions.localizedAllergenList(hit))",
                                ru: "Содержит: \(TasteOptions.localizedAllergenList(hit))",
                                ko: "포함: \(TasteOptions.localizedAllergenList(hit))"
                            ),
                            systemImage: "exclamationmark.triangle.fill"
                        )
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.red)
                    }

                    HStack(spacing: 4) {
                        Text(L10n.t("View details", ru: "Подробнее", ko: "상세 보기"))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.green)
                    .padding(.top, 2)
                }
                .padding(14)
            }
            .frame(width: cardWidth, alignment: .leading)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: cardRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
                    .stroke(Theme.greenBorder.opacity(0.85), lineWidth: 1)
            )
            .shadow(color: Theme.greenDark.opacity(0.11), radius: 14, y: 6)
        }
        .buttonStyle(BouncyButtonStyle(scale: 0.97))
    }
}

private extension View {
    /// Tracks user scroll phase and bottom proximity natively on iOS 18+ without
    /// attaching a competing DragGesture that fights UIScrollView or keyboard dismissal.
    @ViewBuilder
    func mmChatScrollTracking(
        isNearBottom: Binding<Bool>,
        userIsDragging: Binding<Bool>,
        isAutoScrollEnabled: Binding<Bool>,
        scrollOffsetY: Binding<CGFloat>
    ) -> some View {
        if #available(iOS 18.0, *) {
            self
                .onScrollPhaseChange { _, newPhase in
                    switch newPhase {
                    case .interacting, .tracking:
                        userIsDragging.wrappedValue = true
                        isAutoScrollEnabled.wrappedValue = false
                    case .idle:
                        userIsDragging.wrappedValue = false
                        if isNearBottom.wrappedValue {
                            isAutoScrollEnabled.wrappedValue = true
                        }
                    default:
                        break
                    }
                }
                .onScrollGeometryChange(for: CGFloat.self) { geo in
                    geo.contentOffset.y
                } action: { _, newY in
                    if abs(scrollOffsetY.wrappedValue - newY) > 2 {
                        scrollOffsetY.wrappedValue = newY
                    }
                }
                .onScrollGeometryChange(for: Bool.self) { geo in
                    let distanceFromBottom = geo.contentSize.height - geo.visibleRect.maxY
                    return distanceFromBottom <= 80
                } action: { _, near in
                    if isNearBottom.wrappedValue != near {
                        isNearBottom.wrappedValue = near
                    }
                    if near && !userIsDragging.wrappedValue {
                        isAutoScrollEnabled.wrappedValue = true
                    }
                }
        } else {
            self
        }
    }
}

/// Progressive Apple-style feathered blur + soft surface fade at the top of the chat
/// so messages dissolve smoothly under the header with no hard translucent bar seam.
private struct TopProgressiveBlurOverlay: View {
    var body: some View {
        ZStack(alignment: .top) {
            Rectangle()
                .fill(.ultraThinMaterial)
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .black, location: 0.0),
                            .init(color: .black.opacity(0.92), location: 0.52),
                            .init(color: .black.opacity(0.45), location: 0.78),
                            .init(color: .clear, location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

            Rectangle()
                .fill(.regularMaterial)
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .black, location: 0.0),
                            .init(color: .black.opacity(0.85), location: 0.42),
                            .init(color: .clear, location: 0.78)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

            LinearGradient(
                stops: [
                    .init(color: Theme.surface, location: 0.0),
                    .init(color: Theme.surface, location: 0.72),
                    .init(color: Theme.surface.opacity(0.28), location: 0.88),
                    .init(color: Theme.surface.opacity(0.0), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .frame(height: 92)
        .allowsHitTesting(false)
    }
}

// MARK: - Single Chat Companion Anchor Tracking

private struct CompanionAnchor: Equatable {
    let id: String
    var minX: CGFloat = 0
    let minY: CGFloat
    let mood: MascotMood
    var messageIndex: Int = 0
    var isPhoto: Bool = false
}

private struct CompanionAnchorKey: PreferenceKey {
    static var defaultValue: [CompanionAnchor] = []
    static func reduce(value: inout [CompanionAnchor], nextValue: () -> [CompanionAnchor]) {
        value.append(contentsOf: nextValue())
    }
}

// MARK: - Full-Screen Zoomable Menu Photo Viewer

private struct ViewedPhoto: Identifiable {
    let id: String
    let image: UIImage
}

private struct MenuPhotoViewer: View {
    let image: UIImage
    let onDismiss: () -> Void

    @State private var zoomScale: CGFloat = 1.0
    @State private var resetTrigger = 0
    @State private var dragOffsetY: CGFloat = 0

    private var backdropOpacity: Double {
        let progress = min(1.0, abs(dragOffsetY) / 260.0)
        return max(0.35, 1.0 - progress * 0.65)
    }

    var body: some View {
        ZStack {
            Color.black
                .opacity(backdropOpacity)
                .ignoresSafeArea()

            ZoomablePhotoScrollView(
                image: image,
                zoomScale: $zoomScale,
                resetTrigger: resetTrigger
            )
            .ignoresSafeArea()
            .offset(y: dragOffsetY)
            .simultaneousGesture(
                DragGesture(minimumDistance: 24, coordinateSpace: .global)
                    .onChanged { value in
                        guard zoomScale <= 1.02,
                              value.translation.height > abs(value.translation.width) else { return }
                        dragOffsetY = value.translation.height
                    }
                    .onEnded { value in
                        guard zoomScale <= 1.02 else {
                            dragOffsetY = 0
                            return
                        }
                        let dy = value.translation.height
                        if dy > abs(value.translation.width),
                           dy > 120 || value.predictedEndTranslation.height > 260 {
                            Haptics.light()
                            onDismiss()
                        } else {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                dragOffsetY = 0
                            }
                        }
                    }
            )

            VStack {
                HStack(spacing: 10) {
                    if zoomScale > 1.05 {
                        Button {
                            Haptics.light()
                            resetTrigger += 1
                        } label: {
                            HStack(spacing: 6) {
                                Text(String(format: "%.1f×", zoomScale))
                                    .font(.caption.weight(.bold).monospacedDigit())
                                Text("·")
                                Text(L10n.t("Reset", ru: "Сброс", ko: "원래 크기"))
                                    .font(.caption.weight(.semibold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(.ultraThinMaterial, in: Capsule())
                            .environment(\.colorScheme, .dark)
                        }
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                    }

                    Spacer()

                    Button {
                        Haptics.light()
                        onDismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(.ultraThinMaterial, in: Circle())
                            .environment(\.colorScheme, .dark)
                    }
                    .accessibilityLabel(L10n.t("Close", ru: "Закрыть", ko: "닫기"))
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)

                Spacer()
            }
            .animation(.easeOut(duration: 0.18), value: zoomScale > 1.05)
        }
        .statusBarHidden(false)
    }
}

private struct ZoomablePhotoScrollView: UIViewRepresentable {
    let image: UIImage
    @Binding var zoomScale: CGFloat
    let resetTrigger: Int

    func makeCoordinator() -> Coordinator {
        Coordinator(zoomScale: $zoomScale)
    }

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = CenteringZoomScrollView()
        scrollView.delegate = context.coordinator
        scrollView.minimumZoomScale = 1.0
        scrollView.maximumZoomScale = 6.0
        scrollView.bouncesZoom = true
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.backgroundColor = .clear
        scrollView.contentInsetAdjustmentBehavior = .never

        let imageView = UIImageView(image: image)
        imageView.contentMode = .scaleAspectFit
        imageView.isUserInteractionEnabled = true
        scrollView.addSubview(imageView)
        scrollView.zoomedImageView = imageView
        context.coordinator.imageView = imageView
        context.coordinator.scrollView = scrollView

        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        scrollView.addGestureRecognizer(doubleTap)

        return scrollView
    }

    func updateUIView(_ uiView: UIScrollView, context: Context) {
        if context.coordinator.imageView?.image !== image {
            context.coordinator.imageView?.image = image
            uiView.setNeedsLayout()
        }
        if context.coordinator.lastResetTrigger != resetTrigger {
            context.coordinator.lastResetTrigger = resetTrigger
            uiView.setZoomScale(1.0, animated: true)
        }
    }

    final class CenteringZoomScrollView: UIScrollView {
        weak var zoomedImageView: UIImageView?
        private var lastBoundsSize: CGSize = .zero

        override func layoutSubviews() {
            super.layoutSubviews()
            guard let imageView = zoomedImageView, bounds.width > 0, bounds.height > 0 else { return }
            if bounds.size != lastBoundsSize {
                lastBoundsSize = bounds.size
                let fitSize = aspectFitSize(for: imageView.image?.size ?? bounds.size, in: bounds.size)
                zoomScale = 1.0
                imageView.frame = CGRect(origin: .zero, size: fitSize)
                contentSize = fitSize
            }
            centerImageView()
        }

        func centerImageView() {
            guard let imageView = zoomedImageView else { return }
            let xOffset = max(0, (bounds.width - imageView.frame.width) * 0.5)
            let yOffset = max(0, (bounds.height - imageView.frame.height) * 0.5)
            imageView.frame.origin = CGPoint(x: xOffset, y: yOffset)
        }

        private func aspectFitSize(for imageSize: CGSize, in container: CGSize) -> CGSize {
            guard imageSize.width > 0, imageSize.height > 0 else { return container }
            let scale = min(container.width / imageSize.width, container.height / imageSize.height)
            return CGSize(width: floor(imageSize.width * scale), height: floor(imageSize.height * scale))
        }
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        @Binding var zoomScale: CGFloat
        weak var imageView: UIImageView?
        weak var scrollView: CenteringZoomScrollView?
        var lastResetTrigger = 0

        init(zoomScale: Binding<CGFloat>) {
            _zoomScale = zoomScale
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            imageView
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            (scrollView as? CenteringZoomScrollView)?.centerImageView()
            let scale = scrollView.zoomScale
            DispatchQueue.main.async {
                self.zoomScale = scale
            }
        }

        @objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            guard let scrollView, let imageView else { return }
            if scrollView.zoomScale > 1.05 {
                scrollView.setZoomScale(1.0, animated: true)
            } else {
                let targetScale: CGFloat = 2.6
                let point = gesture.location(in: imageView)
                let width = scrollView.bounds.width / targetScale
                let height = scrollView.bounds.height / targetScale
                let rect = CGRect(x: point.x - width * 0.5, y: point.y - height * 0.5, width: width, height: height)
                scrollView.zoom(to: rect, animated: true)
            }
        }
    }
}
