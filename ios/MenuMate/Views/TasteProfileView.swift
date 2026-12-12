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
    @State private var confirmReset = false
    /// Which user's form this is, and the server profile it was last filled from; unsaved edits survive tab switches.
    @State private var syncedUserId: String?
    @State private var syncedProfile: Profile?

    @State private var l10n = L10n.shared

    var body: some View {
        let selectedDiet = diet
        NavigationStack {
            Form {
                if appState.onboardingReview != nil {
                    Section {
                        Text(L10n.t(
                            "Check the suggested allergies and diet. Add anything missing before saving.",
                            ru: "Проверь предложенные аллергии и диету. Добавь всё, чего не хватает, перед сохранением.",
                            ko: "추천 알레르기와 식단을 확인하고 빠진 항목을 추가한 뒤 저장해 주세요."
                        ))
                        .font(.subheadline)
                    }
                }
                Section {
                    Picker(
                        L10n.t("Language", ru: "Язык", ko: "언어"),
                        selection: $l10n.language
                    ) {
                        ForEach(AppLanguage.allCases) { lang in
                            Text(lang.displayName).tag(lang)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.vertical, 2)
                } header: {
                    Label(L10n.t("Language", ru: "Язык", ko: "언어"), systemImage: "globe")
                }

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
                            if MascotCharacter.canChoose {
                                Button(L10n.t("Switch", ru: "Сменить", ko: "변경")) {
                                    Haptics.light()
                                    appState.showMascotPicker = true
                                }
                                .font(.caption.weight(.bold))
                                .controlSize(.small)
                                .mmProminentGlassButton()
                            }
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Label(L10n.t("Your Food Buddy", ru: "Ваш компаньон", ko: "나의 푸드 버디"), systemImage: "sparkles")
                }

                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(spiceLabel(for: spice))
                                .font(.headline.weight(.bold))
                                .foregroundStyle(Theme.textPrimary)
                            Spacer()
                            if spice == 0 {
                                Text(L10n.t("Mild only", ru: "Без остроты", ko: "안 매운 음식"))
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
                    Label(L10n.t("Spice Tolerance", ru: "Острота", ko: "매운맛 선호도"), systemImage: "flame")
                }

                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        TextField(
                            L10n.t(
                                "e.g. peanuts, shellfish, dairy, sesame, gluten…",
                                ru: "например: арахис, морепродукты, молоко, кунжут, глютен…",
                                ko: "예: 땅콩, 갑각류, 유제품, 참깨, 글루텐…"
                            ),
                            text: $allergiesText,
                            axis: .vertical
                        )
                        .lineLimit(3...5)
                        .font(.subheadline)

                        Text(L10n.t(
                            "Write any allergies or intolerances freely (comma-separated). MenuMate strictly filters and warns you.",
                            ru: "Укажите аллергии через запятую. MenuMate строго отфильтрует блюда и предупредит вас.",
                            ko: "알레르기나 못 먹는 재료를 쉼표로 적어주세요. MenuMate가 엄격하게 걸러드려요."
                        ))
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .padding(.vertical, 4)
                } header: {
                    Label(L10n.t("Allergies", ru: "Аллергии", ko: "알레르기"), systemImage: "exclamationmark.shield")
                }

                Section {
                    FlowLayout(spacing: 8) {
                        ForEach(TasteOptions.diets, id: \.self) { option in
                            let selected = selectedDiet.caseInsensitiveCompare(option) == .orderedSame
                            Button {
                                Haptics.selection()
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.75)) {
                                    diet = option
                                }
                            } label: {
                                Text(dietLabel(for: option))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(selected ? .white : Theme.textPrimary)
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 8)
                                    .background(selected ? Theme.green : Color(.secondarySystemBackground), in: Capsule())
                            }
                            .buttonStyle(BouncyButtonStyle(scale: 0.94))
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
                } header: {
                    Label(L10n.t("Diet", ru: "Диета", ko: "식단"), systemImage: "leaf")
                }

                Section {
                    TextField(
                        L10n.t(
                            "e.g. crispy pork, noodles, rich broths, seafood, creamy pasta…",
                            ru: "например: лапша, наваристые супы, морепродукты, сливочная паста…",
                            ko: "예: 면 요리, 진한 국물, 해산물, 크림 파스타…"
                        ),
                        text: $favoritesText,
                        axis: .vertical
                    )
                    .lineLimit(2...4)
                    .font(.subheadline)
                    .padding(.vertical, 2)
                } header: {
                    Label(L10n.t("Favorites", ru: "Любимое", ko: "좋아하는 음식"), systemImage: "heart")
                }

                Section {
                    TextField(
                        L10n.t(
                            "e.g. cilantro, raw onion, organ meat, overly sweet sauces…",
                            ru: "например: кинза, сырой лук, субпродукты, слишком сладкие соусы…",
                            ko: "예: 고수, 생양파, 내장, 너무 단 소스…"
                        ),
                        text: $dislikesText,
                        axis: .vertical
                    )
                    .lineLimit(2...4)
                    .font(.subheadline)
                    .padding(.vertical, 2)
                } header: {
                    Label(L10n.t("Dislikes", ru: "Не люблю", ko: "싫어하는 음식"), systemImage: "hand.thumbsdown")
                }

                Section {
                    TextField(
                        L10n.t(
                            "e.g. love crispy textures, prefer local specialties",
                            ru: "например: люблю хрустящее, предпочитаю местную кухню",
                            ko: "예: 바삭한 식감을 좋아해요, 현지 대표 메뉴 선호"
                        ),
                        text: $notes,
                        axis: .vertical
                    )
                        .lineLimit(2...4)
                } header: {
                    Label(L10n.t("Extra Notes", ru: "Заметки", ko: "추가 메모"), systemImage: "note.text")
                }

                if appState.stateLoadFailed {
                    Section {
                        VStack(alignment: .leading, spacing: 10) {
                            Label(
                                L10n.t(
                                    "Couldn't load your saved profile, so it can't be edited right now.",
                                    ru: "Не удалось загрузить сохранённый профиль, поэтому сейчас его нельзя изменить.",
                                    ko: "저장된 프로필을 불러오지 못해 지금은 수정할 수 없어요."
                                ),
                                systemImage: "wifi.exclamationmark"
                            )
                                .font(.footnote)
                                .foregroundStyle(.orange)
                            Button {
                                Haptics.light()
                                Task { await appState.retryFailedLoad() }
                            } label: {
                                HStack(spacing: 6) {
                                    if appState.isRetryingLoad {
                                        ProgressView().controlSize(.small)
                                    }
                                    Text(L10n.t("Try again", ru: "Повторить", ko: "다시 시도"))
                                        .font(.subheadline.weight(.semibold))
                                }
                            }
                            .disabled(appState.isRetryingLoad)
                        }
                        .padding(.vertical, 2)
                    }
                }

                if let errorMessage {
                    Section {
                        Label(
                            L10n.t("Not saved: ", ru: "Не сохранено: ", ko: "저장하지 못했어요: ") + errorMessage,
                            systemImage: "exclamationmark.triangle.fill"
                        )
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
                                Text(savedToast
                                     ? L10n.t("✓ Saved", ru: "✓ Сохранено", ko: "✓ 저장됨")
                                     : L10n.t("Save taste profile", ru: "Сохранить профиль", ko: "취향 프로필 저장"))
                                    .font(.headline.weight(.bold))
                            }
                            Spacer()
                        }
                        .padding(.vertical, 6)
                        .foregroundStyle(.white)
                    }
                    .listRowBackground(savedToast ? Theme.greenDark : (canSave ? Theme.green : Theme.green.opacity(0.4)))
                    .disabled(isSaving || !canSave)
                }

                Section(L10n.t("Account", ru: "Аккаунт", ko: "계정")) {
                    if appState.isGuest {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L10n.t("Guest session", ru: "Гостевой режим", ko: "게스트 세션"))
                                    .font(.subheadline.weight(.semibold))
                                Text(L10n.t(
                                    "Sign up to keep your taste profile across devices.",
                                    ru: "Зарегистрируйся, чтобы синхронизировать вкусы на всех устройствах.",
                                    ko: "가입하면 여러 기기에서 취향 프로필을 동기화할 수 있어요."
                                ))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(L10n.t("Sign up", ru: "Войти", ko: "가입")) {
                                Haptics.light()
                                appState.showAuthSheet = true
                            }
                            .mmProminentGlassButton()
                        }
                    } else {
                        LabeledContent(
                            L10n.t("Email", ru: "Почта", ko: "이메일"),
                            value: appState.session?.user.email ?? L10n.t("Signed in", ru: "Выполнен вход", ko: "로그인됨")
                        )
                    }

                    Button(role: .destructive) {
                        Haptics.warning()
                        confirmReset = true
                    } label: {
                        Text(appState.isGuest
                             ? L10n.t("Reset guest session", ru: "Сбросить гостевую сессию", ko: "게스트 세션 초기화")
                             : L10n.t("Sign out", ru: "Выйти", ko: "로그아웃"))
                    }
                    .confirmationDialog(
                        appState.isGuest
                            ? L10n.t(
                                "Reset guest session? Your taste profile, chat and diary will be erased and can't be restored.",
                                ru: "Сбросить гостевую сессию? Профиль вкусов, чат и дневник будут удалены без возможности восстановления.",
                                ko: "게스트 세션을 초기화할까요? 취향 프로필, 채팅, 일기가 삭제되며 복구할 수 없어요."
                            )
                            : L10n.t(
                                "Sign out? Your data stays in your account.",
                                ru: "Выйти? Данные останутся в аккаунте.",
                                ko: "로그아웃할까요? 데이터는 계정에 그대로 남아요."
                            ),
                        isPresented: $confirmReset,
                        titleVisibility: .visible
                    ) {
                        Button(
                            appState.isGuest
                                ? L10n.t("Erase and reset", ru: "Удалить и сбросить", ko: "삭제하고 초기화")
                                : L10n.t("Sign out", ru: "Выйти", ko: "로그아웃"),
                            role: .destructive
                        ) {
                            Task { await appState.signOutAndRestartGuest() }
                        }
                        Button(L10n.t("Cancel", ru: "Отмена", ko: "취소"), role: .cancel) {}
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(AmbientGreenBackdrop())
            .navigationTitle(L10n.t("Settings", ru: "Настройки", ko: "설정"))
            .onAppear(perform: syncFromProfile)
            .onChange(of: L10n.shared.language) { _, _ in
                appState.refreshLocalizedChrome()
            }
            .onChange(of: appState.profile) { _, _ in
                syncFromProfile()
            }
            .onChange(of: appState.session?.user.id) { _, _ in
                syncFromProfile()
            }
            .onChange(of: appState.onboardingReview) { _, _ in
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

    /// Saving over a profile we failed to load would silently wipe allergies, so it is blocked until the load succeeds.
    private var canSave: Bool {
        !appState.stateLoadFailed && appState.session != nil
    }

    private func dietLabel(for option: String) -> String {
        switch option {
        case "None": return L10n.t("None", ru: "Нет", ko: "없음")
        case "Vegetarian": return L10n.t("Vegetarian", ru: "Вегетарианство", ko: "채식")
        case "Vegan": return L10n.t("Vegan", ru: "Веганство", ko: "비건")
        case "Pescatarian": return L10n.t("Pescatarian", ru: "Пескетарианство", ko: "페스코")
        case "Halal": return L10n.t("Halal", ru: "Халяль", ko: "할랄")
        case "No pork": return L10n.t("No pork", ru: "Без свинины", ko: "돼지고기 제외")
        case "No beef": return L10n.t("No beef", ru: "Без говядины", ko: "소고기 제외")
        default: return option
        }
    }

    private func spiceLabel(for level: Int) -> String {
        switch level {
        case 0: return L10n.t("No spice", ru: "Без остроты", ko: "맵지 않게")
        case 1: return L10n.t("Mild", ru: "Лёгкая острота", ko: "약간 매콤")
        case 2: return L10n.t("Medium", ru: "Средняя острота", ko: "보통 매운맛")
        default: return L10n.t("Bring the heat", ru: "Очень острое", ko: "아주 매운맛")
        }
    }

    private func shortSpiceLabel(for level: Int) -> String {
        switch level {
        case 0: return L10n.t("None", ru: "Нет", ko: "안 매움")
        case 1: return L10n.t("Mild", ru: "Лёгкая", ko: "약간")
        case 2: return L10n.t("Medium", ru: "Средняя", ko: "보통")
        default: return L10n.t("Hot", ru: "Остро", ko: "매움")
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
        let userId = appState.session?.user.id
        let userChanged = userId != syncedUserId
        let effectiveProfile = appState.onboardingReview ?? appState.profile
        guard userChanged || effectiveProfile != syncedProfile else { return }
        syncedUserId = userId
        syncedProfile = effectiveProfile
        errorMessage = nil
        guard let p = effectiveProfile else {
            // A different user without a profile must not inherit the previous user's answers.
            if userChanged {
                spice = 1
                allergiesText = ""
                diet = "None"
                favoritesText = ""
                dislikesText = ""
                notes = ""
            }
            return
        }
        spice = p.spice
        allergiesText = p.allergies.map { TasteOptions.localizedAllergen($0) }.joined(separator: ", ")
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
            let parsedAllergies = parseAllergies(allergiesText).map { TasteOptions.canonicalAllergen($0) }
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
            syncedProfile = appState.profile
            allergiesText = parsedAllergies.map { TasteOptions.localizedAllergen($0) }.joined(separator: ", ")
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
