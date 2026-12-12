import SwiftUI
import UIKit

/// Full-screen high-contrast card meant to turn toward the restaurant server —
/// supports both a single dish and a multi-item order built from menu checkboxes.
struct ShowServerView: View {
    let items: [OrderItem]
    let language: String?
    let allergies: [String]
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    init(dish: Dish, language: String?, allergies: [String]) {
        self.items = [OrderItem(dish: dish, quantity: 1)]
        self.language = language
        self.allergies = allergies
    }

    init(items: [OrderItem], language: String?, allergies: [String]) {
        self.items = items
        self.language = language
        self.allergies = allergies
    }

    private var isMultiOrder: Bool {
        items.count > 1 || (items.first?.quantity ?? 1) > 1
    }

    private var greetingText: String {
        if let language, let g = TasteOptions.multiOrderGreeting[language] {
            return g
        }
        return "Hi! I'd like to order:"
    }

    private var thanksText: String {
        if let language, let t = TasteOptions.multiOrderThanks[language] {
            return t
        }
        return "Thank you!"
    }

    private var formattedOrderText: String {
        var lines: [String] = []
        if isMultiOrder {
            lines.append(greetingText)
            for item in items {
                // Keep the original menu dish name and its printed size/portion, plus price when available,
                // so the server always sees the exact size even across multiple portions.
                let title = item.dish.serverOrderTitle
                let pricePart = item.dish.price.isEmpty ? "" : " — \(item.dish.price)"
                lines.append("• \(title)\(pricePart) × \(item.quantity)")
            }
            if !allergies.isEmpty {
                if language == "Korean" {
                    let koList = allergies.map { TasteOptions.koreanAllergies[$0] ?? $0 }.joined(separator: ", ")
                    lines.append("※ 저는 \(koList) 알레르기가 있어요. 빼 주실 수 있나요?")
                } else {
                    lines.append("※ Allergy: \(allergies.joined(separator: ", ")) — please leave it out.")
                }
            }
            lines.append(thanksText)
        } else if let dish = items.first?.dish {
            lines.append(dish.serverOrderTitle)
            if let language, let phrase = TasteOptions.pleasePhrase[language] {
                lines.append(phrase)
            }
        }
        return lines.joined(separator: "\n")
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            LinearGradient(
                colors: [Color.white, Theme.greenSoft.opacity(0.65)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            if isMultiOrder {
                multiOrderBody
            } else if let dish = items.first?.dish {
                singleDishBody(dish)
            }

            Button {
                Haptics.light()
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 40, height: 40)
                    .mmGlassCircle(interactive: true)
                    .padding()
            }
            .accessibilityLabel(L10n.t("Close", ru: "Закрыть", ko: "닫기"))
        }
    }

