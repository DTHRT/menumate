import SwiftUI

struct DiaryView: View {
    @Bindable var appState: AppState

    var body: some View {
        NavigationStack {
            ZStack {
                AmbientGreenBackdrop()

                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        if loadFailed {
                            loadFailedCard
                        }

                        statsRow

                        orderedSection

                        scannedSection
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 28)
                }
                .refreshable {
                    if loadFailed {
                        await appState.retryFailedLoad()
                    } else {
                        await appState.loadDiary()
                    }
                }
            }
            .navigationTitle(L10n.t("Food Diary", ru: "Дневник еды", ko: "푸드 일기"))
            .navigationBarTitleDisplayMode(.large)
            .toolbarBackground(.hidden, for: .navigationBar)
            .task {
                if appState.scans.isEmpty && appState.orders.isEmpty {
                    await appState.loadDiary()
                }
            }
        }
    }

    private var loadFailed: Bool {
        appState.stateLoadFailed || appState.diaryLoadFailed
    }

    /// True when there is nothing to show yet and we cannot honestly call the diary empty.
    private var diaryUnknown: Bool {
        appState.scans.isEmpty && appState.orders.isEmpty
            && (loadFailed || appState.isLoadingDiary || appState.onboardingStep < 0)
    }

    private var loadFailedCard: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.orange)
                .frame(width: 38, height: 38)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 10) {
                Text(L10n.t(
                    "Couldn't load your diary. Check your connection and try again.",
                    ru: "Не удалось загрузить дневник. Проверь соединение и попробуй ещё раз.",
                    ko: "일기를 불러오지 못했어요. 연결 상태를 확인하고 다시 시도해 주세요."
                ))
                    .font(.subheadline)
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                Button {
                    Haptics.light()
                    Task { await appState.retryFailedLoad() }
                } label: {
                    HStack(spacing: 6) {
                        if appState.isRetryingLoad {
                            ProgressView().controlSize(.small).tint(.white)
                        }
                        Text(L10n.t("Try again", ru: "Повторить", ko: "다시 시도"))
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Theme.green, in: Capsule())
                }
                .buttonStyle(BouncyButtonStyle())
                .disabled(appState.isRetryingLoad)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.orange.opacity(0.35), lineWidth: 1)
        )
    }

    private var unknownPlaceholder: some View {
        HStack(spacing: 10) {
            if !loadFailed {
                ProgressView().controlSize(.small)
            }
            Text(loadFailed
                 ? L10n.t("Not loaded.", ru: "Не загружено.", ko: "불러오지 못했어요.")
                 : L10n.t("Loading…", ru: "Загружаем…", ko: "불러오는 중…"))
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.88), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Theme.border, lineWidth: 1)
        )
    }

    private var statsRow: some View {
        HStack(spacing: 12) {
            statCard(
                value: diaryUnknown ? "–" : "\(appState.orders.count)",
                label: L10n.t("Dishes ordered", ru: "Заказано блюд", ko: "주문한 메뉴"),
                icon: "fork.knife"
            )
            statCard(
                value: diaryUnknown ? "–" : "\(appState.scans.count)",
                label: L10n.t("Menus scanned", ru: "Отсканировано", ko: "스캔한 메뉴"),
                icon: "doc.viewfinder"
            )
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func statCard(value: String, label: String, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.greenDark)
                .frame(width: 38, height: 38)
                .background(Theme.greenSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(value)
                    .font(.title3.weight(.heavy))
                    .foregroundStyle(Theme.textPrimary)
                    .monospacedDigit()
                Text(label)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.88), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Theme.border, lineWidth: 1)
        )
        .shadow(color: Theme.greenDark.opacity(0.05), radius: 8, y: 2)
    }

    private var orderedSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: L10n.t("Dishes You Ordered", ru: "Заказанные блюда", ko: "주문한 요리"), icon: "fork.knife")

            if diaryUnknown {
                unknownPlaceholder
            } else if appState.orders.isEmpty {
                HStack(spacing: 14) {
                    MascotView(character: appState.selectedMascot, mood: .happy, size: 56, animated: true, shape: .plain)
                    Text(L10n.t(
                        "Nothing yet. Tap \"I'll order this\" on any dish and \(appState.selectedMascot.displayName) will remember your taste.",
                        ru: "Пока пусто. Нажми «Закажу это» на любом блюде — и \(appState.selectedMascot.displayName) запомнит твой вкус.",
                        ko: "아직 기록이 없어요. 요리에서 \"이걸로 주문\"을 누르면 \(appState.selectedMascot.displayName)가 취향을 기억해요."
                    ))
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white.opacity(0.88), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(Theme.border, lineWidth: 1)
                )
            } else {
                FlowLayout(spacing: 8) {
                    ForEach(appState.orders) { order in
                        HStack(spacing: 5) {
                            Text(order.englishName ?? order.dishName)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.greenDark)
                            if let eng = order.englishName, eng != order.dishName {
                                Text(order.dishName)
                                    .font(.caption)
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Theme.greenSoft, in: Capsule())
                        .overlay(Capsule().stroke(Theme.greenBorder, lineWidth: 1))
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white.opacity(0.88), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(Theme.border, lineWidth: 1)
                )
            }
        }
    }

    private var scannedSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: L10n.t("Menus You Scanned", ru: "Отсканированные меню", ko: "스캔한 메뉴판"), icon: "doc.viewfinder")

            if diaryUnknown {
                unknownPlaceholder
            } else if appState.scans.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text(L10n.t("No menus scanned yet.", ru: "Отсканированных меню пока нет.", ko: "아직 스캔한 메뉴판이 없어요."))
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                    Button {
                        Haptics.light()
                        appState.selectedTab = .chat
                        Task { await appState.scanSampleMenu() }
                    } label: {
                        Label(L10n.t("Try sample Korean menu", ru: "Пример корейского меню", ko: "샘플 한국 메뉴 체험"), systemImage: "sparkles")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(Theme.green, in: Capsule())
                    }
                    .buttonStyle(BouncyButtonStyle())
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white.opacity(0.88), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(Theme.border, lineWidth: 1)
                )
            } else {
                VStack(spacing: 10) {
                    ForEach(appState.scans) { scan in
                        if let result = scan.result {
                            NavigationLink {
                                ScanDetailView(
                                    scan: ScanPayload(id: scan.id, result: result),
                                    appState: appState
                                )
                            } label: {
                                HStack(spacing: 14) {
                                    Image(systemName: "doc.text.viewfinder")
                                        .font(.system(size: 17, weight: .semibold))
                                        .foregroundStyle(Theme.greenDark)
                                        .frame(width: 42, height: 42)
                                        .background(Theme.greenSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                                    VStack(alignment: .leading, spacing: 4) {
                                        let lang = result.restaurantLanguage.map { " · \($0)" } ?? ""
                                        let date = scan.formattedDate(locale: L10n.shared.language.locale)
                                        Text(L10n.t(
                                            "\(date) · \(result.dishes.count == 1 ? "1 dish" : "\(result.dishes.count) dishes")\(lang)",
                                            ru: "\(date) · \(result.dishes.count) \(Self.russianDishWord(result.dishes.count))\(lang)",
                                            ko: "\(date) · \(result.dishes.count)개 메뉴\(lang)"
                                        ))
                                            .font(.caption.weight(.medium))
                                            .foregroundStyle(Theme.textSecondary)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)

                                        let pickNames = result.topPicks
                                            .compactMap { $0.index < result.dishes.count ? result.dishes[$0.index].displayName : nil }
                                        Text(pickNames.isEmpty ? L10n.t("View menu", ru: "Открыть меню", ko: "메뉴 보기") : pickNames.joined(separator: " · "))
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(Theme.textPrimary)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)

                                        if !appState.isScanVerified(scan.id) {
                                            Label(
                                                L10n.t("Not verified against photo", ru: "Не проверено по фото", ko: "사진 대조 미확인"),
                                                systemImage: "exclamationmark.triangle.fill"
                                            )
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.orange)
                                        }
                                    }

                                    Spacer(minLength: 8)

                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Theme.textSecondary.opacity(0.6))
                                }
                                .padding(14)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.white.opacity(0.88), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                                        .stroke(Theme.border, lineWidth: 1)
                                )
                                .shadow(color: Theme.greenDark.opacity(0.04), radius: 6, y: 2)
                            }
                            .buttonStyle(BouncyButtonStyle(scale: 0.98))
                        }
                    }
                }
            }
        }
    }

    private static func russianDishWord(_ count: Int) -> String {
        let mod100 = count % 100
        let mod10 = count % 10
        if mod100 >= 11 && mod100 <= 14 { return "блюд" }
        switch mod10 {
        case 1: return "блюдо"
        case 2, 3, 4: return "блюда"
        default: return "блюд"
        }
    }

    private func sectionHeader(title: String, icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.greenDark)
            Text(title.uppercased())
                .font(.caption.weight(.bold))
                .tracking(0.5)
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(.horizontal, 4)
    }
}

