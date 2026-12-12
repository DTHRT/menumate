import UIKit
import Vision

struct OCRTextBlock: Sendable, Codable, Equatable {
    let text: String
    /// Upright normalized Vision coordinates (origin bottom-left: x in [0,1] left->right, y in [0,1] bottom->top).
    let minX: Double
    let maxX: Double
    let minY: Double
    let maxY: Double

    var midX: Double { (minX + maxX) * 0.5 }
    var midY: Double { (minY + maxY) * 0.5 }
}

struct PreparedMenuPhoto: Sendable {
    let jpegData: Data
    let ocrBlocks: [OCRTextBlock]
    let appliedRotationDegrees: Int

    var ocrLines: [String] { ocrBlocks.map(\.text) }

    /// True when Vision extracted enough readable text from the photo to look like a menu.
    var hasReadableMenuText: Bool {
        let nonSpaceChars = ocrBlocks.reduce(0) { acc, blk in
            acc + blk.text.filter { !$0.isWhitespace }.count
        }
        return ocrBlocks.count >= 2 && nonSpaceChars >= 10
    }
}

struct MenuGroundingOutcome: Sendable {
    let result: ScanResult
    let removedDishes: Int
    let clearedPrices: Int
    let unreliable: Bool
    /// Maps each surviving client dish index -> its original index in the server's `dishes` array.
    let serverIndexByClientIndex: [Int]
    /// Original server indices of dishes dropped as ungrounded (always excluded from server repick).
    let removedServerIndices: [Int]
}

enum ImageUtils {
    /// Resizes image so its longest side is at most `maxDimension` and compresses as JPEG (0.85),
    /// matching the web app's `shrink()` helper.
    static func prepareMenuJPEG(from image: UIImage, maxDimension: CGFloat = 1600, quality: CGFloat = 0.85) -> Data? {
        let normalized = normalizedUpImage(image, maxDimension: maxDimension)
        return normalized.jpegData(compressionQuality: quality)
    }

    /// Normalizes EXIF orientation, automatically detects 90°/180°/270° rotated menu photos using
    /// a single on-device Vision OCR pass (via text quad reading direction `topRight - topLeft`),
    /// rotates them upright, extracts spatially-anchored OCR blocks for grounding, and encodes JPEG.
    static func prepareMenuPhoto(from image: UIImage, maxDimension: CGFloat = 1600, quality: CGFloat = 0.85) -> PreparedMenuPhoto? {
        let uprightBase = normalizedUpImage(image, maxDimension: maxDimension)
        let analysis = analyzeTextAndOrientation(for: uprightBase)
        let finalImage = analysis.fixDegreesCW == 0
            ? uprightBase
            : rotateClockwise(uprightBase, degrees: analysis.fixDegreesCW)
        guard let jpeg = finalImage.jpegData(compressionQuality: quality) else { return nil }
        return PreparedMenuPhoto(
            jpegData: jpeg,
            ocrBlocks: analysis.ocrBlocks,
            appliedRotationDegrees: analysis.fixDegreesCW
        )
    }

    static func sampleMenuJPEG() -> Data? {
        guard let url = Bundle.main.url(forResource: "sample-menu", withExtension: "jpg"),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        if let image = UIImage(data: data), let shrunk = prepareMenuJPEG(from: image) {
            return shrunk
        }
        return data
    }

    // MARK: - Orientation Detection & Rotation

    private static func normalizedUpImage(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let size = image.size
        let longest = max(size.width, size.height)
        let targetSize: CGSize
        if longest > maxDimension && longest > 0 {
            let scale = maxDimension / longest
            targetSize = CGSize(width: round(size.width * scale), height: round(size.height * scale))
        } else {
            targetSize = size
        }

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }

