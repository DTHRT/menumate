import SwiftUI

struct DiaryView: View {
    @Bindable var appState: AppState

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if appState.orders.isEmpty {
                        HStack(spacing: 12) {
                            MascotView(character: appState.selectedMascot, mood: .happy, size: 46, animated: true)
                            Text("Nothing yet. Tap \"I'll order this\" on a dish and \(appState.selectedMascot.displayName) will remember your taste.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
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
                                .padding(.vertical, 6)
                                .mmGlassCapsule(tint: Theme.green.opacity(0.16))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 4)
                    }
                } header: {
                    Label("Dishes You Ordered", systemImage: "fork.knife")
                }

                Section {
                    if appState.scans.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("No menus scanned yet.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Button("Try sample Korean menu") {
                                Haptics.light()
                                appState.selectedTab = .chat
                                Task { await appState.scanSampleMenu() }
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.green)
                        }
                        .padding(.vertical, 4)
                    } else {
                        ForEach(appState.scans) { scan in
                            if let result = scan.result {
                                NavigationLink {
                                    ScanDetailView(
                                        scan: ScanPayload(id: scan.id, result: result),
                                        appState: appState
                                    )
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        let lang = result.restaurantLanguage.map { " · \($0)" } ?? ""
                                        Text("\(scan.formattedDate) · \(result.dishes.count) dishes\(lang)")
                                            .font(.caption)
                                            .foregroundStyle(Theme.textSecondary)
                                        let pickNames = result.topPicks
                                            .compactMap { $0.index < result.dishes.count ? result.dishes[$0.index].englishName : nil }
                                        Text(pickNames.isEmpty ? "View menu" : pickNames.joined(separator: " · "))
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(Theme.textPrimary)
                                            .lineLimit(2)
                                    }
                                    .padding(.vertical, 4)
                                }
                            }
                        }
                    }
                } header: {
                    Label("Menus You Scanned", systemImage: "doc.viewfinder")
                }
            }
            .scrollContentBackground(.hidden)
            .background(AmbientGreenBackdrop())
            .navigationTitle("Food Diary")
            .refreshable {
                await appState.loadDiary()
            }
            .task {
                if appState.scans.isEmpty && appState.orders.isEmpty {
                    await appState.loadDiary()
                }
            }
        }
    }
}