struct ScanDetailView: View {
    let scan: ScanPayload
    @Bindable var appState: AppState
    @State private var orderedIndices: Set<Int> = []
    @State private var savingIndices: Set<Int> = []
    @State private var failedIndices: Set<Int> = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 12) {
                    MascotView(character: appState.selectedMascot, mood: .celebrate, size: 54, animated: true, shape: .plain)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t(
                            "\(appState.selectedMascot.displayName)'s top \(scan.result.topPicks.count) for you",
                            ru: "Топ-\(scan.result.topPicks.count) от \(appState.selectedMascot.displayName) для тебя",
                            ko: "\(appState.selectedMascot.displayName)의 추천 TOP \(scan.result.topPicks.count)"
                        ))
                            .font(.title3.weight(.bold))
                            .foregroundStyle(Theme.textPrimary)
                        let lang = scan.result.restaurantLanguage.map { " · \($0)" } ?? ""
                        let curr = scan.result.currency.map { " · \($0)" } ?? ""
                        Text(L10n.t(
                            "\(scan.result.dishes.count == 1 ? "1 dish read" : "\(scan.result.dishes.count) dishes read")\(lang)\(curr)",
                            ru: "Распознано позиций: \(scan.result.dishes.count)\(lang)\(curr)",
                            ko: "인식된 메뉴 \(scan.result.dishes.count)개\(lang)\(curr)"
                        ))
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                .padding(.horizontal, 16)

                if !appState.isScanVerified(scan.id) {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .padding(.top, 2)
                        Text(L10n.t(
                            "Older scan — dishes and prices were not verified against photo text, so ordering is disabled. Retake the menu photo to order.",
                            ru: "Старый скан — блюда и цены не проверены по тексту фото, поэтому новый заказ отключён. Сфотографируй меню заново для заказа.",
                            ko: "이전 스캔 — 메뉴 사진 텍스트와 대조되지 않아 주문이 비활성화되었어요. 주문하려면 메뉴판을 다시 찍어 주세요."
                        ))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.textPrimary)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Color.orange.opacity(0.35), lineWidth: 1)
                    )
                    .padding(.horizontal, 16)
                }

                if !scan.result.topPicks.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) {
                            ForEach(Array(scan.result.topPicks.enumerated()), id: \.offset) { rank, pick in
                                if pick.index >= 0 && pick.index < scan.result.dishes.count {
                                    let dish = scan.result.dishes[pick.index]
                                    topPickCard(dish: dish, pick: pick, rank: rank)
                                }
                            }
                        }
                        .scrollTargetLayout()
                        .padding(.horizontal, 16)
                    }
                    .scrollTargetBehavior(.viewAligned)
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text(L10n.t(
                        "FULL MENU (\(scan.result.dishes.count == 1 ? "1 DISH" : "\(scan.result.dishes.count) DISHES"))",
                        ru: "ВСЁ МЕНЮ (\(scan.result.dishes.count))",
                        ko: "전체 메뉴 (\(scan.result.dishes.count)개)"
                    ))
                        .font(.caption.weight(.bold))
                        .tracking(0.5)
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.horizontal, 20)

                    ForEach(Array(scan.result.dishes.enumerated()), id: \.offset) { idx, dish in
                        let rank = scan.result.topPicks.firstIndex { $0.index == idx } ?? -1
                        let pick = rank >= 0 ? scan.result.topPicks[rank] : DishPick(index: idx)
                        let hit = dish.matchingAllergens(for: appState.userAllergies)
                        let dietWarn = dish.dietViolation(for: appState.profile?.diet)

                        Button {
                            Haptics.light()
                            appState.dishSheet = DishSheetSelection(scan: scan, pick: pick, rank: rank)
                        } label: {
                            HStack(spacing: 12) {
                                DishPhotoView(
                                    dish: dish,
                                    imageURLString: pick.image,
                                    height: 64,
                                    cornerRadius: 12,
                                    smallPlaceholder: true
                                )
                                .frame(width: 64, height: 64)

                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                                        Text(dish.displayName)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(Theme.textPrimary)
                                            .lineLimit(1)
                                        Spacer(minLength: 4)
                                        if !dish.price.isEmpty {
                                            Text(dish.price)
                                                .font(.caption.weight(.medium))
                                                .foregroundStyle(Theme.textSecondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    HStack(spacing: 5) {
                                        Text(dish.originalName).lineLimit(1)
                                        Text("·")
                                        PeppersView(level: dish.spice)
                                        if rank >= 0 {
                                            Text(L10n.t("Top pick", ru: "Топ выбор", ko: "추천"))
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(Theme.greenDark)
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 2)
                                                .background(Theme.greenSoft, in: Capsule())
                                        }
                                    }
                                    .font(.caption)
                                    .foregroundStyle(Theme.textSecondary)

                                    if !hit.isEmpty || dietWarn != nil {
                                        let allergenText = hit.isEmpty ? nil : L10n.t(
                                            "Contains \(hit.joined(separator: ", ").lowercased())",
                                            ru: "Содержит: \(hit.joined(separator: ", ").lowercased())",
                                            ko: "포함: \(hit.joined(separator: ", ").lowercased())"
                                        )
                                        Label(
                                            [allergenText, dietWarn].compactMap { $0 }.joined(separator: " · "),
                                            systemImage: "exclamationmark.triangle.fill"
                                        )
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.red)
                                    } else if !dish.description.isEmpty {
                                        Text(dish.description)
                                            .font(.caption)
                                            .foregroundStyle(Theme.textSecondary)
                                            .lineLimit(2)
                                    }
                                }
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.white.opacity(0.90), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .stroke(Theme.border, lineWidth: 1)
                            )
                        }
                        .buttonStyle(BouncyButtonStyle(scale: 0.98))
                        .padding(.horizontal, 16)
                    }
                }
            }
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .background(AmbientGreenBackdrop())
        .navigationTitle(L10n.t("Menu Results", ru: "Результаты меню", ko: "메뉴 분석 결과"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func orderButtonTitle(for index: Int) -> String {
        if orderedIndices.contains(index) {
            return L10n.t("Saved ✓", ru: "Сохранено ✓", ko: "저장됨 ✓")
        }
        if failedIndices.contains(index) {
            return L10n.t("Not saved · retry", ru: "Не сохранено · повторить", ko: "저장 실패 · 다시 시도")
        }
        return L10n.t("I'll order this", ru: "Закажу это", ko: "이걸로 주문")
    }

    private func topPickCard(dish: Dish, pick: DishPick, rank: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                DishPhotoView(dish: dish, imageURLString: pick.image, height: 154)
                Text(L10n.t("#\(rank + 1) Pick", ru: "Выбор #\(rank + 1)", ko: "추천 #\(rank + 1)"))
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Theme.green.opacity(0.92), in: Capsule())
                    .padding(10)
            }
            .clipped()

            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 4) {
                    Image(systemName: "sparkles")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Theme.green)
                        .padding(.top, 2)
                    Text(pick.reason)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.greenDark)
                        .lineLimit(2)
                }

                HStack(alignment: .firstTextBaseline) {
                    Text(dish.displayName)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    if !dish.price.isEmpty {
                        Text(dish.price)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                    }
                }

                HStack(spacing: 4) {
                    Text(dish.originalName).lineLimit(1)
                    Text("·")
                    PeppersView(level: dish.spice)
                    if let kcal = dish.kcal {
                        Text(L10n.t("· ~\(kcal) kcal", ru: "· ~\(kcal) ккал", ko: "· ~\(kcal) kcal"))
                    }
                }
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)

                if appState.isScanVerified(scan.id) {
                    HStack(spacing: 8) {
                        Button {
                            Haptics.success()
                            if dish.portionOptions.count >= 2 {
                                appState.dishSheet = DishSheetSelection(scan: scan, pick: pick, rank: rank)
                            } else {
                                guard !savingIndices.contains(pick.index) else { return }
                                savingIndices.insert(pick.index)
                                failedIndices.remove(pick.index)
                                Task {
                                    if await appState.recordOrderQuick(scanId: scan.id, dish: dish) {
                                        orderedIndices.insert(pick.index)
                                    } else {
                                        Haptics.warning()
                                        failedIndices.insert(pick.index)
                                    }
                                    savingIndices.remove(pick.index)
                                }
                            }
                        } label: {
                            Text(orderButtonTitle(for: pick.index))
                                .font(.caption.weight(.bold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(
                                    orderedIndices.contains(pick.index)
                                        ? Theme.greenDark
                                        : (failedIndices.contains(pick.index) ? Color.red : Theme.green),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                )
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(BouncyButtonStyle())
                        .disabled(orderedIndices.contains(pick.index) || savingIndices.contains(pick.index))

                        Button {
                            Haptics.light()
                            if dish.portionOptions.count >= 2 {
                                appState.dishSheet = DishSheetSelection(scan: scan, pick: pick, rank: rank)
                            } else {
                                appState.showServer = ShowServerSelection(
                                    dish: dish,
                                    language: scan.result.restaurantLanguage
                                )
                            }
                        } label: {
                            Image(systemName: "hand.raised.fill")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Theme.textPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                                .background(Theme.greenSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(BouncyButtonStyle())
                        .accessibilityLabel(L10n.t("Show to server", ru: "Показать официанту", ko: "직원에게 보여주기"))
                    }
                    .padding(.top, 2)
                }
            }
            .padding(14)
        }
        .frame(width: 268)
        .background(Color.white.opacity(0.95), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Theme.greenBorder, lineWidth: 1)
        )
        .shadow(color: Theme.greenDark.opacity(0.08), radius: 10, y: 4)
        .onTapGesture {
            Haptics.light()
            appState.dishSheet = DishSheetSelection(scan: scan, pick: pick, rank: rank)
        }
    }
}