    static func rotateClockwise(_ image: UIImage, degrees: Int) -> UIImage {
        let norm = ((degrees % 360) + 360) % 360
        guard norm != 0 else { return image }
        let size = image.size
        let newSize = (norm == 90 || norm == 270) ? CGSize(width: size.height, height: size.width) : size
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: newSize, format: format)
        return renderer.image { ctx in
            ctx.cgContext.translateBy(x: newSize.width / 2, y: newSize.height / 2)
            ctx.cgContext.rotate(by: CGFloat(norm) * .pi / 180.0)
            image.draw(in: CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height))
        }
    }

    private struct TextOrientationAnalysis {
        let fixDegreesCW: Int
        let ocrBlocks: [OCRTextBlock]
    }

    /// Runs a single `.accurate` Vision OCR pass and inspects each text quad's reading vector
    /// (`topRight - topLeft`, in Vision's bottom-left coordinate space) to determine the exact
    /// clockwise rotation (0°, 90°, 180°, or 270°) needed to make the menu photo upright.
    private static func analyzeTextAndOrientation(for image: UIImage) -> TextOrientationAnalysis {
        guard let cgImage = image.cgImage else {
            return TextOrientationAnalysis(fixDegreesCW: 0, ocrBlocks: [])
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return TextOrientationAnalysis(fixDegreesCW: 0, ocrBlocks: [])
        }
        guard let results = request.results, !results.isEmpty else {
            return TextOrientationAnalysis(fixDegreesCW: 0, ocrBlocks: [])
        }

        var votes: [Int: Int] = [0: 0, 90: 0, 180: 0, 270: 0]
        var totalVotedChars = 0

        for obs in results {
            guard let top = obs.topCandidates(1).first, top.confidence >= 0.25 else { continue }
            let cleaned = top.string.trimmingCharacters(in: .whitespacesAndNewlines)
            let charCount = cleaned.filter { !$0.isWhitespace }.count
            guard charCount >= 2 else { continue }

            let dx = obs.topRight.x - obs.topLeft.x
            let dy = obs.topRight.y - obs.topLeft.y
            let fixDegCW: Int
            if abs(dx) >= abs(dy) {
                fixDegCW = dx >= 0 ? 0 : 180
            } else {
                fixDegCW = dy < 0 ? 270 : 90
            }
            votes[fixDegCW, default: 0] += charCount
            totalVotedChars += charCount
        }

        var chosenDegrees = 0
        if totalVotedChars >= 12,
           let best = votes.max(by: { $0.value < $1.value }),
           best.key != 0,
           best.value >= max(12, Int(Double(totalVotedChars) * 0.60)) {
            chosenDegrees = best.key
        }

        var rawBlocks: [OCRTextBlock] = []
        for obs in results {
            guard let top = obs.topCandidates(1).first, top.confidence >= 0.25 else { continue }
            let cleaned = top.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty else { continue }
            let r = uprightRect(obs.boundingBox, fixDegreesCW: chosenDegrees)
            rawBlocks.append(OCRTextBlock(
                text: cleaned,
                minX: Double(r.minX),
                maxX: Double(r.maxX),
                minY: Double(r.minY),
                maxY: Double(r.maxY)
            ))
        }

        // Order OCR blocks in upright reading order (top-to-bottom, left-to-right).
        let sorted = rawBlocks.sorted { lhs, rhs in
            if abs(lhs.midY - rhs.midY) > 0.015 {
                return lhs.midY > rhs.midY
            }
            return lhs.minX < rhs.minX
        }

        let capped = Array(sorted.prefix(250))
        return TextOrientationAnalysis(fixDegreesCW: chosenDegrees, ocrBlocks: capped)
    }

    private static func uprightPoint(_ p: CGPoint, fixDegreesCW: Int) -> CGPoint {
        switch fixDegreesCW {
        case 90:  return CGPoint(x: p.y, y: 1.0 - p.x)
        case 180: return CGPoint(x: 1.0 - p.x, y: 1.0 - p.y)
        case 270: return CGPoint(x: 1.0 - p.y, y: p.x)
        default:  return p
        }
    }

    private static func uprightRect(_ box: CGRect, fixDegreesCW: Int) -> CGRect {
        let corners = [
            CGPoint(x: box.minX, y: box.minY),
            CGPoint(x: box.maxX, y: box.minY),
            CGPoint(x: box.minX, y: box.maxY),
            CGPoint(x: box.maxX, y: box.maxY),
        ].map { uprightPoint($0, fixDegreesCW: fixDegreesCW) }
        let xs = corners.map(\.x)
        let ys = corners.map(\.y)
        let minX = xs.min() ?? 0
        let maxX = xs.max() ?? 0
        let minY = ys.min() ?? 0
        let maxY = ys.max() ?? 0
        return CGRect(x: minX, y: minY, width: max(0, maxX - minX), height: max(0, maxY - minY))
    }
}

// MARK: - Deterministic OCR Grounding Verifier

