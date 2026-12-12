import SwiftUI

/// Full-screen (on first launch) or sheet character picker for choosing one of the 5 MenuMate companions.
struct MascotPickerView: View {
    @Bindable var appState: AppState
    var isFirstLaunch: Bool = true
    @Environment(\.dismiss) private var dismiss

    @State private var selected: MascotCharacter = .bao

    var body: some View {
        ZStack {
            AmbientGreenBackdrop()

            VStack(spacing: 16) {
                if !isFirstLaunch {
                    HStack {
                        Spacer()
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.body.weight(.bold))
                                .foregroundStyle(Theme.textPrimary)
                                .frame(width: 36, height: 36)
                                .mmGlassCircle(interactive: true)
                        }
                        .accessibilityLabel("Close")
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 22)
                }

                VStack(spacing: 6) {
                    Text(isFirstLaunch
                         ? L10n.t("Choose your food buddy", ru: "Выберите компаньона", ko: "푸드 버디를 선택하세요")
                         : L10n.t("Switch your food buddy", ru: "Сменить компаньона", ko: "푸드 버디 변경"))
                        .font(.title2.weight(.heavy))
                        .foregroundStyle(Theme.greenDark)
                    Text(L10n.t(
                        "They'll read menus, warn about allergies & celebrate every dish with you.",
                        ru: "Переведёт меню, предупредит об аллергенах и поможет выбрать блюдо.",
                        ko: "메뉴 번역, 알레르기 경고, 맞춤 메뉴 추천까지 함께해요."
                    ))
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                }
                .padding(.top, isFirstLaunch ? 24 : 0)

                Spacer(minLength: 4)

                // Floating frameless transparent character hero — fixed stage + text heights so layout never jumps
                VStack(spacing: 14) {
                    ZStack {
                        MascotView(
                            character: selected,
                            mood: .happy,
                            size: 240,
                            animated: true,
                            shape: .plain
                        )
                        .id(selected.rawValue)
                        .transition(.scale(scale: 0.90).combined(with: .opacity))
                    }
                    .frame(width: 248, height: 248)

                    VStack(spacing: 6) {
                        HStack(spacing: 8) {
                            Text(selected.displayName)
                                .font(.largeTitle.weight(.heavy))
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)
                            Text(selected.species)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Theme.greenDark)
                                .lineLimit(1)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .mmGlassCapsule(tint: Theme.green.opacity(0.14))
                        }
                        .frame(height: 44)

                        Text(selected.tagline)
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44, alignment: .top)
                            .padding(.horizontal, 32)
                    }
                    .frame(height: 96, alignment: .top)
                }

                Spacer(minLength: 8)

                // All 5 companions selector strip
                VStack(alignment: .leading, spacing: 10) {
                    Text(L10n.t("ALL 5 COMPANIONS", ru: "ВСЕ 5 КОМПАНЬОНОВ", ko: "5명의 푸드 버디"))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.horizontal, 24)

                    HStack(spacing: 10) {
                        ForEach(MascotCharacter.allCases) { char in
                            let isSelected = selected == char
                            Button {
                                Haptics.selection()
                                withAnimation(.spring(response: 0.34, dampingFraction: 0.72)) {
                                    selected = char
                                }
                            } label: {
                                VStack(spacing: 6) {
                                    ZStack {
                                        Circle()
                                            .fill(isSelected ? Theme.greenSoft : .white.opacity(0.75))
                                        Image(char.assetName(for: .happy))
                                            .resizable()
                                            .scaledToFit()
                                            .padding(4)
                                    }
                                    .frame(width: 60, height: 60)
                                    .clipShape(Circle())
                                    .overlay(
                                        Circle()
                                            .stroke(
                                                isSelected ? Theme.green : Theme.greenBorder.opacity(0.6),
                                                lineWidth: isSelected ? 3.5 : 1.5
                                            )
                                    )
                                    .scaleEffect(isSelected ? 1.08 : 0.95)
                                    .shadow(
                                        color: isSelected ? Theme.green.opacity(0.28) : .clear,
                                        radius: 8,
                                        y: 3
                                    )
                                    Text(char.displayName)
                                        .font(.caption.weight(isSelected ? .bold : .medium))
                                        .foregroundStyle(isSelected ? Theme.greenDark : Theme.textSecondary)
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(BouncyButtonStyle(scale: 0.92))
                            .accessibilityLabel("Choose \(char.displayName) the \(char.species)")
                        }
                    }
                    .padding(.horizontal, 16)
                }

                // Primary Liquid Glass CTA
                Button {
                    Haptics.success()
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                        appState.selectMascot(selected)
                    }
                    if !isFirstLaunch {
                        dismiss()
                    }
                } label: {
                    Text(isFirstLaunch
                         ? L10n.t("Continue with \(selected.displayName) →", ru: "Продолжить с \(selected.displayName) →", ko: "\(selected.displayName)와(과) 시작하기 →")
                         : L10n.t("Switch to \(selected.displayName) ✓", ru: "Выбрать \(selected.displayName) ✓", ko: "\(selected.displayName)(으)로 변경 ✓"))
                        .font(.headline.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .mmProminentGlassButton()
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .padding(.bottom, 20)
            }
        }
        .onAppear {
            selected = appState.selectedMascot
        }
    }
}
