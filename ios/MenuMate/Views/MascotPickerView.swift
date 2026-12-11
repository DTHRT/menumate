import SwiftUI

/// Full-screen (on first launch) or sheet character picker for choosing one of the 5 MenuMate companions.
struct MascotPickerView: View {
    @Bindable var appState: AppState
    var isFirstLaunch: Bool = true
    @Environment(\.dismiss) private var dismiss

    @State private var selected: MascotCharacter = .bao
    @State private var previewMood: MascotMood = .happy

    private let moodOptions: [(mood: MascotMood, label: String, emoji: String)] = [
        (.happy, "Happy", "😊"),
        (.think, "Think", "🤔"),
        (.warn, "Alert", "⚠️"),
        (.celebrate, "Yay!", "🎉")
    ]

    var body: some View {
        ZStack {
            AmbientGreenBackdrop()

            VStack(spacing: 18) {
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
                    .padding(.top, 8)
                }

                VStack(spacing: 6) {
                    Text(isFirstLaunch ? "Choose your food buddy" : "Switch your food buddy")
                        .font(.title2.weight(.heavy))
                        .foregroundStyle(Theme.greenDark)
                    Text("They'll read menus, warn about allergies & celebrate every dish with you.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }
                .padding(.top, isFirstLaunch ? 20 : 0)

                // Hero animated sprite preview card
                VStack(spacing: 14) {
                    MascotView(
                        character: selected,
                        mood: previewMood,
                        size: 190,
                        animated: true,
                        shape: .roundedRect(36)
                    )
                    .id("\(selected.rawValue)-\(previewMood.rawValue)")
                    .transition(.scale(scale: 0.92).combined(with: .opacity))

                    VStack(spacing: 4) {
                        HStack(spacing: 6) {
                            Text(selected.displayName)
                                .font(.title.weight(.heavy))
                                .foregroundStyle(Theme.textPrimary)
                            Text(selected.species)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Theme.greenDark)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(Theme.greenSoft, in: Capsule())
                        }
                        Text(selected.tagline)
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 12)

                    // Interactive pose preview selector
                    GlassGroup(spacing: 6) {
                        HStack(spacing: 6) {
                            ForEach(moodOptions, id: \.mood) { item in
                                let active = previewMood == item.mood
                                Button {
                                    Haptics.selection()
                                    withAnimation(.spring(response: 0.3, dampingFraction: 0.72)) {
                                        previewMood = item.mood
                                    }
                                } label: {
                                    Text("\(item.emoji) \(item.label)")
                                        .font(.caption.weight(.semibold))
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .foregroundStyle(active ? .white : Theme.greenDark)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .mmGlassCapsule(
                                            tint: active ? Theme.green : Theme.green.opacity(0.12),
                                            interactive: true
                                        )
                                }
                                .buttonStyle(BouncyButtonStyle(scale: 0.94))
                            }
                        }
                    }
                }
                .padding(.vertical, 18)
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity)
                .mmGlassCard(cornerRadius: 28, tint: Theme.green.opacity(0.08))
                .padding(.horizontal, 20)

                // All 5 characters selector strip
                VStack(alignment: .leading, spacing: 8) {
                    Text("ALL 5 COMPANIONS")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.horizontal, 24)

                    HStack(spacing: 10) {
                        ForEach(MascotCharacter.allCases) { char in
                            let isSelected = selected == char
                            Button {
                                Haptics.selection()
                                withAnimation(.spring(response: 0.32, dampingFraction: 0.72)) {
                                    selected = char
                                    previewMood = .happy
                                }
                            } label: {
                                VStack(spacing: 5) {
                                    Image(char.assetName(for: .happy))
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 58, height: 58)
                                        .clipShape(Circle())
                                        .overlay(
                                            Circle()
                                                .stroke(
                                                    isSelected ? Theme.green : Theme.greenBorder.opacity(0.6),
                                                    lineWidth: isSelected ? 3.5 : 1.5
                                                )
                                        )
                                        .scaleEffect(isSelected ? 1.08 : 0.96)
                                        .shadow(
                                            color: isSelected ? Theme.green.opacity(0.32) : .clear,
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

                Spacer(minLength: 4)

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
                    Text(isFirstLaunch ? "Continue with \(selected.displayName) →" : "Switch to \(selected.displayName) ✓")
                        .font(.headline.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .mmProminentGlassButton()
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
        }
        .onAppear {
            selected = appState.selectedMascot
        }
    }
}
