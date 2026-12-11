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
                Section("🌶️ Spice tolerance") {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        ForEach(TasteOptions.spiceLevels, id: \.value) { item in
                            let selected = spice == item.value
                            Button {
                                spice = item.value
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.icon)
                                        .font(.title2)
                                    Text(item.label)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Theme.textPrimary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                                .background(
                                    selected ? Theme.orangeSoft : Color(.secondarySystemBackground),
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(selected ? Theme.orange : .clear, lineWidth: 2)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("🥜 Allergies") {
                    chipGroup(options: TasteOptions.allergies, selection: $allergies)
                }

                Section("🥗 Diet") {
                    FlowLayout(spacing: 8) {
                        ForEach(TasteOptions.diets, id: \.self) { option in
                            let selected = diet.caseInsensitiveCompare(option) == .orderedSame
                            Button {
                                diet = option
                            } label: {
                                Text(option)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(selected ? .white : Theme.textPrimary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(selected ? Theme.orange : Color(.secondarySystemBackground), in: Capsule())
                            }
                            .buttonStyle(.plain)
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
                                    .font(.headline)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 6)
                        .foregroundStyle(.white)
                    }
                    .listRowBackground(savedToast ? Color.green : Theme.orange)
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
                                appState.showAuthSheet = true
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Theme.orange)
                        }
                    } else {
                        LabeledContent("Email", value: appState.session?.user.email ?? "Signed in")
                    }

                    Button(role: .destructive) {
                        Task { await appState.signOutAndRestartGuest() }
                    } label: {
                        Text(appState.isGuest ? "Reset guest session" : "Sign out")
                    }
                }
            }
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
                    if selected {
                        selection.wrappedValue.removeAll { $0.caseInsensitiveCompare(option) == .orderedSame }
                    } else {
                        selection.wrappedValue.append(option)
                    }
                } label: {
                    Text(option)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(selected ? .white : Theme.textPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(selected ? Theme.orange : Color(.secondarySystemBackground), in: Capsule())
                }
                .buttonStyle(.plain)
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
            savedToast = true
            try? await Task.sleep(for: .seconds(2))
            savedToast = false
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