enum MenuGroundingVerifier {
    /// Verifies dishes and prices returned by the AI against spatially-anchored on-device OCR blocks.
    /// Drops ungrounded/hallucinated dishes, verifies each price against local printed prices near that
    /// dish (so a price from another row cannot validate a wrong price), tracks server-index mapping
    /// for safe repick exclusions, and flags unreliable scans so the UI asks to retake instead of guessing.
    static func verify(result: ScanResult, ocrBlocks: [OCRTextBlock]) -> MenuGroundingOutcome {
        let identityMap = Array(0..<result.dishes.count)
        if result.unreadable == true {
            let empty = ScanResult(
                restaurantLanguage: result.restaurantLanguage,
                currency: result.currency,
                dishes: [],
                country: result.country,
                topPicks: [],
                menuNotes: [],
                unreadable: true,
                unreadableReason: result.unreadableReason
            )
            return MenuGroundingOutcome(
                result: empty,
                removedDishes: result.dishes.count,
                clearedPrices: 0,
                unreliable: true,
                serverIndexByClientIndex: [],
                removedServerIndices: identityMap
            )
        }

        let normalizedBlocks: [(block: OCRTextBlock, norm: String, compact: String)] = ocrBlocks.compactMap { blk in
            let norm = normalizeText(blk.text)
            guard !norm.isEmpty else { return nil }
            return (blk, norm, norm.replacingOccurrences(of: " ", with: ""))
        }
        let fullNormalizedOCR = normalizedBlocks.map(\.norm).joined(separator: " ")
        let compactOCR = fullNormalizedOCR.replacingOccurrences(of: " ", with: "")

        // Only enforce strict OCR filtering when Vision extracted substantial text from the photo.
        guard normalizedBlocks.count >= 3 && compactOCR.count >= 24 else {
            return MenuGroundingOutcome(
                result: result,
                removedDishes: 0,
                clearedPrices: 0,
                unreliable: result.dishes.isEmpty,
                serverIndexByClientIndex: identityMap,
                removedServerIndices: []
            )
        }

        let globalOCRPrices = extractNormalizedPriceTokens(from: ocrBlocks.map(\.text))
        let compactOCRDigits = ocrBlocks.map(\.text).joined(separator: " ").filter { $0.isNumber }

        var groundedDishes: [Dish] = []
        var serverIndexByClientIndex: [Int] = []
        var removedServerIndices: [Int] = []
        var oldToNewIndex: [Int: Int] = [:]
        var removedDishes = 0
        var clearedPrices = 0

        for (oldIdx, dish) in result.dishes.enumerated() {
            let matchedBlocks = findMatchingBlocks(
                dish: dish,
                fullNormalizedOCR: fullNormalizedOCR,
                compactOCR: compactOCR,
                normalizedBlocks: normalizedBlocks
            )
            guard let matched = matchedBlocks else {
                removedDishes += 1
                removedServerIndices.append(oldIdx)
                continue
            }

            var verifiedPrice = dish.price
            if !dish.price.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let localPrices = extractLocalPrices(near: matched, allBlocks: ocrBlocks)
                if !localPrices.isEmpty {
                    // Dish has a clear printed price next to/below it: require exact match with that local price!
                    if !isPriceInSet(dish.price, allowedPrices: localPrices) {
                        verifiedPrice = ""
                        clearedPrices += 1
                    }
                } else if globalOCRPrices.count >= 2,
                          !isPriceGroundedGlobally(dish.price, ocrPrices: globalOCRPrices, compactOCRDigits: compactOCRDigits) {
                    verifiedPrice = ""
                    clearedPrices += 1
                }
            }

            let updatedDish = Dish(
                originalName: dish.originalName,
                englishName: dish.englishName,
                localizedName: dish.localizedName,
                description: dish.description,
                spice: dish.spice,
                price: verifiedPrice,
                allergens: dish.allergens,
                contains: dish.contains,
                kcal: dish.kcal,
                category: dish.category,
                portion: dish.portion
            )
            oldToNewIndex[oldIdx] = groundedDishes.count
            serverIndexByClientIndex.append(oldIdx)
            groundedDishes.append(updatedDish)
        }

        let remappedPicks: [DishPick] = result.topPicks.compactMap { pick in
            guard let newIdx = oldToNewIndex[pick.index] else { return nil }
            return DishPick(
                index: newIdx,
                reason: pick.reason,
                ingredients: pick.ingredients,
                story: pick.story,
                peopleSay: pick.peopleSay,
                image: pick.image
            )
        }

        let originalCount = result.dishes.count
        let tooManyHallucinations = originalCount >= 4 && ((removedDishes + clearedPrices) * 100 >= originalCount * 60)
        let tooFewGrounded = groundedDishes.isEmpty || (originalCount >= 3 && groundedDishes.count < 2)
        let unreliable = tooManyHallucinations || tooFewGrounded

