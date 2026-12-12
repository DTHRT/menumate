import PhotosUI
import SwiftUI

struct ChatView: View {
    @Bindable var appState: AppState

    @State private var inputText = ""
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var showPhotoPicker = false
    @State private var showCamera = false
    @State private var expandedMenus: Set<String> = []
    @State private var isAutoScrollEnabled = true
    @State private var userIsDragging = false
    @State private var isNearBottom = true
    @State private var scrollOffsetY: CGFloat = 0
    @State private var companionRestScrollY: CGFloat = 0
    @State private var scrollTask: Task<Void, Never>?
    @State private var lastStreamScrollAt: Date = .distantPast
    @State private var companionHasArrived = false
    @State private var companionTargetId: String?
    @State private var companionMessageIndex: Int = 0
    @State private var companionX: CGFloat = -84
    @State private var companionY: CGFloat = 180
    @State private var companionHopY: CGFloat = 0
    @State private var companionPlaneAngle: Double = 0
    @State private var companionMode: CompanionTravelMode = .standing
    @State private var companionStandingMood: MascotMood = .happy
    @State private var companionMoveTask: Task<Void, Never>?
    @State private var companionScanTask: Task<Void, Never>?
    @State private var companionSettleTask: Task<Void, Never>?
    @State private var latestAnchors: [CompanionAnchor] = []
    @State private var latestStageHeight: CGFloat = 0
    @State private var companionScanOffsetY: CGFloat = 0
    @State private var companionLandingSquashY: CGFloat = 1.0
    @State private var parkedPlaneVisible = false
    @State private var parkedPlaneX: CGFloat = -110
    @State private var parkedPlaneY: CGFloat = 180
    @State private var parkedPlaneOpacity: Double = 0
    @FocusState private var isInputFocused: Bool

    private enum CompanionTravelMode {
        case standing
        case walking
        case flying
        case inspecting
    }

    private var activeCompanionMood: MascotMood {
        switch companionMode {
        case .standing: return companionStandingMood
        case .walking: return .walk
        case .flying: return .plane
        case .inspecting: return .inspect
        }
    }

