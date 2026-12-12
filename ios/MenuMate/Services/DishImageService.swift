import Foundation

enum DishImageStatus: Sendable {
    case ready(URL)
    case pending
    case missing
}

/// Resolves unified studio plate-style dish photos from our Supabase `dish_images` catalog.
/// Never falls back to random Wikipedia/Wikimedia images.
actor DishImageService {
    static let shared = DishImageService()

    private struct CatalogRow: Decodable {
        let slug: String
        let englishName: String
        let originalName: String
        let aliases: [String]
        let publicUrl: String
        let status: String?

        enum CodingKeys: String, CodingKey {
            case slug
            case englishName = "english_name"
            case originalName = "original_name"
            case aliases
            case publicUrl = "public_url"
            case status
        }
    }

    private var loadTask: Task<Void, Never>?
    private var byKey: [String: URL] = [:]
    private var rowsBySlug: [String: CatalogRow] = [:]

    private let baseURL: String
    private let anonKey: String

    init() {
        let info = Bundle.main.infoDictionary
        self.baseURL = (info?["SUPABASE_URL"] as? String) ?? "https://hzkvrnatlmacwyzegecv.supabase.co"
        self.anonKey = (info?["SUPABASE_ANON_KEY"] as? String) ?? ""
    }

    func imageURL(english: String, original: String = "", wikiTitle: String = "") async -> URL? {
        if case .ready(let url) = await resolveStatus(english: english, original: original, wikiTitle: wikiTitle) {
            return url
        }
        return nil
    }

    func resolveStatus(english: String, original: String = "", wikiTitle: String = "") async -> DishImageStatus {
        await ensureCatalogLoaded()

        if let hit = matchLocalCache(english: english, original: original, wikiTitle: wikiTitle) {
            return .ready(hit)
        }

        // Targeted live lookup on cache miss — distinguishes between ready, actively generating/pending, and missing.
        return await lookupRemoteStatus(english: english, original: original, wikiTitle: wikiTitle)
    }

    private static let qualifierTokens: Set<String> = [
        "house", "housemade", "homemade", "handmade", "chef", "chefs", "signature",
        "special", "specialty", "original", "traditional", "authentic", "classic",
        "famous", "premium", "select", "selected", "aged", "fresh", "extra", "addon",
        "refill", "bonus", "set", "combo", "serving", "servings", "portion", "portions",
        "plate", "bowl", "cup", "glass", "bottle", "draft", "can", "piece", "pieces",
        "pcs", "pc", "single", "double", "triple", "half", "full", "large", "medium",
        "small", "regular", "mini", "jumbo", "king", "xl", "xxl", "style", "recipe",
        "by", "the", "of", "with", "in", "a", "an", "and", "or", "for", "our", "my",
        "korean", "hanwoo", "domestic", "us", "usa", "prime", "grade", "percent",
        "abv", "proof", "vol", "seasoned", "marinated", "la"
    ]

    private static let tokenSynonyms: [String: String] = [
        "jjigae": "stew",
        "chigae": "stew",
        "jigae": "stew",
        "ramyeon": "ramen",
        "ramyun": "ramen",
        "topokki": "tteokbokki",
        "dukbokki": "tteokbokki",
        "samgyupsal": "samgyeopsal",
        "kalbi": "galbi",
        "naengmyun": "naengmyeon",
        "donkatsu": "tonkatsu",
        "gyoza": "dumpling",
        "mandu": "dumpling",
        "dumplings": "dumpling",
        "noodle": "noodles",
        "rib": "ribs",
        "wing": "wings"
    ]

    private static let canonicalFamilies: [(pattern: String, family: String)] = [
        (#"^(?:kimchi)-(?:stew|soup)$"#, "kimchi-stew"),
        (#"^(?:doenjang|soybean-paste|fermented-soybean)-(?:stew|soup)$"#, "doenjang-stew"),
        (#"^(?:sundubu|soondubu|soft-tofu)-(?:stew|soup)$"#, "sundubu-stew"),
        (#"^(?:budae|army-base|army)-(?:stew|soup)$"#, "budae-stew"),
        (#"^(?:grilled-)?pork-belly$"#, "samgyeopsal"),
        (#"^(?:dwaeji|pork)-(?:galbi|ribs)$"#, "pork-galbi"),
        (#"^(?:so|beef)-(?:short-)?(?:galbi|ribs)$"#, "beef-galbi"),
        (#"^cold-(?:buckwheat-)?noodles$"#, "naengmyeon"),
        (#"^spicy-cold-(?:buckwheat-)?noodles$"#, "bibim-naengmyeon"),
        (#"^(?:steamed|white|plain)-rice$"#, "steamed-rice"),
        (#"^(?:scorched|crispy)-rice$"#, "nurungji")
    ]

    private static let dishTypeHeads: Set<String> = [
        "stew", "soup", "noodles", "ramen", "rice", "pancake", "salad",
        "dumpling", "galbi", "ribs", "belly", "samgyeopsal", "bulgogi",
        "bibimbap", "tteokbokki", "tonkatsu", "curry", "pasta", "pizza",
        "burger", "steak", "taco", "sushi", "sashimi", "cake", "tiramisu",
        "beer", "soju", "wine", "makgeolli", "tea", "coffee", "espresso", "soda", "water"
    ]

    private func matchLocalCache(english: String, original: String, wikiTitle: String) -> URL? {
        let candidates = candidateKeys(english: english, original: original, wikiTitle: wikiTitle)
        for key in candidates {
            if let hit = byKey[key] {
                return hit
            }
        }

        // Canonical variant-family fallback against our own curated DB rows only
        let queryTokens = canonicalCoreTokens(english.isEmpty ? wikiTitle : english)
        if !queryTokens.isEmpty {
            var bestURL: URL?
            var bestScore: Double = 0
            for row in rowsBySlug.values {
                guard !row.publicUrl.isEmpty else { continue }
                let rowTokens = canonicalCoreTokens(row.englishName.isEmpty ? row.slug : row.englishName)
                guard isCompatibleDishFamily(queryTokens, rowTokens) else { continue }
                let overlap = Double(queryTokens.intersection(rowTokens).count)
                let union = Double(queryTokens.union(rowTokens).count)
                let score = union > 0 ? overlap / union : 0
                if score > bestScore, let url = URL(string: row.publicUrl) {
                    bestScore = score
                    bestURL = url
                }
            }
            if let bestURL { return bestURL }
        }
        return nil
    }

    private func lookupRemoteStatus(english: String, original: String, wikiTitle: String) async -> DishImageStatus {
        let base = english.isEmpty ? wikiTitle : english
        let rawSlug = normalizeSlug(base)
        let canonSlug = canonicalSlug(base)
        let lookupSlugs = Array(Set([rawSlug, canonSlug].filter { !$0.isEmpty }))
        guard !lookupSlugs.isEmpty else { return .missing }
        let inList = lookupSlugs.joined(separator: ",")
        guard let encodedList = inList.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "\(baseURL)/rest/v1/dish_images?select=slug,english_name,original_name,aliases,public_url,status&slug=in.(\(encodedList))&limit=2") else {
            return .missing
        }
        var req = URLRequest(url: url)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.cachePolicy = .reloadIgnoringLocalCacheData
        if !anonKey.isEmpty {
            req.setValue(anonKey, forHTTPHeaderField: "apikey")
            req.setValue("Bearer \(anonKey)", forHTTPHeaderField: "Authorization")
        }
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return .missing }
            let decoded = try JSONDecoder().decode([CatalogRow].self, from: data)
            if let readyRow = decoded.first(where: { $0.status == "ready" && !$0.publicUrl.isEmpty }),
               let pub = URL(string: readyRow.publicUrl) {
                mergeCatalog([readyRow])
                return .ready(pub)
            }
            if decoded.contains(where: { $0.status == "pending" || $0.status == "generating" }) {
                return .pending
            }
            return .missing
        } catch {
            return .missing
        }
    }

    private func ensureCatalogLoaded() async {
        if let existing = loadTask {
            await existing.value
            return
        }
        let baseURL = self.baseURL
        let anonKey = self.anonKey
        let task = Task<Void, Never> {
            guard let url = URL(string: "\(baseURL)/rest/v1/dish_images?select=slug,english_name,original_name,aliases,public_url,status&status=eq.ready&public_url=neq.&limit=500") else {
                return
            }
            var req = URLRequest(url: url)
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            if !anonKey.isEmpty {
                req.setValue(anonKey, forHTTPHeaderField: "apikey")
                req.setValue("Bearer \(anonKey)", forHTTPHeaderField: "Authorization")
            }
            do {
                let (data, response) = try await URLSession.shared.data(for: req)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                    await self.resetLoadTask()
                    return
                }
                let decoded = try JSONDecoder().decode([CatalogRow].self, from: data)
                await self.mergeCatalog(decoded)
            } catch {
                await self.resetLoadTask()
            }
        }
        loadTask = task
        await task.value
    }

    private func resetLoadTask() {
        loadTask = nil
    }

    private func mergeCatalog(_ decoded: [CatalogRow]) {
        for row in decoded {
            guard !row.publicUrl.isEmpty, let pub = URL(string: row.publicUrl) else { continue }
            rowsBySlug[row.slug] = row
            let keys = [row.slug, row.englishName, row.originalName] + row.aliases
            for k in keys {
                let norm = clean(k)
                if !norm.isEmpty { byKey[norm] = pub }
                let origClean = cleanOriginalName(k)
                if !origClean.isEmpty { byKey[origClean] = pub }
                let slug = normalizeSlug(k)
                if !slug.isEmpty { byKey[slug] = pub }
                let canon = canonicalSlug(k)
                if !canon.isEmpty { byKey[canon] = pub }
            }
        }
    }

    private func clean(_ s: String) -> String {
        s.replacingOccurrences(of: #"\s*\(.*?\)"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    private func cleanOriginalName(_ s: String) -> String {
        s.replacingOccurrences(of: #"\s*\(.*?\)"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\d+(?:\.\d+)?\s*(?:kg|g|ml|l|인분|잔|병|도|%)"#, with: " ", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"(?:^|\s)(?:특선|원조|전통|수제|명품|최상급|선별|숙성|국내산|미국산|한우|한돈|고기추가|추가|곱배기)(?=\s|$)"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    private func normalizeSlug(_ s: String) -> String {
        clean(s)
            .replacingOccurrences(of: #"[^a-z0-9]+"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }

    private func canonicalSlug(_ s: String) -> String {
        guard !s.isEmpty else { return "" }
        let cleaned = s
            .replacingOccurrences(of: #"\s*\(.*?\)"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\b[a-zA-Z]+(?:'s|’s)\b"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\b\d+(?:\.\d+)?\s*(?:kg|g|mg|ml|l|oz|lb|lbs|cm|pcs|pc|ea|%)\b"#, with: " ", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\b\d+\s*[-~]\s*\d+\b"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\b\d+\b"#, with: " ", options: .regularExpression)
            .lowercased()

        let rawTokens = cleaned.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        var filtered: [String] = []
        for tok in rawTokens {
            let mapped = Self.tokenSynonyms[tok] ?? tok
            if Self.qualifierTokens.contains(mapped) { continue }
            if filtered.last != mapped { filtered.append(mapped) }
        }
        let joined = filtered.joined(separator: "-")
        guard !joined.isEmpty else { return normalizeSlug(s) }

        for entry in Self.canonicalFamilies {
            if joined.range(of: entry.pattern, options: .regularExpression) != nil {
                return entry.family
            }
        }
        return joined
    }

    private func canonicalCoreTokens(_ s: String) -> Set<String> {
        Set(canonicalSlug(s).split(separator: "-").map(String.init).filter { $0.count >= 2 })
    }

    private func isCompatibleDishFamily(_ a: Set<String>, _ b: Set<String>) -> Bool {
        guard !a.isEmpty, !b.isEmpty else { return false }
        let overlap = a.intersection(b).count
        guard overlap > 0 else { return false }

        let headsA = a.intersection(Self.dishTypeHeads)
        let headsB = b.intersection(Self.dishTypeHeads)
        if !headsA.isEmpty && !headsB.isEmpty && headsA.isDisjoint(with: headsB) {
            return false
        }

        let smaller = min(a.count, b.count)
        let union = a.union(b).count
        if smaller >= 2 && overlap == smaller { return true }
        if smaller == 1 && overlap == 1 && (!headsA.isEmpty || !headsB.isEmpty) { return true }
        return overlap >= 2 && (Double(overlap) / Double(union)) >= 0.66
    }

    private func candidateKeys(english: String, original: String, wikiTitle: String) -> [String] {
        var out: [String] = []
        for s in [english, original, wikiTitle] {
            let c = clean(s)
            if !c.isEmpty { out.append(c) }
            let origClean = cleanOriginalName(s)
            if !origClean.isEmpty { out.append(origClean) }
            let sl = normalizeSlug(s)
            if !sl.isEmpty { out.append(sl) }
            let canon = canonicalSlug(s)
            if !canon.isEmpty { out.append(canon) }
        }
        return out
    }
}
