import UIKit
import Vision

struct PreparedMenuPhoto: Sendable {
    let jpegData: Data
    let ocrLines: [String]
    let appliedRotationDegrees: Int
}

struct MenuGroundingOutcome: Sendable {
    let result: ScanResult
    let removedDishes: Int
    let clearedPrices: Int
    let unreliable: Bool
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
    /// rotates them upright, extracts OCR lines for grounding, and encodes JPEG.
    static func prepareMenuPhoto(from image: UIImage, maxDimension: CGFloat = 1600, quality: CGFloat = 0.85) -> PreparedMenuPhoto? {
        let uprightBase = normalizedUpImage(image, maxDimension: maxDimension)
        let analysis = analyzeTextAndOrientation(for: uprightBase)
        let finalImage = analysis.fixDegreesCW == 0
            ? uprightBase
            : rotateClockwise(uprightBase, degrees: analysis.fixDegreesCW)
        guard let jpeg = finalImage.jpegData(compressionQuality: quality) else { return nil }
        return PreparedMenuPhoto(
            jpegData: jpeg,
            ocrLines: analysis.ocrLines,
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
        let ocrLines: [String]
    }

    /// Runs a single `.accurate` Vision OCR pass and inspects each text quad's reading vector
    /// (`topRight - topLeft`, in Vision's bottom-left coordinate space) to determine the exact
    /// clockwise rotation (0°, 90°, 180°, or 270°) needed to make the menu photo upright.
    private static func analyzeTextAndOrientation(for image: UIImage) -> TextOrientationAnalysis {
        guard let cgImage = image.cgImage else {
            return TextOrientationAnalysis(fixDegreesCW: 0, ocrLines: [])
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return TextOrientationAnalysis(fixDegreesCW: 0, ocrLines: [])
        }
        guard let results = request.results, !results.isEmpty else {
            return TextOrientationAnalysis(fixDegreesCW: 0, ocrLines: [])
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

        // Order OCR lines in upright reading order (top-to-bottom, left-to-right).
        let sorted = results.sorted { lhs, rhs in
            let p1 = uprightPoint(lhs.boundingBox, fixDegreesCW: chosenDegrees)
            let p2 = uprightPoint(rhs.boundingBox, fixDegreesCW: chosenDegrees)
            if abs(p1.y - p2.y) > 0.015 {
                return p1.y > p2.y
            }
            return p1.x < p2.x
        }

        var lines: [String] = []
        var seen = Set<String>()
        for obs in sorted {
            guard let top = obs.topCandidates(1).first, top.confidence >= 0.25 else { continue }
            let cleaned = top.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty else { continue }
            if seen.insert(cleaned).inserted {
                lines.append(cleaned)
                if lines.count >= 250 { break }
            }
        }
        return TextOrientationAnalysis(fixDegreesCW: chosenDegrees, ocrLines: lines)
    }

    /// Maps a Vision bounding-box center into upright Vision coordinates (origin bottom-left).
    private static func uprightPoint(_ box: CGRect, fixDegreesCW: Int) -> CGPoint {
        let x = box.midX
        let y = box.midY
        switch fixDegreesCW {
        case 90:  return CGPoint(x: y, y: 1.0 - x)
        case 180: return CGPoint(x: 1.0 - x, y: 1.0 - y)
        case 270: return CGPoint(x: 1.0 - y, y: x)
        default:  return CGPoint(x: x, y: y)
        }
    }
}

// MARK: - Deterministic OCR Grounding Verifier

enum MenuGroundingVerifier {
    /// Verifies dishes and prices returned by the AI against the on-device OCR text of the upright photo.
    /// Drops ungrounded/hallucinated dishes, clears ungrounded prices, re-indexes top_picks, and flags
    /// unreliable scans so the UI asks the user to retake the photo instead of showing fabricated items.
    static func verify(result: ScanResult, ocrLines: [String]) -> MenuGroundingOutcome {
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
            return MenuGroundingOutcome(result: empty, removedDishes: result.dishes.count, clearedPrices: 0, unreliable: true)
        }

        let normalizedLines = ocrLines
            .map { normalizeText($0) }
            .filter { !$0.isEmpty }
        let fullNormalizedOCR = normalizedLines.joined(separator: " ")
        let compactOCR = fullNormalizedOCR.replacingOccurrences(of: " ", with: "")

        // Only enforce strict OCR filtering when Vision extracted substantial text from the photo.
        guard normalizedLines.count >= 3 && compactOCR.count >= 24 else {
            return MenuGroundingOutcome(result: result, removedDishes: 0, clearedPrices: 0, unreliable: result.dishes.isEmpty)
        }

        let ocrPrices = extractNormalizedPriceTokens(from: ocrLines)
        let compactOCRDigits = ocrLines.joined(separator: " ").filter { $0.isNumber }

        var groundedDishes: [Dish] = []
        var oldToNewIndex: [Int: Int] = [:]
        var removedDishes = 0
        var clearedPrices = 0

        for (oldIdx, dish) in result.dishes.enumerated() {
            guard isDishGrounded(dish: dish, fullNormalizedOCR: fullNormalizedOCR, compactOCR: compactOCR, normalizedLines: normalizedLines) else {
                removedDishes += 1
                continue
            }

            var verifiedPrice = dish.price
            if !dish.price.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               ocrPrices.count >= 2,
               !isPriceGrounded(dish.price, ocrPrices: ocrPrices, compactOCRDigits: compactOCRDigits) {
                verifiedPrice = ""
                clearedPrices += 1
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
        let tooManyHallucinations = originalCount >= 4 && (removedDishes * 100 >= originalCount * 60)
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
            unreliable: unreliable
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

    private static func isDishGrounded(
        dish: Dish,
        fullNormalizedOCR: String,
        compactOCR: String,
        normalizedLines: [String]
    ) -> Bool {
        let candidates = [dish.originalName, dish.englishName]
            .map { normalizeText($0) }
            .filter { !$0.isEmpty }

        for candidate in candidates {
            let compact = candidate.replacingOccurrences(of: " ", with: "")
            guard compact.count >= 2 else { continue }

            // 1. Direct substring match in normalized OCR text
            if compactOCR.contains(compact) || fullNormalizedOCR.contains(candidate) {
                return true
            }

            // 2. Token-level match (for multi-word names where words may sit on adjacent lines)
            let tokens = candidate.split(separator: " ").map(String.init).filter { $0.count >= 2 }
            if tokens.count >= 2 {
                let matchedTokens = tokens.filter { compactOCR.contains($0) }.count
                if matchedTokens * 2 >= tokens.count {
                    return true
                }
            }

            // 3. Fuzzy character/bigram match against individual OCR lines (tolerates 1-char OCR typos like 돈가스/돈까스)
            if compact.count >= 3 {
                let targetChars = Array(compact)
                for line in normalizedLines {
                    let compactLine = line.replacingOccurrences(of: " ", with: "")
                    guard compactLine.count >= 2 else { continue }
                    let lineSet = Set(compactLine)
                    let overlap = targetChars.filter { lineSet.contains($0) }.count
                    if Double(overlap) / Double(targetChars.count) >= 0.72 && abs(compactLine.count - compact.count) <= max(3, compact.count / 2) {
                        return true
                    }
                }
            }
        }
        return false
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
        // Keep decimal form when there is a trailing 1-2 digit decimal part (e.g. "12.50")
        if let dotIdx = raw.lastIndex(of: "."), raw.distance(from: dotIdx, to: raw.endIndex) <= 3 {
            let cleaned = raw.replacingOccurrences(of: ",", with: "")
            return cleaned
        }
        return digitsOnly
    }

    private static func isPriceGrounded(_ price: String, ocrPrices: Set<String>, compactOCRDigits: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: #"\d+(?:[.,]\d+)*"#) else { return true }
        let ns = NSRange(price.startIndex..., in: price)
        let matches = regex.matches(in: price, range: ns)
        guard !matches.isEmpty else { return true }

        for match in matches {
            guard let r = Range(match.range, in: price),
                  let norm = normalizePriceNumber(String(price[r])) else { continue }
            if ocrPrices.contains(norm) {
                return true
            }
            let digitsOnly = norm.filter { $0.isNumber }
            if digitsOnly.count >= 3 && compactOCRDigits.contains(digitsOnly) {
                return true
            }
        }
        return false
    }
}
