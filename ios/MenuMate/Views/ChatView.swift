import PhotosUI
import SwiftUI

struct ChatView: View {
    @Bindable var appState: AppState

    @State private var inputText = ""
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var showPhotoPicker = false
    @State private var showCamera = false
    @State private var expandedMenus: Set<String> = []
    @FocusState private var isInputFocused: Bool

    var body: some View {
        NavigationStack {
            ZStack {
                AmbientGreenBackdrop()

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 18) {
                            if appState.isGuest {
                                guestBanner
                                    .transition(.move(edge: .top).combined(with: .opacity))
                            }

                            ForEach(appState.messages) { message in
                                messageRow(message)
                                    .id(message.id)
                                    .transition(
                                        .asymmetric(
                                            insertion: .move(edge: .bottom)
                                                .combined(with: .opacity)
                                                .combined(with: .scale(scale: 0.96, anchor: .bottom)),
                                            removal: .opacity
                                        )
                                    )
                            }

                            if let busy = appState.busyLabel {
                                thinkingRow(busy)
                                    .id("busy-indicator")
                                    .transition(.move(edge: .bottom).combined(with: .opacity))
                            }

                            Color.clear
                                .frame(height: 16)
                                .id("bottom-anchor")
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                        .animation(.spring(response: 0.42, dampingFraction: 0.8), value: appState.messages.count)
                        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: appState.busyLabel != nil)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: appState.messages.count) { _, _ in
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            proxy.scrollTo("bottom-anchor", anchor: .bottom)
                        }
                    }
                    .onChange(of: appState.busyLabel) { _, _ in
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            proxy.scrollTo("bottom-anchor", anchor: .bottom)
                        }
                    }
                    .onChange(of: appState.streamingText) { _, _ in
                        proxy.scrollTo("bottom-anchor", anchor: .bottom)
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                composerBar
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
                    .padding(.bottom, 10)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Button {
                        Haptics.light()
                        appState.showMascotPicker = true
                    } label: {
                        HStack(spacing: 8) {
                            MascotView(
                                character: appState.selectedMascot,
                                mood: headerMood,
                                size: 34,
                                animated: true
                            )
                            Text("MenuMate")
                                .font(.headline.weight(.heavy))
                                .foregroundStyle(Theme.greenDark)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Switch mascot (\(appState.selectedMascot.displayName))")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if appState.onboardingStep == 3 {
                        Button {
                            Haptics.light()
                            appState.startNewChat()
                        } label: {
                            Image(systemName: "square.and.pencil")
                                .foregroundStyle(Theme.greenDark)
                        }
                        .accessibilityLabel("New chat")
                    }
                }
            }
            .photosPicker(isPresented: $showPhotoPicker, selection: $selectedPhotoItem, matching: .images)
            .onChange(of: selectedPhotoItem) { _, newItem in
                guard let newItem else { return }
                Task {
                    defer { selectedPhotoItem = nil }
                    if let data = try? await newItem.loadTransferable(type: Data.self),
                       let image = UIImage(data: data) {
                        await appState.scanMenu(image: image)
                    }
                }
            }
            .sheet(isPresented: $showCamera) {
                CameraPicker { image in
                    Task { await appState.scanMenu(image: image) }
                }
            }
        }
    }

    // MARK: - Guest Banner (Liquid Glass)

    private var guestBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "sparkles")
                .font(.title3.weight(.semibold))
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
        .padding(.vertical, 11)
        .mmGlassCard(cornerRadius: 18, tint: Theme.green.opacity(0.14), interactive: false)
    }

    // MARK: - Message Row

    @ViewBuilder
    private func messageRow(_ message: ChatMessage) -> some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 48)
                if let jpeg = message.imageJPEG, let uiImage = UIImage(data: jpeg) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: 230, maxHeight: 240)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .stroke(Theme.green.opacity(0.35), lineWidth: 1.5)
                        )
                        .shadow(color: Theme.greenDark.opacity(0.14), radius: 10, y: 4)
                } else if let text = message.text {
                    Text(text)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 15)
                        .padding(.vertical, 10)
                        .background(Theme.greenGradient, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .shadow(color: Theme.green.opacity(0.24), radius: 8, y: 3)
                }
            }
        } else {
            let mood: MascotMood = message.mood ?? ((message.text?.hasPrefix("⚠️") == true) ? .warn : .happy)
            let isStreaming = appState.streamingMessageId == message.id
            let shownText = isStreaming ? appState.streamingText : (message.text ?? "")

            HStack(alignment: .top, spacing: 10) {
                MascotView(
                    character: appState.selectedMascot,
                    mood: mood,
                    size: 46,
                    animated: message.id == appState.messages.last?.id
                )
                .padding(.top, 2)

                VStack(alignment: .leading, spacing: 12) {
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
                                Text("🙋 SHOW THE SERVER")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(Theme.mintGlow)
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(serveDish.originalName)
                                        .font(.title3.weight(.bold))
                                        .foregroundStyle(.white)
                                    if !appState.userAllergies.isEmpty {
                                        Text("+ allergy note")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(Color(red: 1.0, green: 0.72, blue: 0.72))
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
                            .shadow(color: Theme.greenDark.opacity(0.22), radius: 10, y: 4)
                        }
                        .buttonStyle(BouncyButtonStyle())
                    }

                    if !isStreaming, let scan = message.scan {
                        picksCarousel(scan: scan)
                        fullMenuAccordion(scan: scan)
                    }

                    if !isStreaming,
                       message.id == appState.messages.last?.id,
                       appState.busyLabel == nil,
                       let replies = message.quickReplies, !replies.isEmpty {
                        GlassGroup(spacing: 8) {
                            FlowLayout(spacing: 8) {
                                ForEach(replies, id: \.self) { chip in
                                    Button {
                                        Haptics.light()
                                        Task { await appState.sendMessage(chip) }
                                    } label: {
                                        Text(chip)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(Theme.greenDark)
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 8)
                                            .mmGlassCapsule(tint: Theme.green.opacity(0.18), interactive: true)
                                    }
                                    .buttonStyle(BouncyButtonStyle(scale: 0.94))
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: - Top Picks Carousel

    private func picksCarousel(scan: ScanPayload) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(Array(scan.result.topPicks.enumerated()), id: \.offset) { rank, pick in
                    if pick.index >= 0 && pick.index < scan.result.dishes.count {
                        let dish = scan.result.dishes[pick.index]
                        let hit = dish.matchingAllergens(for: appState.userAllergies)
                        Button {
                            Haptics.light()
                            appState.dishSheet = DishSheetSelection(scan: scan, pick: pick, rank: rank)
                        } label: {
                            VStack(alignment: .leading, spacing: 0) {
                                ZStack(alignment: .topLeading) {
                                    DishPhotoView(dish: dish, imageURLString: pick.image, height: 140)
                                    Text("#\(rank + 1) for you")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .mmGlassCapsule(tint: Theme.green.opacity(0.85))
                                        .padding(10)
                                }

                                VStack(alignment: .leading, spacing: 5) {
                                    Text("✨ \(pick.reason)")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Theme.greenDark)
                                        .lineLimit(2)

                                    HStack(alignment: .firstTextBaseline) {
                                        Text(dish.englishName)
                                            .font(.headline.weight(.bold))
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
                                        if let kcal = dish.kcal {
                                            Text("· ~\(kcal) kcal")
                                        }
                                    }
                                    .font(.caption)
                                    .foregroundStyle(Theme.textSecondary)

                                    if !hit.isEmpty {
                                        Text("⚠️ Contains \(hit.joined(separator: ", ").lowercased())")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.red)
                                    }

                                    Text("Tap for details →")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(Theme.green)
                                        .padding(.top, 2)
                                }
                                .padding(12)
                            }
                            .frame(width: 252)
                            .background(Color(.systemBackground).opacity(0.92), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .stroke(Theme.greenBorder.opacity(0.9), lineWidth: 1)
                            )
                            .shadow(color: Theme.greenDark.opacity(0.10), radius: 10, y: 4)
                        }
                        .buttonStyle(BouncyButtonStyle(scale: 0.97))
                    }
                }
            }
            .padding(.vertical, 6)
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
                HStack {
                    Text("📋 Full translated menu (\(scan.result.dishes.count) dishes)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.greenDark)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.green)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .buttonStyle(.plain)

            if isOpen {
                Divider()
                LazyVStack(spacing: 0) {
                    ForEach(Array(scan.result.dishes.enumerated()), id: \.offset) { idx, dish in
                        let rank = scan.result.topPicks.firstIndex { $0.index == idx } ?? -1
                        let pick = rank >= 0 ? scan.result.topPicks[rank] : DishPick(index: idx)
                        let hit = dish.matchingAllergens(for: appState.userAllergies)

                        Button {
                            Haptics.light()
                            appState.dishSheet = DishSheetSelection(scan: scan, pick: pick, rank: rank)
                        } label: {
                            HStack(spacing: 10) {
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
                                                .font(.caption)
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
                                        Text("⚠️ Contains \(hit.joined(separator: ", ").lowercased())")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.red)
                                    } else if !dish.description.isEmpty {
                                        Text(dish.description)
                                            .font(.caption)
                                            .foregroundStyle(Theme.textSecondary)
                                            .lineLimit(1)
                                    }
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                        }
                        .buttonStyle(.plain)

                        if idx < scan.result.dishes.count - 1 {
                            Divider().padding(.leading, 74)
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
            MascotView(
                character: appState.selectedMascot,
                mood: .think,
                size: 52,
                animated: true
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
                        Task { await appState.scanSampleMenu() }
                    } label: {
                        Label("Try Sample Korean Menu", systemImage: "sparkles")
                    }
                } label: {
                    Image(systemName: "camera.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(appState.onboardingStep == 3 && appState.busyLabel == nil ? Theme.greenDark : .secondary)
                        .frame(width: 42, height: 42)
                        .mmGlassCircle(
                            tint: appState.onboardingStep == 3 ? Theme.green.opacity(0.22) : nil,
                            interactive: true
                        )
                }
                .disabled(appState.onboardingStep != 3 || appState.busyLabel != nil)
                .accessibilityLabel("Scan or attach menu photo")

                TextField(
                    appState.onboardingStep == 3 ? "Ask \(appState.selectedMascot.displayName) or snap a menu…" : "Type your answer…",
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
