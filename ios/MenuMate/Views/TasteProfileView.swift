import SwiftUI

struct TasteProfileView: View {
    @Bindable var appState: AppState

    @State private var spice: Int = 1
    @State private var allergiesText: String = ""
    @State private var diet: String = "None"
    @State private var favoritesText: String = ""
    @State private var dislikesText: String = ""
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
                                size: 68,
                                animated: true,
                                shape: .plain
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
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(spiceLabel(for: spice))
                                .font(.headline.weight(.bold))
                                .foregroundStyle(Theme.textPrimary)
                            Spacer()
                            if spice == 0 {
                                Text("Mild only")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Theme.greenDark)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(Theme.greenSoft, in: Capsule())
                            } else {
                                HStack(spacing: 3) {
                                    ForEach(0..<spice, id: \.self) { _ in
                                        Image(systemName: "flame.fill")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(spice >= 3 ? Color.red : Color.orange)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background((spice >= 3 ? Color.red : Color.orange).opacity(0.12), in: Capsule())
                            }
                        }

                        Slider(
                            value: Binding(
                                get: { Double(spice) },
                                set: { newVal in
                                    let rounded = Int(newVal.rounded())
                                    if rounded != spice {
                                        Haptics.selection()
                                        withAnimation(.snappy(duration: 0.2)) {
                                            spice = rounded
                                        }
                                    }
                                }
                            ),
                            in: 0...3,
                            step: 1
                        )
                        .tint(spice >= 3 ? Color.red : (spice >= 2 ? Color.orange : Theme.green))

                        HStack {
                            ForEach(TasteOptions.spiceLevels, id: \.value) { item in
                                Button {
                                    Haptics.selection()
                                    withAnimation(.snappy(duration: 0.2)) {
                                        spice = item.value
                                    }
                                } label: {
                                    Text(shortSpiceLabel(for: item.value))
                                        .font(.caption2.weight(spice == item.value ? .bold : .medium))
                                        .foregroundStyle(spice == item.value ? Theme.greenDark : Theme.textSecondary)
                                }
                                .buttonStyle(.plain)
                                if item.value < 3 {
                                    Spacer()
                                }
                            }
                        }
                    }
                    .padding(.vertical, 6)
                } header: {
                    Label("Spice Tolerance", systemImage: "flame")
                }

                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        TextField(
                            "e.g. peanuts, shellfish, dairy, sesame, gluten…",
                            text: $allergiesText,
                            axis: .vertical
                        )
                        .lineLimit(3...5)
                        .font(.subheadline)

                        Text("Write any allergies or intolerances freely (comma-separated). MenuMate strictly filters and warns you.")
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .padding(.vertical, 4)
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
                } header: {
                    Label("Diet", systemImage: "leaf")
                }

                Section {
                    TextField(
                        "e.g. crispy pork, noodles, rich broths, seafood, creamy pasta…",
                        text: $favoritesText,
                        axis: .vertical
                    )
                    .lineLimit(2...4)
                    .font(.subheadline)
                    .padding(.vertical, 2)
                } header: {
                    Label("Favorites", systemImage: "heart")
                }

                Section {
                    TextField(
                        "e.g. cilantro, raw onion, organ meat, overly sweet sauces…",
                        text: $dislikesText,
                        axis: .vertical
                    )
                    .lineLimit(2...4)
                    .font(.subheadline)
                    .padding(.vertical, 2)
                } header: {
                    Label("Dislikes", systemImage: "hand.thumbsdown")
                }

                Section {
                    TextField("e.g. love crispy textures, prefer local specialties", text: $notes, axis: .vertical)
                        .lineLimit(2...4)
                } header: {
                    Label("Extra Notes", systemImage: "note.text")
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
            .navigationTitle("Settings")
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

    private func spiceLabel(for level: Int) -> String {
        TasteOptions.spiceLevels.first { $0.value == level }?.label ?? "Mild"
    }

    private func shortSpiceLabel(for level: Int) -> String {
        switch level {
        case 0: return "None"
        case 1: return "Mild"
        case 2: return "Medium"
        default: return "Hot"
        }
    }

    private func parseAllergies(_ raw: String) -> [String] {
        let parts = raw
            .components(separatedBy: CharacterSet(charactersIn: ",;\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var seen = Set<String>()
        var result: [String] = []
        for item in parts {
            let lower = item.lowercased()
            let canonical: String
            if lower.contains("peanut") || lower.contains("арахис") { canonical = "Peanuts" }
            else if lower.contains("tree nut") || lower.contains("almond") || lower.contains("walnut") || lower.contains("орех") { canonical = "Tree nuts" }
            else if lower.contains("shellfish") || lower.contains("shrimp") || lower.contains("crab") || lower.contains("морепродукт") || lower.contains("креветк") { canonical = "Shellfish" }
            else if lower == "fish" || lower.contains("рыб") { canonical = "Fish" }
            else if lower.contains("dairy") || lower.contains("milk") || lower.contains("lactose") || lower.contains("молоч") || lower.contains("молок") || lower.contains("лактоз") { canonical = "Dairy" }
            else if lower.contains("egg") || lower.contains("яйц") || lower.contains("яиц") { canonical = "Eggs" }
            else if lower.contains("gluten") || lower.contains("wheat") || lower.contains("глютен") || lower.contains("пшениц") { canonical = "Gluten" }
            else if lower == "soy" || lower.contains("soya") || lower.contains("соя") || lower.contains("соев") { canonical = "Soy" }
            else if lower.contains("sesame") || lower.contains("кунжут") { canonical = "Sesame" }
            else { canonical = item }

            if seen.insert(canonical.lowercased()).inserted {
                result.append(canonical)
            }
        }
        return result
    }

    private func parseCommaList(_ raw: String) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for part in raw.components(separatedBy: CharacterSet(charactersIn: ",;\n")) {
            let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if seen.insert(trimmed.lowercased()).inserted {
                out.append(trimmed)
            }
        }
        return out
    }

    private func syncFromProfile() {
        guard let p = appState.profile else { return }
        spice = p.spice
        allergiesText = p.allergies.joined(separator: ", ")
        diet = p.diet.lowercased() == "none" ? "None" : p.diet
        favoritesText = p.favorites.joined(separator: ", ")
        dislikesText = p.dislikes.joined(separator: ", ")
        notes = p.notes ?? ""
    }

    private func save() async {
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            let parsedAllergies = parseAllergies(allergiesText)
            let parsedFavorites = parseCommaList(favoritesText)
            let parsedDislikes = parseCommaList(dislikesText)
            let updated = Profile(
                id: appState.session?.user.id ?? "",
                spice: spice,
                allergies: parsedAllergies,
                diet: diet == "None" ? "none" : diet,
                favorites: parsedFavorites,
                dislikes: parsedDislikes,
                notes: notes
            )
            try await appState.saveProfile(updated)
            allergiesText = parsedAllergies.joined(separator: ", ")
            favoritesText = parsedFavorites.joined(separator: ", ")
            dislikesText = parsedDislikes.joined(separator: ", ")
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
