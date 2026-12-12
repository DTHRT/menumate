import SwiftUI

struct DishDetailSheet: View {
    let selection: DishSheetSelection
    let mascot: MascotCharacter
    let allergies: [String]
    var diet: String? = nil
    var canOrder: Bool = true
    let onChoose: (Dish) -> Void
    let onServe: (Dish) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var pendingAction: PortionAction?

    private enum PortionAction: Identifiable {
        case order
        case serve

        var id: Int { self == .order ? 1 : 2 }
    }

    var body: some View {
        if let dish = selection.dish {
            let hit = dish.matchingAllergens(for: allergies)
            let dietWarn = dish.dietViolation(for: diet)
            ZStack {
                AmbientGreenBackdrop()

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        ZStack(alignment: .topLeading) {
                            DishPhotoView(
                                dish: dish,
                                imageURLString: selection.pick.image,
                                height: 260
                            )
                            if selection.rank >= 0 {
                                Text(L10n.t("#\(selection.rank + 1) Pick", ru: "Выбор #\(selection.rank + 1)", ko: "추천 #\(selection.rank + 1)"))
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Theme.green.opacity(0.92), in: Capsule())
                                    .shadow(color: .black.opacity(0.20), radius: 6, y: 2)
                                    .padding(.top, 22)
                                    .padding(.leading, 16)
                            }
                        }

                            VStack(alignment: .leading, spacing: 16) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(dish.displayName)
                                        .font(.title2.weight(.heavy))
                                        .foregroundStyle(Theme.textPrimary)

                                    HStack(spacing: 6) {
                                        Text(dish.originalName)
                                        if !dish.price.isEmpty {
                                            Text("·")
                                            Text(dish.price)
                                        }
                                        Text("·")
                                        PeppersView(level: dish.spice)
                                        if let kcal = dish.kcal {
                                            Text(L10n.t("· ~\(kcal) kcal", ru: "· ~\(kcal) ккал", ko: "· ~\(kcal) kcal"))
                                        }
                                    }
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.textSecondary)
                                }

                                if !selection.pick.reason.isEmpty {
                                    HStack(alignment: .top, spacing: 12) {
                                        MascotView(character: mascot, mood: .celebrate, size: 54, animated: true, shape: .plain)
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(L10n.t(
                                                "WHY \(mascot.displayName.uppercased()) PICKED THIS",
                                                ru: "ПОЧЕМУ \(mascot.displayName.uppercased()) ВЫБРАЛ ЭТО",
                                                ko: "\(mascot.displayName)의 추천 이유"
                                            ))
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(Theme.greenDark)
                                            Text(selection.pick.reason)
                                                .font(.subheadline.weight(.medium))
                                                .foregroundStyle(Theme.textPrimary)
                                        }
                                    }
                                    .padding(14)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .mmGlassCard(cornerRadius: 18, tint: Theme.green.opacity(0.16))
                                }

                                if !hit.isEmpty || dietWarn != nil {
                                    HStack(alignment: .top, spacing: 8) {
                                        Image(systemName: "exclamationmark.triangle.fill")
                                            .foregroundStyle(.red)
                                        let parts = [
                                            hit.isEmpty ? nil : L10n.t(
                                                "Contains \(TasteOptions.localizedAllergenList(hit))",
                                                ru: "Содержит: \(TasteOptions.localizedAllergenList(hit))",
                                                ko: "포함: \(TasteOptions.localizedAllergenList(hit))"
                                            ),
                                            dietWarn.map(TasteOptions.localizedDietWarning)
                                        ].compactMap { $0 }.joined(separator: " · ")
                                        Text(L10n.t(
                                            "\(parts) — ask staff before ordering.",
                                            ru: "\(parts) — уточни у официанта перед заказом.",
                                            ko: "\(parts) — 주문 전 직원에게 확인해 주세요."
                                        ))
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.red)
                                    }
                                    .padding(12)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                }

                                if !dish.description.isEmpty {
                                    Text(dish.description)
                                        .font(.body)
                                        .foregroundStyle(Theme.textPrimary)
                                }

                                if let ingredients = selection.pick.ingredients, !ingredients.isEmpty {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Text(L10n.t("WHAT'S IN IT", ru: "ЧТО ВНУТРИ", ko: "주요 재료"))
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(Theme.textSecondary)
                                        FlowLayout(spacing: 6) {
                                            ForEach(ingredients, id: \.self) { item in
                                                Text(item)
                                                    .font(.footnote.weight(.medium))
                                                    .foregroundStyle(Theme.textPrimary)
                                                    .padding(.horizontal, 11)
                                                    .padding(.vertical, 6)
                                                    .mmGlassCapsule(tint: Theme.green.opacity(0.10))
                                            }
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }

                                if let story = selection.pick.story, !story.isEmpty {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(L10n.t("A BIT OF HISTORY", ru: "НЕМНОГО ИСТОРИИ", ko: "요리 이야기"))
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(Theme.textSecondary)
                                        Text(story)
                                            .font(.subheadline)
                                            .foregroundStyle(Theme.textPrimary)
                                    }
                                }

                                if let peopleSay = selection.pick.peopleSay, !peopleSay.isEmpty {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(L10n.t("WHAT PEOPLE SAY", ru: "ЧТО ГОВОРЯТ ГОСТИ", ko: "사람들의 평가"))
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(Theme.textSecondary)
                                        Text("“\(peopleSay)”")
                                            .font(.subheadline.italic())
                                            .foregroundStyle(Theme.textPrimary)
                                    }
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.bottom, 24)
                        }
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    if canOrder {
                        GlassGroup(spacing: 10) {
                            HStack(spacing: 10) {
                                Button {
                                    Haptics.light()
                                    if dish.portionOptions.count >= 2 {
                                        pendingAction = .serve
                                    } else {
                                        onServe(dish)
                                    }
                                } label: {
                                    Label(L10n.t("Show", ru: "Показать", ko: "보여주기"), systemImage: "hand.raised.fill")
                                        .font(.headline)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 8)
                                }
                                .mmGlassButton()

                                Button {
                                    Haptics.success()
                                    if dish.portionOptions.count >= 2 {
                                        pendingAction = .order
                                    } else {
                                        onChoose(dish)
                                    }
                                } label: {
                                    Text(L10n.t("I'll order this ✓", ru: "Закажу это ✓", ko: "이걸로 주문할게요 ✓"))
                                        .font(.headline)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)
                                }
                                .mmProminentGlassButton()
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    } else {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Text(L10n.t(
                                "Unverified older scan — retake the menu photo to order.",
                                ru: "Старый непроверенный скан — сфотографируй меню заново для заказа.",
                                ko: "미확인 이전 스캔 — 주문하려면 메뉴판을 다시 찍어 주세요."
                            ))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.textPrimary)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    }
            }
            .ignoresSafeArea(edges: .top)
            .presentationDragIndicator(.visible)
            .sheet(item: $pendingAction) { action in
                PortionPickerSheet(
                    dish: dish,
                    language: selection.scan.result.restaurantLanguage,
                    actionTitle: action == .serve
                        ? L10n.t("Show to server", ru: "Показать официанту", ko: "직원에게 보여주기")
                        : L10n.t("Order this size ✓", ru: "Заказать этот размер ✓", ko: "이 사이즈로 주문 ✓"),
                    onConfirm: { option in
                        PortionPreferenceStore.record(option.canonicalKey)
                        let resolved = dish.applyingPortion(option, language: selection.scan.result.restaurantLanguage)
                        pendingAction = nil
                        if action == .serve {
                            onServe(resolved)
                        } else {
                            onChoose(resolved)
                        }
                    }
                )
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
        }
    }
}

