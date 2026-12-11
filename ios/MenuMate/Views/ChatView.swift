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
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 18) {
                            if appState.isGuest {
                                guestBanner
                            }

                            ForEach(appState.messages) { message in
                                messageRow(message)
                                    .id(message.id)
                            }

                            if let busy = appState.busyLabel {
                                thinkingRow(busy)
                                    .id("busy-indicator")
                            }

                            Color.clear
                                .frame(height: 12)
                                .id("bottom-anchor")
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: appState.messages.count) { _, _ in
                        withAnimation(.easeOut(duration: 0.25)) {
                            proxy.scrollTo("bottom-anchor", anchor: .bottom)
                        }
                    }
                    .onChange(of: appState.busyLabel) { _, _ in
                        withAnimation(.easeOut(duration: 0.25)) {
                            proxy.scrollTo("bottom-anchor", anchor: .bottom)
                        }
                    }
                }

                composerBar
            }
            .background(Color(.systemBackground))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 6) {
                        ManduView(mood: .happy, size: 28)
                        Text("MenuMate")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(Theme.orange)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if appState.onboardingStep == 3 {
                        Button {
                            appState.startNewChat()
                        } label: {
                            Image(systemName: "square.and.pencil")
                                .foregroundStyle(Theme.textPrimary)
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

    // MARK: - Guest Banner

    private var guestBanner: some View {
        HStack(spacing: 12) {
            Text("💾")
                .font(.title3)
            Text("Trying as guest. **Sign up** to keep your taste profile & diary across devices.")
                .font(.footnote)
                .foregroundStyle(Theme.textPrimary)
            Spacer(minLength: 4)
            Button("Sign up") {
                appState.showAuthSheet = true
            }
            .font(.footnote.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Theme.orange, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .foregroundStyle(.white)
        }
        .padding(12)
        .background(Theme.orangeSoft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Theme.orangeBorder, lineWidth: 1)
        )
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
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
                } else if let text = message.text {
                    Text(text)
                        .font(.body)
                        .foregroundStyle(Theme.textPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
            }
        } else {
            let mood: ManduMood = message.mood ?? ((message.text?.hasPrefix("⚠️") == true) ? .warn : .happy)
            HStack(alignment: .top, spacing: 10) {
                ManduView(mood: mood, size: 34)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 12) {
                    if let text = message.text, !text.isEmpty {
                        MarkdownTextView(text: text)
                    }

                    if let serveDish = message.serveDish {
                        Button {
                            appState.showServer = ShowServerSelection(dish: serveDish, language: message.serveLang)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("🙋 SHOW THE SERVER")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.white.opacity(0.65))
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(serveDish.originalName)
                                        .font(.title3.weight(.bold))
                                        .foregroundStyle(.white)
                                    if !appState.userAllergies.isEmpty {
                                        Text("+ allergy note")
                                            .font(.caption)
                                            .foregroundStyle(Color.red.opacity(0.85))
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .background(Color(red: 0.11, green: 0.10, blue: 0.09), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }

                    if let scan = message.scan {
                        picksCarousel(scan: scan)
                        fullMenuAccordion(scan: scan)
                    }

                    if message.id == appState.messages.last?.id,
                       appState.busyLabel == nil,
                       let replies = message.quickReplies, !replies.isEmpty {
                        FlowLayout(spacing: 8) {
                            ForEach(replies, id: \.self) { chip in
                                Button {
                                    Task { await appState.sendMessage(chip) }
                                } label: {
                                    Text(chip)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(Theme.orangeDark)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(Theme.orangeSoft, in: Capsule())
                                        .overlay(
                                            Capsule().stroke(Theme.orangeBorder, lineWidth: 1)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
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
                            appState.dishSheet = DishSheetSelection(scan: scan, pick: pick, rank: rank)
                        } label: {
                            VStack(alignment: .leading, spacing: 0) {
                                ZStack(alignment: .topLeading) {
                                    DishPhotoView(dish: dish, imageURLString: pick.image, height: 136)
                                    Text("#\(rank + 1) for you")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Theme.orange, in: Capsule())
                                        .padding(8)
                                }

                                VStack(alignment: .leading, spacing: 5) {
                                    Text("✨ \(pick.reason)")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Theme.orangeDark)
                                        .lineLimit(2)

                                    HStack(alignment: .firstTextBaseline) {
                                        Text(dish.englishName)
                                            .font(.headline.weight(.bold))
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
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(.tertiary)
                                        .padding(.top, 2)
                                }
                                .padding(12)
                            }
                            .frame(width: 248)
                            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .stroke(Theme.border, lineWidth: 1)
                            )
                            .shadow(color: .black.opacity(0.06), radius: 6, y: 2)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: - Full Translated Menu Accordion

    private func fullMenuAccordion(scan: ScanPayload) -> some View {
        let isOpen = expandedMenus.contains(scan.id)
        return VStack(spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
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
                        .foregroundStyle(Theme.orangeDark)
                    Spacer()
                    Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.orangeDark)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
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
                            appState.dishSheet = DishSheetSelection(scan: scan, pick: pick, rank: rank)
                        } label: {
                            HStack(spacing: 10) {
                                DishPhotoView(
                                    dish: dish,
                                    imageURLString: pick.image,
                                    height: 52,
                                    cornerRadius: 10,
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
                                                .foregroundStyle(Theme.orangeDark)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(Theme.orangeSoft, in: Capsule())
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
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Theme.border, lineWidth: 1)
        )
    }

    // MARK: - Thinking Indicator

    private func thinkingRow(_ label: String) -> some View {
        HStack(spacing: 10) {
            ManduView(mood: .think, size: 34)
            HStack(spacing: 8) {
                ProgressView()
                    .tint(Theme.orange)
                Text(label)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    // MARK: - Composer Bar

    private var composerBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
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
                    Task { await appState.scanSampleMenu() }
                } label: {
                    Label("Try Sample Korean Menu", systemImage: "sparkles")
                }
            } label: {
                Image(systemName: "camera.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(appState.onboardingStep == 3 && appState.busyLabel == nil ? Theme.orange : .secondary)
                    .frame(width: 38, height: 38)
                    .background(Color(.secondarySystemBackground), in: Circle())
            }
            .disabled(appState.onboardingStep != 3 || appState.busyLabel != nil)
            .accessibilityLabel("Scan or attach menu photo")

            TextField(
                appState.onboardingStep == 3 ? "Message MenuMate or snap a menu…" : "Type your answer…",
                text: $inputText,
                axis: .vertical
            )
            .lineLimit(1...4)
            .focused($isInputFocused)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))

            Button {
                let text = inputText
                inputText = ""
                isInputFocused = false
                Task { await appState.sendMessage(text) }
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(canSend ? Theme.orange : Color(.systemGray3), in: Circle())
            }
            .disabled(!canSend)
            .accessibilityLabel("Send")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) { Divider() }
    }

    private var canSend: Bool {
        !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && appState.busyLabel == nil
    }
}
