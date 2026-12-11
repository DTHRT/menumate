import SwiftUI

struct TasteProfileView: View {
    @Bindable var appState: AppState

    @State private var spice: Int = 1
    @State private var allergies: [String] = []
    @State private var diet: String = "None"
    @State private var favorites: [String] = []
    @State private var dislikes: [String] = []
    @State private var notes: String = ""
    @State private var isSaving = false
    @State private var savedToast = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 14) {
                            MascotView(
                                character: appState.selectedMascot,
                                mood: savedToast ? .celebrate : .happy,
                                size: 60,
                                animated: true
                            )
                            VStack(alignment: .leading, spacing: 3) {
                                Text("\(appState.selectedMascot.displayName) · \(appState.selectedMascot.species)")
                                    .font(.headline.weight(.bold))
                                    .foregroundStyle(Theme.greenDark)
                                Text(appState.selectedMascot.tagline)
                                    .font(.caption)
                                    .foregroundStyle(Theme.textSecondary)
                                    .lineLimit(2)
                            }
                            Spacer(minLength: 4)
                            Button("Switch") {
                                Haptics.light()
                                appState.showMascotPicker = true
                            }
                            .font(.caption.weight(.bold))
                            .controlSize(.small)
                            .mmProminentGlassButton()
                        }

                        HStack(spacing: 8) {
                            ForEach(MascotCharacter.allCases) { char in
                                let active = appState.selectedMascot == char
                                Button {
                                    Haptics.selection()
                                    withAnimation(.spring(response: 0.3, dampingFraction: 0.72)) {
                                        appState.selectMascot(char)
                                    }
                                } label: {
                                    VStack(spacing: 4) {
                                        ZStack {
                                            Circle()
                                                .fill(active ? Theme.greenSoft : Theme.surface)
                                            Image(char.assetName(for: .happy))
                                                .resizable()
                                                .scaledToFit()
                                                .padding(3)
                                        }
                                        .frame(width: 44, height: 44)
                                        .clipShape(Circle())
                                        .overlay(
                                            Circle()
                                                .stroke(active ? Theme.green : Theme.greenBorder.opacity(0.6), lineWidth: active ? 3 : 1)
                                        )
                                        Text(char.displayName)
                                            .font(.caption2.weight(active ? .bold : .medium))
                                            .foregroundStyle(active ? Theme.greenDark : Theme.textSecondary)
                                    }
                                    .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(BouncyButtonStyle(scale: 0.92))
                            }
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Label("Your Food Buddy", systemImage: "sparkles")
                }

                Section {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        ForEach(TasteOptions.spiceLevels, id: \.value) { item in
                            let selected = spice == item.value
                            Button {
                                Haptics.selection()
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) {
                                    spice = item.value
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.icon)
                                        .font(.title2)
                                    Text(item.label)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(selected ? Theme.greenDark : Theme.textPrimary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                                .background(
                                    selected ? Theme.greenSoft : Color(.secondarySystemBackground),
                                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .stroke(selected ? Theme.green : .clear, lineWidth: 2)
                                )
                            }
                            .buttonStyle(BouncyButtonStyle(scale: 0.95))
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Label("Spice Tolerance", systemImage: "flame")
                }

                Section {
                    chipGroup(options: TasteOptions.allergies, selection: $allergies)
                } header: {
                    Label("Allergies", systemImage: "exclamationmark.shield")
                }

                Section {
                    FlowLayout(spacing: 8) {
                        ForEach(TasteOptions.diets, id: \.self) { option in
                            let selected = diet.caseInsensitiveCompare(option) == .orderedSame
                            Button {
                                Haptics.selection()
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.75)) {
                                    diet = option
                                }
                            } label: {
                                Text(option)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(selected ? .white : Theme.textPrimary)
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 8)
                                    .background(selected ? Theme.green : Color(.secondarySystemBackground), in: Capsule())
                            }
                            .buttonStyle(BouncyButtonStyle(scale: 0.94))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
                }

                Section("❤️ Favorites") {
                    chipGroup(options: TasteOptions.favorites, selection: $favorites)
                }

                Section("🙅 Dislikes") {
                    chipGroup(options: TasteOptions.dislikes, selection: $dislikes)
                }

                Section("📝 Extra notes") {
                    TextField("e.g. love crispy textures, prefer local specialties", text: $notes, axis: .vertical)
                        .lineLimit(2...4)
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    Button {
                        Task { await save() }
                    } label: {
                        HStack {
                            Spacer()
                            if isSaving {
                                ProgressView().tint(.white)
                            } else {
                                Text(savedToast ? "✓ Saved to Supabase" : "Save taste profile")
                                    .font(.headline.weight(.bold))
                            }
                            Spacer()
                        }
                        .padding(.vertical, 6)
                        .foregroundStyle(.white)
                    }
                    .listRowBackground(savedToast ? Theme.greenDark : Theme.green)
                    .disabled(isSaving)
                }

                Section("Account") {
                    if appState.isGuest {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Guest session")
                                    .font(.subheadline.weight(.semibold))
                                Text("Sign up to keep your taste profile across devices.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Sign up") {
                                Haptics.light()
                                appState.showAuthSheet = true
                            }
                            .mmProminentGlassButton()
                        }
                    } else {
                        LabeledContent("Email", value: appState.session?.user.email ?? "Signed in")
                    }

                    Button(role: .destructive) {
                        Haptics.warning()
                        Task { await appState.signOutAndRestartGuest() }
                    } label: {
                        Text(appState.isGuest ? "Reset guest session" : "Sign out")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(AmbientGreenBackdrop())
            .navigationTitle("My Taste")
            .onAppear(perform: syncFromProfile)
            .task(id: appState.profile) {
                syncFromProfile()
            }
        }
    }

    private func chipGroup(options: [String], selection: Binding<[String]>) -> some View {
        FlowLayout(spacing: 8) {
            ForEach(options, id: \.self) { option in
                let selected = selection.wrappedValue.contains { $0.caseInsensitiveCompare(option) == .orderedSame }
                Button {
                    Haptics.selection()
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.75)) {
                        if selected {
                            selection.wrappedValue.removeAll { $0.caseInsensitiveCompare(option) == .orderedSame }
                        } else {
                            selection.wrappedValue.append(option)
                        }
                    }
                } label: {
                    Text(option)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(selected ? .white : Theme.textPrimary)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 8)
                        .background(selected ? Theme.green : Color(.secondarySystemBackground), in: Capsule())
                }
                .buttonStyle(BouncyButtonStyle(scale: 0.94))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
    }

    private func syncFromProfile() {
        guard let p = appState.profile else { return }
        spice = p.spice
        allergies = p.allergies
        diet = p.diet.lowercased() == "none" ? "None" : p.diet
        favorites = p.favorites
        dislikes = p.dislikes
        notes = p.notes ?? ""
    }

    private func save() async {
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            let updated = Profile(
                id: appState.session?.user.id ?? "",
                spice: spice,
                allergies: allergies,
                diet: diet == "None" ? "none" : diet,
                favorites: favorites,
                dislikes: dislikes,
                notes: notes
            )
            try await appState.saveProfile(updated)
            Haptics.success()
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                savedToast = true
            }
            try? await Task.sleep(for: .seconds(2))
            withAnimation {
                savedToast = false
            }
        } catch {
            Haptics.warning()
            errorMessage = error.localizedDescription
        }
    }
}