    private func singleDishBody(_ dish: Dish) -> some View {
        VStack(spacing: 24) {
            Spacer()

            Text(L10n.t("Turn your phone to the server", ru: "Покажите экран официанту", ko: "직원에게 화면을 보여주세요"))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.textSecondary)

            Text(dish.serverOrderTitle)
                .font(.system(size: 52, weight: .heavy, design: .rounded))
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.5)
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal)

            if let portion = dish.portion, !portion.isEmpty {
                Text(portion)
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(Theme.greenDark)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Theme.greenSoft, in: Capsule())
            }

            if let language, let phrase = TasteOptions.pleasePhrase[language] {
                Text(phrase)
                    .font(.title.weight(.bold))
                    .foregroundStyle(Theme.green)
                    .multilineTextAlignment(.center)
            }

            Text(dish.price.isEmpty ? dish.displayName : "\(dish.displayName) · \(dish.price)")
                .font(.title3)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)

            if !allergies.isEmpty {
                allergyCard
            }

            Spacer()

            Text(L10n.t("Tap anywhere to close", ru: "Нажмите в любом месте, чтобы закрыть", ko: "화면을 탭하여 닫기"))
                .font(.caption)
                .foregroundStyle(.tertiary)
                .padding(.bottom, 16)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { dismiss() }
    }

    private var multiOrderBody: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(L10n.t("Turn your phone to the server", ru: "Покажите заказ официанту", ko: "직원에게 주문 화면을 보여주세요"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.top, 12)

                    Text(greetingText)
                        .font(.system(size: 28, weight: .heavy, design: .rounded))
                        .foregroundStyle(Theme.greenDark)
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(spacing: 0) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                            HStack(alignment: .center, spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.dish.originalName)
                                        .font(.system(size: 24, weight: .heavy, design: .rounded))
                                        .foregroundStyle(Theme.textPrimary)
                                        .fixedSize(horizontal: false, vertical: true)

                                    if let portion = item.dish.portion, !portion.isEmpty {
                                        Text(portion)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(Theme.greenDark)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 2)
                                            .background(Theme.greenSoft, in: Capsule())
                                    }

                                    Text(item.dish.price.isEmpty ? item.dish.displayName : "\(item.dish.displayName) · \(item.dish.price)")
                                        .font(.subheadline)
                                        .foregroundStyle(Theme.textSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }

                                Spacer()

                                Text("× \(item.quantity)")
                                    .font(.system(size: 22, weight: .heavy, design: .rounded))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(Theme.green, in: Capsule())
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)

                            if idx < items.count - 1 {
                                Divider().padding(.horizontal, 16)
                            }
                        }
                    }
                    .background(Color.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(Theme.green.opacity(0.18), lineWidth: 1)
                    )
                    .shadow(color: Theme.greenDark.opacity(0.06), radius: 12, y: 4)

                    if !allergies.isEmpty {
                        allergyCard
                            .frame(maxWidth: .infinity)
                    }

                    Text(thanksText)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(Theme.green)
                        .padding(.top, 4)
                }
                .padding(.horizontal, 22)
                .padding(.top, 44)
                .padding(.bottom, 24)
            }

            HStack(spacing: 12) {
                Button {
                    Haptics.medium()
                    UIPasteboard.general.string = formattedOrderText
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                        copied = true
                    }
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(1.8))
                        withAnimation { copied = false }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.subheadline.weight(.bold))
                        Text(copied
                             ? L10n.t("Copied!", ru: "Скопировано!", ko: "복사됨!")
                             : L10n.t("Copy order text", ru: "Скопировать текст", ko: "주문 텍스트 복사"))
                            .font(.subheadline.weight(.bold))
                    }
                    .foregroundStyle(Theme.greenDark)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(Color.white.opacity(0.92), in: Capsule())
                    .overlay(Capsule().stroke(Theme.green.opacity(0.3), lineWidth: 1))
                }
                .buttonStyle(BouncyButtonStyle(scale: 0.96))

                Button {
                    Haptics.light()
                    dismiss()
                } label: {
                    Text(L10n.t("Done", ru: "Готово", ko: "완료"))
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 15)
                        .background(Theme.green, in: Capsule())
                }
                .buttonStyle(BouncyButtonStyle(scale: 0.96))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .background(.ultraThinMaterial)
        }
    }

    private var allergyCard: some View {
        VStack(spacing: 8) {
            if language == "Korean" {
                let koList = allergies.map { TasteOptions.koreanAllergies[$0] ?? $0 }.joined(separator: ", ")
                Text("저는 \(koList) 알레르기가 있어요.")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                Text("빼 주실 수 있나요?")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(.red)
            } else {
                Text("Allergy: \(allergies.joined(separator: ", "))")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }
            Text(L10n.t(
                "I'm allergic to \(TasteOptions.localizedAllergenList(allergies)). Can you leave it out?",
                ru: "У меня аллергия на \(TasteOptions.localizedAllergenList(allergies)). Можно убрать из блюда?",
                ko: "\(TasteOptions.localizedAllergenList(allergies)) 알레르기가 있어요. 빼 주실 수 있나요?"
            ))
                .font(.footnote)
                .foregroundStyle(.red.opacity(0.85))
                .multilineTextAlignment(.center)
        }
        .padding(16)
        .frame(maxWidth: 360)
        .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color.red.opacity(0.35), lineWidth: 2)
        )
    }
}
