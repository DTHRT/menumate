import SwiftUI

// MARK: - Brand Theme

enum Theme {
    static let orange = Color(red: 0.918, green: 0.345, blue: 0.047)       // #EA580C (orange-600)
    static let orangeDark = Color(red: 0.761, green: 0.255, blue: 0.047)   // #C2410C (orange-700)
    static let orangeSoft = Color(red: 1.0, green: 0.969, blue: 0.929)     // #FFF7ED (orange-50)
    static let orangeBorder = Color(red: 0.996, green: 0.843, blue: 0.667) // #FED7AA (orange-200)
    static let surface = Color(red: 0.980, green: 0.980, blue: 0.976)      // #FAFAF9 (stone-50)
    static let border = Color(red: 0.906, green: 0.898, blue: 0.894)       // #E7E5E4 (stone-200)
    static let textPrimary = Color(red: 0.110, green: 0.098, blue: 0.090)  // #1C1917 (stone-900)
    static let textSecondary = Color(red: 0.471, green: 0.443, blue: 0.424)// #78716C (stone-500)
}

// MARK: - Spice Indicator

struct PeppersView: View {
    let level: Int

    var body: some View {
        let clamped = max(0, min(3, level))
        if clamped == 0 {
            Text("not spicy")
                .font(.caption2)
                .foregroundStyle(.secondary)
        } else {
            Text(String(repeating: "🌶️", count: clamped))
                .font(.caption2)
                .accessibilityLabel("Spice \(clamped) of 3")
        }
    }
}

// MARK: - Dish Photo with Wikipedia / Commons Fallback

struct DishPhotoView: View {
    let dish: Dish
    let imageURLString: String?
    var height: CGFloat = 150
    var cornerRadius: CGFloat = 0
    var smallPlaceholder: Bool = false

    @State private var resolvedURL: URL?

    var body: some View {
        Group {
            if let url = resolvedURL {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    case .failure:
                        placeholder
                    case .empty:
                        ZStack {
                            placeholder
                            ProgressView()
                                .tint(Theme.orange)
                        }
                    @unknown default:
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .task(id: "\(imageURLString ?? "")|\(dish.englishName)") {
            if let imageURLString, let url = URL(string: imageURLString) {
                resolvedURL = url
                return
            }
            resolvedURL = await DishImageService.shared.imageURL(
                english: dish.englishName,
                original: dish.originalName
            )
        }
    }

    private var placeholder: some View {
        LinearGradient(
            colors: [
                Color(red: 0.996, green: 0.843, blue: 0.667),
                Color(red: 0.996, green: 0.953, blue: 0.780)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .overlay {
            Text("🍽️")
                .font(.system(size: smallPlaceholder ? 24 : 48))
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
    }

    private func markdownInline(_ raw: String) -> Text {
        if let attr = try? AttributedString(markdown: raw) {
            return Text(attr)
        }
        return Text(raw)
    }
}
