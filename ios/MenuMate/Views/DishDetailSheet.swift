import SwiftUI

struct DishDetailSheet: View {
    let selection: DishSheetSelection
    let mascot: MascotCharacter
    let allergies: [String]
    var diet: String? = nil
    let onChoose: () -> Void
    let onServe: (Dish) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let dish = selection.dish {
            let hit = dish.matchingAllergens(for: allergies)
            let dietWarn = dish.dietViolation(for: diet)
            NavigationStack {
                ZStack {
                    AmbientGreenBackdrop()

                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            ZStack(alignment: .topLeading) {
                                DishPhotoView(
                                    dish: dish,
                                    imageURLString: selection.pick.image,
                                    height: 248
                                )
                                if selection.rank >= 0 {
                                    Text("#\(selection.rank + 1) pick for you")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .mmGlassCapsule(tint: Theme.green.opacity(0.85))
                                        .padding(14)
                                }
                            }

                            VStack(alignment: .leading, spacing: 16) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(dish.englishName)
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
                                            Text("· ~\(kcal) kcal")
                                        }
                                    }
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.textSecondary)
                                }

                                if !selection.pick.reason.isEmpty {
                                    HStack(alignment: .top, spacing: 12) {
                                        MascotView(character: mascot, mood: .celebrate, size: 46, animated: true)
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text("WHY \(mascot.displayName.uppercased()) PICKED THIS")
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
                                            hit.isEmpty ? nil : "Contains \(hit.joined(separator: ", ").lowercased())",
                                            dietWarn
                                        ].compactMap { $0 }.joined(separator: " · ")
                                        Text("\(parts) — ask staff before ordering.")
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
                                        Text("WHAT'S IN IT")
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
                                        Text("A BIT OF HISTORY")
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(Theme.textSecondary)
                                        Text(story)
                                            .font(.subheadline)
                                            .foregroundStyle(Theme.textPrimary)
                                    }
                                }

                                if let peopleSay = selection.pick.peopleSay, !peopleSay.isEmpty {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("WHAT PEOPLE SAY")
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
                    GlassGroup(spacing: 10) {
                        HStack(spacing: 10) {
                            Button {
                                Haptics.light()
                                onServe(dish)
                            } label: {
                                Label("Show", systemImage: "hand.raised.fill")
                                    .font(.headline)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 8)
                            }
                            .mmGlassButton()

                            Button {
                                Haptics.success()
                                onChoose()
                            } label: {
                                Text("I'll order this ✓")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                            }
                            .mmProminentGlassButton()
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.body.weight(.semibold))
                        }
                        .accessibilityLabel("Close")
                    }
                }
                .navigationBarTitleDisplayMode(.inline)
            }
        }
    }
}