    var body: some View {
        NavigationStack {
            GeometryReader { stageGeo in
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
                                        .id(message.id)
                                }

                                if let busy = appState.busyLabel {
                                    thinkingRow(busy)
                                        .padding(.horizontal, 16)
                                        .id("busy-indicator")
                                }

                                Color.clear
                                    .frame(height: 12)
                                    .id("bottom-anchor")
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 64)
                        }
                        .scrollDismissesKeyboard(.interactively)
                        .mmChatScrollTracking(
                            isNearBottom: $isNearBottom,
                            userIsDragging: $userIsDragging,
                            isAutoScrollEnabled: $isAutoScrollEnabled,
                            scrollOffsetY: $scrollOffsetY
                        )
                        .onChange(of: appState.messages.count) { _, _ in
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
                                scheduleScrollToBottom(proxy, animated: true, delayMs: 0)
                            } label: {
                                Image(systemName: "arrow.down")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(Theme.greenDark)
                                    .frame(width: 38, height: 38)
                                    .mmGlassCircle(tint: Theme.green.opacity(0.14), interactive: true)
                            }
                            .buttonStyle(BouncyButtonStyle(scale: 0.92))
                            .padding(.trailing, 18)
                            .padding(.bottom, 12)
                            .transition(.scale(scale: 0.85).combined(with: .opacity))
                            .accessibilityLabel("Scroll to latest message")
                        }
                    }
                        .animation(.easeOut(duration: 0.2), value: isNearBottom)
                    }

                    // Empty parked airplane left on the runway while the companion visibly hops out of the cockpit,
                    // then gently taxis away off the left edge
                    if parkedPlaneVisible {
                        Image("mascot_plane_empty")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 88, height: 88)
                            .shadow(color: Theme.greenDark.opacity(0.14), radius: 10, y: 5)
                            .opacity(parkedPlaneOpacity)
                            .offset(x: parkedPlaneX, y: parkedPlaneY)
                            .allowsHitTesting(false)
                            .zIndex(4)
                    }

                    // ONE single living companion in the chat — stands & blinks, walks with visible alternating steps,
                    // swoops in on an airplane & visibly hops out of the cockpit when scrolled far,
                    // and walks right up to menu photos with a magnifying glass to read them line by line!
                    if companionHasArrived {
                        ZStack(alignment: .leading) {
                            if companionMode == .flying {
                                // Subtle trailing cloud puffs behind the airplane tail
                                HStack(spacing: 4) {
                                    Circle().fill(Color.white.opacity(0.75)).frame(width: 8, height: 8)
                                    Circle().fill(Color.white.opacity(0.55)).frame(width: 11, height: 11)
                                }
                                .offset(x: -14, y: 12)
                            }
                            MascotView(
                                character: appState.selectedMascot,
                                mood: activeCompanionMood,
                                size: companionMode == .flying ? 88 : (companionMode == .inspecting ? 68 : 60),
                                animated: true,
                                shape: .plain
                            )
                        }
                        .scaleEffect(x: 1.0, y: companionLandingSquashY, anchor: .bottom)
                        .rotationEffect(.degrees(companionMode == .flying ? companionPlaneAngle : 0))
                        .offset(x: companionX, y: companionY + companionHopY + companionScanOffsetY)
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
                        scheduleCompanionSettle(delayMs: 220)
                    }
                }
            }
            .overlay(alignment: .top) {
                ZStack(alignment: .top) {
                    TopProgressiveBlurOverlay()

                    ZStack {
                        Button {
                            Haptics.light()
                            appState.showMascotPicker = true
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "pawprint.fill")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(Theme.greenDark)
                                Text(appState.selectedMascot.displayName)
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(Theme.textPrimary)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundStyle(Theme.textSecondary.opacity(0.75))
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(.ultraThinMaterial, in: Capsule())
                            .overlay(
                                Capsule()
                                    .stroke(Color.white.opacity(0.75), lineWidth: 0.85)
                            )
                            .shadow(color: Theme.greenDark.opacity(0.08), radius: 8, y: 2)
                        }
                        .buttonStyle(BouncyButtonStyle(scale: 0.94))
                        .accessibilityLabel("Switch mascot (\(appState.selectedMascot.displayName))")

                        if appState.onboardingStep == 3 {
                            HStack {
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
                                .accessibilityLabel("New chat")
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                composerBar
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
                    .padding(.bottom, 10)
            }
            .toolbar(.hidden, for: .navigationBar)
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

        // While user is scrolling or decelerating, gently keep current target aligned if it's still on-screen,
        // and wait for scrolling to settle before making ONE calm trip to the final destination!
        let topBound: CGFloat = 88
        let bottomBound: CGFloat = max(topBound + 80, stageHeight - 172)
        if let currentId = companionTargetId,
           let current = anchors.first(where: { $0.id == currentId }),
           current.minY >= topBound - 30 && current.minY <= bottomBound + 20,
           companionMode == .standing || companionMode == .inspecting {
            let clampedY = min(max(current.minY - 6, topBound), bottomBound - 36)
            if abs(clampedY - companionY) > 1.5 {
                companionY = clampedY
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

        let topBound: CGFloat = 104
        let bottomBound: CGFloat = max(topBound + 40, stageHeight - 125)
        let visible = anchors.filter { $0.minY >= topBound - 36 && $0.minY <= bottomBound + 24 }
        guard !visible.isEmpty else { return }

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
        } else if isNearBottom,
                  let latest = visible.filter({ !$0.isPhoto }).max(by: { $0.minY < $1.minY }) {
            target = latest
        } else {
            let focusY = stageHeight * 0.42
            let textAnchors = visible.filter { !$0.isPhoto }
            let pool = textAnchors.isEmpty ? visible : textAnchors
            target = pool.min(by: { abs($0.minY - focusY) < abs($1.minY - focusY) }) ?? visible[0]
        }

        let clampedY = min(max(target.minY - 6, topBound), bottomBound - 36)
        // Place the companion right at the actual uploaded photo's left edge so the extended magnifying glass
        // reaches the photo border without covering menu text or blocking taps (.allowsHitTesting(false))
        let desiredX: CGFloat = target.isPhoto ? max(8, target.minX - 62) : 10

        // First entrance: walk smoothly in from left edge with visible alternating footsteps
        if !companionHasArrived {
            companionHasArrived = true
            companionTargetId = target.id
            companionMessageIndex = target.messageIndex
            companionRestScrollY = scrollOffsetY
            companionStandingMood = target.mood
            companionY = clampedY
            companionX = -82
            companionMode = .walking

            withAnimation(.easeInOut(duration: 1.45)) {
                companionX = desiredX
            }
            companionMoveTask?.cancel()
            companionMoveTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(1480))
                guard !Task.isCancelled else { return }
                if target.isPhoto {
                    startPhotoInspection()
                } else {
                    companionMode = .standing
                }
            }
            return
        }

        // Same target moving while scrolling: stay smoothly aligned beside it
        if target.id == companionTargetId {
            companionStandingMood = target.mood
            if companionMode != .flying {
                if abs(clampedY - companionY) > 1.5 {
                    companionY = clampedY
                }
                if companionMode == .standing && abs(companionX - desiredX) > 2 {
                    withAnimation(.easeInOut(duration: 0.45)) {
                        companionX = desiredX
                    }
                }
            }
            return
        }

        // Switching to a new target — always clean up any in-flight landing/parked plane first!
        let viewportDistance = abs(clampedY - companionY)
        let scrollTravelDistance = abs(scrollOffsetY - companionRestScrollY)
        let messageJump = abs(target.messageIndex - companionMessageIndex)
        companionTargetId = target.id
        companionMessageIndex = target.messageIndex
        companionRestScrollY = scrollOffsetY
        companionStandingMood = target.mood
        companionMoveTask?.cancel()
        companionScanTask?.cancel()
        if parkedPlaneVisible {
            parkedPlaneVisible = false
            parkedPlaneOpacity = 0
        }
        companionHopY = 0
        companionLandingSquashY = 1.0
        withAnimation(.easeOut(duration: 0.2)) {
            companionScanOffsetY = 0
        }

        if target.isPhoto {
            // Walk calmly right up to the actual menu photo's left edge, then read it line by line with magnifying glass!
            companionMode = .walking
            let walkSecs = min(1.55, max(1.05, Double(viewportDistance + abs(desiredX - companionX)) / 155.0))
            companionMoveTask = Task { @MainActor in
                withAnimation(.easeInOut(duration: walkSecs)) {
                    companionX = desiredX
                    companionY = min(max(target.minY + 14, topBound), bottomBound - 50)
                }
                try? await Task.sleep(for: .milliseconds(Int(walkSecs * 1000) + 50))
                guard !Task.isCancelled else { return }
                startPhotoInspection()
            }
        } else if messageJump >= 3 || scrollTravelDistance >= 420 {
            // Far scroll -> calm, ~1.5x slower airplane glide, soft touchdown bounce, visible cockpit climb-out, then walk!
            companionMode = .flying
            parkedPlaneVisible = false
            companionX = -115
            companionY = max(topBound, clampedY - 30)
            companionPlaneAngle = -14
            companionHopY = 0
            companionLandingSquashY = 1.0

            companionMoveTask = Task { @MainActor in
                // Phase 1: Smooth glide-in & approach (1.20s)
                withAnimation(.easeOut(duration: 1.20)) {
                    companionX = -10
                    companionY = clampedY
                    companionPlaneAngle = 0
                }
                try? await Task.sleep(for: .milliseconds(1220))
                guard !Task.isCancelled else { return }

                // Phase 2: Gentle touchdown suspension bounce (0.40s)
                withAnimation(.easeIn(duration: 0.16)) {
                    companionLandingSquashY = 0.90
                }
                try? await Task.sleep(for: .milliseconds(170))
                guard !Task.isCancelled else { return }
                withAnimation(.spring(response: 0.30, dampingFraction: 0.65)) {
                    companionLandingSquashY = 1.0
                }
                try? await Task.sleep(for: .milliseconds(240))
                guard !Task.isCancelled else { return }

                // Phase 3: Leave the empty plane visibly parked on the runway while character calmly hops OUT of the cockpit!
                parkedPlaneX = -10
                parkedPlaneY = clampedY
                parkedPlaneOpacity = 1.0
                parkedPlaneVisible = true

                companionMode = .walking
                withAnimation(.easeOut(duration: 0.34)) {
                    companionHopY = -20
                    companionX = 24
                }
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }

                // Character lands softly while the empty plane gently taxis away off-screen!
                withAnimation(.spring(response: 0.36, dampingFraction: 0.68)) {
                    companionHopY = 0
                    companionLandingSquashY = 0.92
                }
                withAnimation(.easeInOut(duration: 0.88)) {
                    parkedPlaneX = -118
                    parkedPlaneOpacity = 0.0
                }
                try? await Task.sleep(for: .milliseconds(210))
                guard !Task.isCancelled else { return }
                withAnimation(.spring(response: 0.30, dampingFraction: 0.75)) {
                    companionLandingSquashY = 1.0
                }

                // Phase 4: Take calm walking steps into place beside the message (0.68s)
                withAnimation(.easeInOut(duration: 0.68)) {
                    companionX = desiredX
                }
                try? await Task.sleep(for: .milliseconds(700))
                guard !Task.isCancelled else { return }
                parkedPlaneVisible = false
                companionMode = .standing
            }
        } else {
            // Nearby message -> calm, readable multi-step walk (~1.5x slower)
            companionMode = .walking
            let walkSecs = min(1.65, max(1.10, Double(viewportDistance) / 140.0))
            companionMoveTask = Task { @MainActor in
                withAnimation(.easeInOut(duration: walkSecs)) {
                    companionX = desiredX
                    companionY = clampedY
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
            Text("Trying as guest. **Sign up** to sync your taste profile & diary.")
                .font(.footnote)
                .foregroundStyle(Theme.textPrimary)
            Spacer(minLength: 4)
            Button("Sign up") {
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
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: 230, maxHeight: 240)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .stroke(Theme.green.opacity(0.30), lineWidth: 1)
                        )
                        .shadow(color: Theme.greenDark.opacity(0.12), radius: 10, y: 4)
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
                }
            }
            .padding(.horizontal, 16)
        } else {
            let mood: MascotMood = message.mood ?? ((message.text?.hasPrefix("⚠️") == true) ? .warn : .happy)
            let isStreaming = appState.streamingMessageId == message.id
            let shownText = isStreaming ? appState.streamingText : (message.text ?? "")

            VStack(alignment: .leading, spacing: 12) {
                // Assistant bubble row (single companion lane on the left — zero duplicated mascots!)
                HStack(alignment: .top, spacing: 10) {
                    Color.clear
                        .frame(width: 58, height: 1)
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

                    VStack(alignment: .leading, spacing: 10) {
                        if !shownText.isEmpty || isStreaming {
                            MarkdownTextView(text: isStreaming ? streamingMarkdown(shownText) : shownText)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 11)
                                .mmGlassCard(cornerRadius: 18, tint: mood == .warn ? Color.orange.opacity(0.12) : nil)
                        }

                        if !isStreaming, let serveDish = message.serveDish {
                            Button {
                                Haptics.medium()
                                appState.showServer = ShowServerSelection(dish: serveDish, language: message.serveLang)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Label("SHOW THE SERVER", systemImage: "hand.raised.fill")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(Theme.mintGlow)
                                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                                        Text(serveDish.originalName)
                                            .font(.title3.weight(.bold))
                                            .foregroundStyle(.white)
                                        if !appState.userAllergies.isEmpty {
                                            Text("+ allergy note")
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
                }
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

                    fullMenuAccordion(scan: scan)
                        .padding(.horizontal, 16)
                }

                // Quick reply chips
                if !isStreaming,
                   message.id == appState.messages.last?.id,
                   appState.busyLabel == nil,
                   let replies = message.quickReplies, !replies.isEmpty {
                    GlassGroup(spacing: 8) {
                        FlowLayout(spacing: 8) {
                            ForEach(replies, id: \.self) { chip in
                                Button {
                                    Haptics.light()
                                    isAutoScrollEnabled = true
                                    Task { await appState.sendMessage(chip) }
                                } label: {
                                    Text(chip)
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
                    .padding(.leading, 70)
                    .padding(.trailing, 16)
                }
            }
        }
    }

    // MARK: - Full Translated Menu Accordion

    private func fullMenuAccordion(scan: ScanPayload) -> some View {
        let isOpen = expandedMenus.contains(scan.id)
        return VStack(spacing: 0) {
            Button {
                Haptics.light()
                withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                    if isOpen {
                        expandedMenus.remove(scan.id)
                    } else {
                        expandedMenus.insert(scan.id)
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
                LazyVStack(spacing: 0) {
                    ForEach(Array(scan.result.dishes.enumerated()), id: \.offset) { idx, dish in
                        let rank = scan.result.topPicks.firstIndex { $0.index == idx } ?? -1
                        let pick = rank >= 0 ? scan.result.topPicks[rank] : DishPick(index: idx)
                        let hit = dish.matchingAllergens(for: appState.userAllergies)
                        let dietWarn = dish.dietViolation(for: appState.profile?.diet)

                        Button {
                            Haptics.light()
                            appState.dishSheet = DishSheetSelection(scan: scan, pick: pick, rank: rank)
                        } label: {
                            HStack(spacing: 11) {
                                DishPhotoView(
                                    dish: dish,
                                    imageURLString: pick.image,
                                    height: 52,
                                    cornerRadius: 12,
                                    smallPlaceholder: true
                                )
                                .frame(width: 52, height: 52)

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack {
                                        Text(dish.englishName)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(Theme.textPrimary)
                                            .lineLimit(1)
                                        Spacer(minLength: 4)
                                        if !dish.price.isEmpty {
                                            Text(dish.price)
                                                .font(.caption.weight(.medium))
                                                .foregroundStyle(Theme.textSecondary)
                                        }
                                    }
                                    HStack(spacing: 4) {
                                        Text(dish.originalName)
                                            .lineLimit(1)
                                        Text("·")
                                        PeppersView(level: dish.spice)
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
                                        Label("Contains \(hit.joined(separator: ", ").lowercased())", systemImage: "exclamationmark.triangle.fill")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.red)
                                    } else if let dietWarn {
                                        Label(dietWarn, systemImage: "exclamationmark.triangle.fill")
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
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                        }
                        .buttonStyle(.plain)

                        if idx < scan.result.dishes.count - 1 {
                            Divider().padding(.leading, 76)
                        }
                    }
                }
            }
        }
        .mmGlassCard(cornerRadius: 18)
    }

    // MARK: - Thinking Indicator

    private func thinkingRow(_ label: String) -> some View {
        HStack(spacing: 10) {
            Color.clear
                .frame(width: 58, height: 1)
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
        }
    }

    // MARK: - Floating Liquid Glass Composer Bar

    private var composerBar: some View {
        GlassGroup(spacing: 10) {
            HStack(alignment: .bottom, spacing: 10) {
                Menu {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button {
                            showCamera = true
                        } label: {
                            Label("Take Menu Photo", systemImage: "camera")
                        }
                    }
                    Button {
                        showPhotoPicker = true
                    } label: {
                        Label("Choose from Photos", systemImage: "photo.on.rectangle")
                    }
                    Button {
                        Haptics.medium()
                        isAutoScrollEnabled = true
                        Task { await appState.scanSampleMenu() }
                    } label: {
                        Label("Try Sample Korean Menu", systemImage: "sparkles")
                    }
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
                .disabled(appState.onboardingStep != 3 || appState.busyLabel != nil)
                .accessibilityLabel("Scan or attach menu photo")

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
                }
                .disabled(!canSend)
                .buttonStyle(BouncyButtonStyle(scale: 0.92))
                .accessibilityLabel("Send")
            }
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
        !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && appState.busyLabel == nil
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

                    Text("#\(rank + 1) Pick")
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
                        Text(dish.englishName)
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
                            Text("· ~\(kcal) kcal")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)

                    if !hit.isEmpty {
                        Label("Contains \(hit.joined(separator: ", ").lowercased())", systemImage: "exclamationmark.triangle.fill")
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
                    .init(color: Theme.surface.opacity(0.94), location: 0.0),
                    .init(color: Theme.surface.opacity(0.76), location: 0.48),
                    .init(color: Theme.surface.opacity(0.28), location: 0.78),
                    .init(color: Theme.surface.opacity(0.0), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .frame(height: 118)
        .ignoresSafeArea(edges: .top)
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