// MARK: - Portion / Size Picker Sheet

private struct PortionPickerSheet: View {
    let dish: Dish
    let language: String?
    let actionTitle: String
    let onConfirm: (PortionOption) -> Void

    @State private var selectedId: String = ""

    private var options: [PortionOption] { dish.portionOptions }
    private var preferredKey: String? { PortionPreferenceStore.preferredKey(among: options) }

    var body: some View {
        ZStack {
            AmbientGreenBackdrop()

            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.t("Choose portion size", ru: "Выберите размер порции", ko: "사이즈 선택"))
                        .font(.title3.weight(.heavy))
                        .foregroundStyle(Theme.textPrimary)
                    Text("\(dish.displayName) · \(dish.originalName)")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }

                VStack(spacing: 10) {
                    ForEach(options) { opt in
                        let isSelected = opt.id == selectedId
                        let isUsual = opt.canonicalKey == preferredKey
                        Button {
                            Haptics.selection()
                            withAnimation(.snappy(duration: 0.2)) {
                                selectedId = opt.id
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(isSelected ? Theme.green : Theme.textSecondary.opacity(0.45))

                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 6) {
                                        Text(opt.displayLabel)
                                            .font(.headline.weight(.bold))
                                            .foregroundStyle(Theme.textPrimary)

                                        let local = opt.localLabel(for: language)
                                        if local != opt.displayLabel {
                                            Text(local)
                                                .font(.caption.weight(.medium))
                                                .foregroundStyle(Theme.textSecondary)
                                        }

                                        if isUsual {
                                            Text(L10n.t("Usual", ru: "Обычно", ko: "자주 선택"))
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(Theme.greenDark)
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 2)
                                                .background(Theme.greenSoft, in: Capsule())
                                                .overlay(Capsule().stroke(Theme.greenBorder, lineWidth: 1))
                                        }
                                    }

                                    if let kcal = opt.kcal {
                                        HStack(spacing: 6) {
                                            Text(L10n.t("~\(kcal) kcal", ru: "~\(kcal) ккал", ko: "~\(kcal) kcal"))
                                                .font(.caption.weight(.medium))
                                                .foregroundStyle(Theme.textSecondary)

                                            if let delta = opt.kcalDelta, delta != 0 {
                                                let sign = delta > 0 ? "+" : ""
                                                Text(L10n.t("\(sign)\(delta) kcal", ru: "\(sign)\(delta) ккал", ko: "\(sign)\(delta) kcal"))
                                                    .font(.caption2.weight(.bold))
                                                    .foregroundStyle(delta > 0 ? Color.orange : Theme.greenDark)
                                                    .padding(.horizontal, 7)
                                                    .padding(.vertical, 2)
                                                    .background(
                                                        (delta > 0 ? Color.orange.opacity(0.14) : Theme.greenSoft),
                                                        in: Capsule()
                                                    )
                                            }
                                        }
                                    }
                                }

                                Spacer()

                                if !opt.price.isEmpty {
                                    Text(opt.price)
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(Theme.textPrimary)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 13)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                isSelected ? Theme.greenSoft.opacity(0.85) : Color.white.opacity(0.82),
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .stroke(isSelected ? Theme.green : Theme.border, lineWidth: isSelected ? 2 : 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                Spacer(minLength: 4)

                Button {
                    if let chosen = options.first(where: { $0.id == selectedId }) ?? options.first {
                        Haptics.success()
                        onConfirm(chosen)
                    }
                } label: {
                    Text(actionTitle)
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .mmProminentGlassButton()
            }
            .padding(20)
        }
        .onAppear {
            if selectedId.isEmpty {
                if let pref = preferredKey, let match = options.first(where: { $0.canonicalKey == pref }) {
                    selectedId = match.id
                } else {
                    selectedId = options.first?.id ?? ""
                }
            }
        }
    }
}
