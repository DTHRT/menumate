import SwiftUI

/// Full-screen high-contrast card meant to turn toward the restaurant server (matches `lib/serve.tsx`).
struct ShowServerView: View {
    let dish: Dish
    let language: String?
    let allergies: [String]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .topTrailing) {
            LinearGradient(
                colors: [Color.white, Theme.greenSoft.opacity(0.65)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 24) {
                Spacer()

                Text(L10n.t("Turn your phone to the server", ru: "Покажите экран официанту", ko: "직원에게 화면을 보여주세요"))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.textSecondary)

                Text(dish.originalName)
                    .font(.system(size: 52, weight: .heavy, design: .rounded))
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal)

                if let language, let phrase = TasteOptions.pleasePhrase[language] {
                    Text(phrase)
                        .font(.title.weight(.bold))
                        .foregroundStyle(Theme.green)
                        .multilineTextAlignment(.center)
                }

                Text(dish.price.isEmpty ? dish.englishName : "\(dish.englishName) · \(dish.price)")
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
            .accessibilityLabel("Close")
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
            Text("I'm allergic to \(allergies.joined(separator: ", ").lowercased()). Can you leave it out?")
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
