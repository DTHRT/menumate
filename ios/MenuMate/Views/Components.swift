import SwiftUI

// MARK: - Brand Theme (Fresh Emerald & Duolingo-inspired Green)

enum Theme {
    static let green = Color(red: 0.133, green: 0.725, blue: 0.310)        // #22B94F primary vibrant green
    static let greenBright = Color(red: 0.345, green: 0.800, blue: 0.008)  // #58CC02 playful lime highlight
    static let greenDark = Color(red: 0.082, green: 0.502, blue: 0.239)    // #15803D rich emerald text
    static let greenSoft = Color(red: 0.925, green: 0.992, blue: 0.945)    // #ECFDF1 fresh mint tint
    static let greenBorder = Color(red: 0.733, green: 0.969, blue: 0.816)  // #BBF7D0 soft mint border
    static let mintGlow = Color(red: 0.863, green: 0.988, blue: 0.906)     // #DCFCE7 ambient glass tint
    static let surface = Color(red: 0.969, green: 0.988, blue: 0.973)      // #F7FBF8 crisp green-tinted white
    static let border = Color(red: 0.886, green: 0.925, blue: 0.898)       // #E2ECE5 subtle sage border
    static let textPrimary = Color(red: 0.067, green: 0.110, blue: 0.082)  // #111C15 deep forest ink
    static let textSecondary = Color(red: 0.333, green: 0.408, blue: 0.361)// #55685C muted sage ink

    static let greenGradient = LinearGradient(
        colors: [greenBright, green],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

// MARK: - Spice Indicator

struct PeppersView: View {
    let level: Int

    var body: some View {
        let clamped = max(0, min(3, level))
        if clamped == 0 {
            Text(L10n.t("Mild", ru: "Не острое", ko: "순한맛"))
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
        } else {
            HStack(spacing: 1.5) {
                ForEach(0..<clamped, id: \.self) { _ in
                    Image(systemName: "flame.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(clamped >= 3 ? Color.red : Color.orange)
                }
            }
            .accessibilityLabel(L10n.t("Spice \(clamped) of 3", ru: "Острота \(clamped) из 3", ko: "매운맛 \(clamped)/3"))
        }
    }
}

// MARK: - Dish Photo with Live Studio-Photo Loader & Auto-Refresh

struct DishPhotoView: View {
    let dish: Dish
    let imageURLString: String?
    var height: CGFloat = 150
    var cornerRadius: CGFloat = 0
    var smallPlaceholder: Bool = false

    @State private var resolvedURL: URL?
    @State private var isRenderingPhoto: Bool = true
    @State private var shimmerPhase: CGFloat = -1.0

    var body: some View {
        Color.clear
            .frame(height: height)
            .frame(maxWidth: .infinity)
            .overlay {
                if let url = resolvedURL {
                    AsyncImage(url: url, transaction: Transaction(animation: .easeInOut(duration: 0.3))) { phase in
                        switch phase {
                        case .success(let image):
                            image
                                .resizable()
                                .scaledToFill()
                                .transition(.opacity)
                        case .failure:
                            staticPlaceholder
                        case .empty:
                            renderingLoader(label: L10n.t("Loading photo…", ru: "Загружаем фото…", ko: "사진 불러오는 중…"))
                        @unknown default:
                            staticPlaceholder
                        }
                    }
                } else if isRenderingPhoto {
                    renderingLoader(label: L10n.t("Rendering photo…", ru: "Создаём фото…", ko: "사진 생성 중…"))
                } else {
                    staticPlaceholder
                }
            }
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .task(id: "\(imageURLString ?? "")|\(dish.englishName)") {
                isRenderingPhoto = true
                if let imageURLString,
                   !imageURLString.contains("wikimedia.org"),
                   !imageURLString.contains("wikipedia.org"),
                   let url = URL(string: imageURLString) {
                    resolvedURL = url
                    isRenderingPhoto = false
                    return
                }

                // Poll Supabase until background studio photo generation completes (up to ~60s).
                let maxAttempts = 24
                for attempt in 0..<maxAttempts {
                    if Task.isCancelled { return }
                    let status = await DishImageService.shared.resolveStatus(
                        english: dish.englishName,
                        original: dish.originalName
                    )
                    if Task.isCancelled { return }
                    switch status {
                    case .ready(let url):
                        withAnimation(.easeInOut(duration: 0.3)) {
                            resolvedURL = url
                            isRenderingPhoto = false
                        }
                        return
                    case .pending:
                        isRenderingPhoto = true
                    case .missing:
                        // First few attempts stay in rendering state in case DB trigger just fired.
                        if attempt >= 4 {
                            isRenderingPhoto = false
                            return
                        }
                    }
                    try? await Task.sleep(for: .seconds(2.5))
                }
                isRenderingPhoto = false
            }
    }

    private func renderingLoader(label: String) -> some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.86, green: 0.97, blue: 0.90),
                    Color(red: 0.93, green: 0.99, blue: 0.95)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // Smooth Apple-style diagonal shimmer sweep
            GeometryReader { geo in
                LinearGradient(
                    colors: [
                        .clear,
                        Color.white.opacity(0.55),
                        .clear
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .frame(width: geo.size.width * 0.7)
                .offset(x: shimmerPhase * geo.size.width * 1.4)
                .onAppear {
                    shimmerPhase = -1.0
                    withAnimation(.linear(duration: 1.4).repeatForever(autoreverses: false)) {
                        shimmerPhase = 1.2
                    }
                }
            }

            if smallPlaceholder {
                ProgressView()
                    .controlSize(.small)
                    .tint(Theme.greenDark)
            } else {
                VStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.regular)
                        .tint(Theme.greenDark)
                    Text(label)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.greenDark.opacity(0.85))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.75), in: Capsule())
                }
            }
        }
    }

    private var staticPlaceholder: some View {
        LinearGradient(
            colors: [
                Color(red: 0.78, green: 0.96, blue: 0.85),
                Color(red: 0.90, green: 0.99, blue: 0.93)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .overlay {
            Image(systemName: "fork.knife")
                .font(.system(size: smallPlaceholder ? 18 : 34, weight: .medium))
                .foregroundStyle(Theme.greenDark.opacity(0.45))
        }
    }
}

// MARK: - Wrapping Flow Layout for Chips

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > maxWidth && x > 0 {
                widest = max(widest, x - spacing)
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        widest = max(widest, max(0, x - spacing))
        return CGSize(width: proposal.width ?? widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX && x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// MARK: - Markdown Text Helper

struct MarkdownTextView: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(text.components(separatedBy: "\n").enumerated()), id: \.offset) { _, line in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty {
                    Spacer().frame(height: 2)
                } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("• ") {
                    HStack(alignment: .top, spacing: 6) {
                        Text("•")
                        markdownInline(String(trimmed.dropFirst(2)))
                    }
                } else {
                    markdownInline(line)
                }
            }
        }
        .font(.body)
        .foregroundStyle(Theme.textPrimary)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func markdownInline(_ raw: String) -> Text {
        if let attr = try? AttributedString(markdown: raw) {
            return Text(attr)
        }
        return Text(raw)
    }
}
