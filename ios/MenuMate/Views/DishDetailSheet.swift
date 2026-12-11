import SwiftUI

struct DishDetailSheet: View {
    let selection: DishSheetSelection
    let allergies: [String]
    let onChoose: () -> Void
    let onServe: (Dish) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let dish = selection.dish {
            let hit = dish.matchingAllergens(for: allergies)
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        ZStack(alignment: .topLeading) {
                            DishPhotoView(
                                dish: dish,
                                imageURLString: selection.pick.image,
                                height: 240
                            )
                            if selection.rank >= 0 {
                                Text("#\(selection.rank + 1) pick for you")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Theme.orange, in: Capsule())
                                    .padding(12)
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
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("WHY IT FITS YOU")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(Theme.orange)
                                    Text(selection.pick.reason)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(Theme.textPrimary)
                                }
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Theme.orangeSoft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .stroke(Theme.orangeBorder, lineWidth: 1)
                                )
                            }

                            if !hit.isEmpty {
                                HStack(alignment: .top, spacing: 8) {
                                    Text("⚠️")
                                    Text("Contains \(hit.joined(separator: ", ").lowercased()) — ask staff before ordering.")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.red)
                                }
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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
                                        .foregroundStyle(.secondary)
                                    FlowLayout(spacing: 6) {
                                        ForEach(ingredients, id: \.self) { item in
                                            Text(item)
                                                .font(.footnote)
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 5)
                                                .background(Color(.secondarySystemBackground), in: Capsule())
                                        }
                                    }
                                }
                            }

                            if let story = selection.pick.story, !story.isEmpty {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("A BIT OF HISTORY")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(.secondary)
                                    Text(story)
                                        .font(.subheadline)
                                        .foregroundStyle(Theme.textPrimary)
                                }
                            }

                            if let peopleSay = selection.pick.peopleSay, !peopleSay.isEmpty {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("WHAT PEOPLE SAY")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(.secondary)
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
                .safeAreaInset(edge: .bottom) {
                    HStack(spacing: 10) {
                        Button {
                            onServe(dish)
                        } label: {
                            Label("Show", systemImage: "hand.raised.fill")
                                .font(.headline)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 14)
                                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .foregroundStyle(Theme.textPrimary)
                        }

                        Button {
                            onChoose()
                        } label: {
                            Text("I'll order this ✓")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(Theme.orange, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .foregroundStyle(.white)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(.ultraThinMaterial)
                }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.title3)
                                .symbolRenderingMode(.hierarchical)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .navigationBarTitleDisplayMode(.inline)
            }
        }
    }
}