        let verified = ScanResult(
            restaurantLanguage: result.restaurantLanguage,
            currency: result.currency,
            dishes: unreliable ? [] : groundedDishes,
            country: result.country,
            topPicks: unreliable ? [] : remappedPicks,
            menuNotes: result.menuNotes,
            unreadable: unreliable ? true : result.unreadable,
            unreadableReason: unreliable ? "ocr_mismatch" : result.unreadableReason
        )
        return MenuGroundingOutcome(
            result: verified,
            removedDishes: removedDishes,
            clearedPrices: clearedPrices,
            unreliable: unreliable,
            serverIndexByClientIndex: unreliable ? [] : serverIndexByClientIndex,
            removedServerIndices: unreliable ? identityMap : removedServerIndices
        )
    }

    private static func normalizeText(_ raw: String) -> String {
        let strippedParens = raw.replacingOccurrences(of: #"\([^)]*\)"#, with: " ", options: .regularExpression)
        let lowered = strippedParens.lowercased()
        let allowed = lowered.unicodeScalars.map { scalar -> Character in
            if CharacterSet.alphanumerics.contains(scalar) {
                return Character(scalar)
            }
            return " "
        }
        return String(allowed)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    private static func containsNonLatinScript(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            scalar.value > 0x024F && CharacterSet.letters.contains(scalar)
        }
    }

    private static func editDistance(_ a: [Character], _ b: [Character]) -> Int {
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var prev = Array(0...b.count)
        var curr = Array(repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            curr[0] = i
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                curr[j] = min(prev[j] + 1, curr[j - 1] + 1, prev[j - 1] + cost)
            }
            swap(&prev, &curr)
        }
        return prev[b.count]
    }

    /// Returns the matching OCR block(s) if the dish is grounded in the photo's text, or `nil` if ungrounded.
    /// An empty array means grounded across multiple/joined OCR tokens without a single anchor block.
    private static func findMatchingBlocks(
        dish: Dish,
        fullNormalizedOCR: String,
        compactOCR: String,
        normalizedBlocks: [(block: OCRTextBlock, norm: String, compact: String)]
    ) -> [OCRTextBlock]? {
        let origNorm = normalizeText(dish.originalName)
        let engNorm = normalizeText(dish.englishName)
        // If originalName is in a non-Latin script (Korean, Japanese, Chinese, etc.) and the photo OCR
        // also contains non-Latin script, match strictly against originalName so English translations
        // cannot accidentally match unrelated Latin text (e.g. browser chrome or brand labels).
        let candidates: [String]
        if !origNorm.isEmpty && containsNonLatinScript(origNorm) && containsNonLatinScript(compactOCR) {
            candidates = [origNorm]
        } else {
            candidates = [origNorm, engNorm].filter { !$0.isEmpty }
        }

        for candidate in candidates {
            let compact = candidate.replacingOccurrences(of: " ", with: "")
            guard compact.count >= 2 else { continue }

            // 1. Direct block-level substring match (gives exact spatial anchor for local price check)
            let directBlocks = normalizedBlocks.filter { item in
                item.compact.contains(compact)
                    || (item.compact.count >= 3 && compact.contains(item.compact) && Double(item.compact.count) / Double(compact.count) >= 0.75)
            }.map(\.block)
            if !directBlocks.isEmpty {
                return directBlocks
            }

            // 2. Ordered Levenshtein edit-distance match against individual OCR blocks
            //    (tolerates genuine 1-2 char OCR typos like 돈가스/돈까스, never unordered letter bags).
            if compact.count >= 3 {
                let targetChars = Array(compact)
                let maxDist = compact.count >= 6 ? 2 : 1
                let fuzzyBlocks = normalizedBlocks.filter { item in
                    guard abs(item.compact.count - compact.count) <= maxDist else { return false }
                    return editDistance(targetChars, Array(item.compact)) <= maxDist
                }.map(\.block)
                if !fuzzyBlocks.isEmpty {
                    return fuzzyBlocks
                }
            }

            // 3. Cross-block substring / token match (dish name split across adjacent lines)
            if compactOCR.contains(compact) || fullNormalizedOCR.contains(candidate) {
                return []
            }
            let tokens = candidate.split(separator: " ").map(String.init).filter { $0.count >= 2 }
            if tokens.count >= 2 {
                let matchedTokenBlocks = normalizedBlocks.filter { item in
                    tokens.contains { item.compact.contains($0) }
                }.map(\.block)
                let matchedCount = tokens.filter { compactOCR.contains($0) }.count
                if matchedCount * 2 >= tokens.count {
                    return matchedTokenBlocks
                }
            }
        }
        return nil
    }

    /// Finds price tokens printed on the same OCR block, immediately to the right on the same row,
    /// or directly underneath in a vertical card/grid layout.
    private static func extractLocalPrices(near matchedBlocks: [OCRTextBlock], allBlocks: [OCRTextBlock]) -> Set<String> {
        guard !matchedBlocks.isEmpty else { return [] }
        var prices = Set<String>()

        for anchor in matchedBlocks {
            // 1. Price inside the matched block itself
            prices.formUnion(extractNormalizedPriceTokens(from: [anchor.text]))

            // 2. Price on the same horizontal row to the right (supports both tight multi-column
            //    and wide single-column right-aligned menus, as long as no other non-price block sits between them)
            for other in allBlocks {
                let dy = abs(other.midY - anchor.midY)
                let horizontalGap = other.minX - anchor.maxX
                var sameRowToRight = dy <= 0.032 && other.minX >= anchor.minX - 0.02 && horizontalGap <= 0.65
                if sameRowToRight && horizontalGap > 0.22 {
                    let blockedByAnotherColumn = allBlocks.contains { mid in
                        abs(mid.midY - anchor.midY) <= 0.032
                            && mid.minX > anchor.maxX + 0.01
                            && mid.maxX < other.minX - 0.01
                            && extractNormalizedPriceTokens(from: [mid.text]).isEmpty
                    }
                    if blockedByAnotherColumn { sameRowToRight = false }
                }
                // 3. Price directly underneath the dish name (e.g. photo card layout: title above price)
                let verticalGap = anchor.minY - other.maxY
                let directlyBelow = abs(other.midX - anchor.midX) <= 0.09 && verticalGap >= -0.015 && verticalGap <= 0.065
                if sameRowToRight || directlyBelow {
                    let tokens = extractNormalizedPriceTokens(from: [other.text])
                    if !tokens.isEmpty {
                        prices.formUnion(tokens)
                    }
                }
            }
        }
        return prices
    }

    private static func extractNormalizedPriceTokens(from lines: [String]) -> Set<String> {
        guard let regex = try? NSRegularExpression(pattern: #"\d+(?:[.,]\d+)*"#) else { return [] }
        var out = Set<String>()
        for line in lines {
            let ns = NSRange(line.startIndex..., in: line)
            for match in regex.matches(in: line, range: ns) {
                guard let r = Range(match.range, in: line) else { continue }
                let raw = String(line[r])
                if let norm = normalizePriceNumber(raw) {
                    out.insert(norm)
                }
            }
        }
        return out
    }

    private static func normalizePriceNumber(_ raw: String) -> String? {
        let digitsOnly = raw.filter { $0.isNumber }
        guard !digitsOnly.isEmpty else { return nil }
        if let dotIdx = raw.lastIndex(of: "."), raw.distance(from: dotIdx, to: raw.endIndex) <= 3 {
            return raw.replacingOccurrences(of: ",", with: "")
        }
        return digitsOnly
    }

    private static func isPriceInSet(_ price: String, allowedPrices: Set<String>) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: #"\d+(?:[.,]\d+)*"#) else { return true }
        let ns = NSRange(price.startIndex..., in: price)
        let matches = regex.matches(in: price, range: ns)
        guard !matches.isEmpty else { return true }
        for match in matches {
            guard let r = Range(match.range, in: price),
                  let norm = normalizePriceNumber(String(price[r])) else { continue }
            if allowedPrices.contains(norm) { return true }
        }
        return false
    }

    private static func isPriceGroundedGlobally(_ price: String, ocrPrices: Set<String>, compactOCRDigits: String) -> Bool {
        if isPriceInSet(price, allowedPrices: ocrPrices) { return true }
        guard let regex = try? NSRegularExpression(pattern: #"\d+(?:[.,]\d+)*"#) else { return true }
        let ns = NSRange(price.startIndex..., in: price)
        for match in regex.matches(in: price, range: ns) {
            guard let r = Range(match.range, in: price),
                  let norm = normalizePriceNumber(String(price[r])) else { continue }
            let digitsOnly = norm.filter { $0.isNumber }
            if digitsOnly.count >= 3 && compactOCRDigits.contains(digitsOnly) {
                return true
            }
        }
        return false
    }
}