struct ScanDetailView: View {
    let scan: ScanPayload
    @Bindable var appState: AppState
    @State private var orderedIndices: Set<Int> = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 12) {
                    MascotView(character: appState.selectedMascot, mood: .celebrate, size: 48, animated: true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(appState.selectedMascot.displayName)'s top \(scan.result.topPicks.count) for you")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(Theme.textPrimary)
                        let lang = scan.result.restaurantLanguage.map { " · \($0) menu" } ?? ""
                        let curr = scan.result.currency.map { " · \($0)" } ?? ""
                        Text("\(scan.result.dishes.count) dishes read\(lang)\(curr)")
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                .padding(.horizontal, 16)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(Array(scan.result.topPicks.enumerated()), id: \.offset) { rank, pick in
                            if pick.index >= 0 && pick.index < scan.result.dishes.count {
                                let dish = scan.result.dishes[pick.index]
                                VStack(alignment: .leading, spacing: 0) {
                                    ZStack(alignment: .topLeading) {
                                        DishPhotoView(dish: dish, imageURLString: pick.image, height: 150)
                                        Text("#\(rank + 1) for you")
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .mmGlassCapsule(tint: Theme.green.opacity(0.85))
                                            .padding(10)
                                    }
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("✨ \(pick.reason)")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(Theme.greenDark)
                                            .lineLimit(2)
                                        HStack {
                                            Text(dish.englishName)
                                                .font(.headline.weight(.bold))
                                                .foregroundStyle(Theme.textPrimary)
                                                .lineLimit(1)
                                            Spacer()
                                            if !dish.price.isEmpty {
                                                Text(dish.price)
                                                    .font(.caption)
                                                    .foregroundStyle(Theme.textSecondary)
                                            }
                                        }
                                        HStack(spacing: 4) {
                                            Text(dish.originalName).lineLimit(1)
                                            Text("·")
                                            PeppersView(level: dish.spice)
                                            if let kcal = dish.kcal {
                                                Text("· ~\(kcal) kcal")
                                            }
                                        }
                                        .font(.caption)
                                        .foregroundStyle(Theme.textSecondary)

                                        HStack(spacing: 8) {
                                            Button {
                                                Haptics.success()
                                                Task {
                                                    if await appState.recordOrderQuick(scanId: scan.id, dish: dish) {
                                                        orderedIndices.insert(pick.index)
                                                    }
                                                }
                                            } label: {
                                                Text(orderedIndices.contains(pick.index) ? "✓ Saved" : "I ordered this")
                                                    .font(.caption.weight(.bold))
                                                    .frame(maxWidth: .infinity)
                                                    .padding(.vertical, 8)
                                                    .background(
                                                        orderedIndices.contains(pick.index) ? Theme.greenDark : Theme.green,
                                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                    )
                                                    .foregroundStyle(.white)
                                            }
                                            .buttonStyle(BouncyButtonStyle())
                                            .disabled(orderedIndices.contains(pick.index))

                                            Button {
                                                Haptics.light()
                                                appState.showServer = ShowServerSelection(
                                                    dish: dish,
                                                    language: scan.result.restaurantLanguage
                                                )
                                            } label: {
                                                Text("🙋")
                                                    .padding(.horizontal, 10)
                                                    .padding(.vertical, 7)
                                                    .background(Theme.textPrimary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                            }
                                            .buttonStyle(BouncyButtonStyle())
                                        }
                                        .padding(.top, 4)
                                    }
                                    .padding(12)
                                }
                                .frame(width: 260)
                                .background(Color(.systemBackground).opacity(0.95), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.greenBorder, lineWidth: 1))
                                .shadow(color: Theme.greenDark.opacity(0.08), radius: 8, y: 3)
                                .onTapGesture {
                                    Haptics.light()
                                    appState.dishSheet = DishSheetSelection(scan: scan, pick: pick, rank: rank)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Full menu (\(scan.result.dishes.count) dishes)")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(Theme.textPrimary)
                        .padding(.horizontal, 16)

                    ForEach(Array(scan.result.dishes.enumerated()), id: \.offset) { idx, dish in
                        let rank = scan.result.topPicks.firstIndex { $0.index == idx } ?? -1
                        let pick = rank >= 0 ? scan.result.topPicks[rank] : DishPick(index: idx)
                        let hit = dish.matchingAllergens(for: appState.userAllergies)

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

                                VStack(alignment: .leading, spacing: 3) {
                                    HStack {
                                        Text(dish.englishName)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(Theme.textPrimary)
                                            .lineLimit(1)
                                        Spacer()
                                        if !dish.price.isEmpty {
                                            Text(dish.price)
                                                .font(.caption)
                                                .foregroundStyle(Theme.textSecondary)
                                        }
                                    }
                                    HStack(spacing: 4) {
                                        Text(dish.originalName).lineLimit(1)
                                        Text("·")
                                        PeppersView(level: dish.spice)
                                        if rank >= 0 {
                                            Text("top pick")
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(Theme.greenDark)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 1)
                                                .background(Theme.greenSoft, in: Capsule())
                                        }
                                    }
                                    .font(.caption)
                                    .foregroundStyle(Theme.textSecondary)

                                    if !hit.isEmpty {
                                        Text("⚠️ \(hit.joined(separator: ", ").lowercased())")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.red)
                                    } else {
                                        Text(dish.description)
                                            .font(.caption)
                                            .foregroundStyle(Theme.textSecondary)
                                            .lineLimit(2)
                                    }
                                }
                            }
                            .padding(12)
                            .mmGlassCard(cornerRadius: 16)
                        }
                        .buttonStyle(BouncyButtonStyle(scale: 0.98))
                        .padding(.horizontal, 16)
                    }
                }
            }
            .padding(.vertical, 16)
        }
        .background(AmbientGreenBackdrop())
        .navigationTitle("Menu Results")
        .navigationBarTitleDisplayMode(.inline)
    }
}
