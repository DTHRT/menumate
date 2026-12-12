import Foundation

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

        enum CodingKeys: String, CodingKey {
            case slug
            case englishName = "english_name"
            case originalName = "original_name"
            case aliases
            case publicUrl = "public_url"
        }
    }

    private var loadTask: Task<Void, Never>?
    private var byKey: [String: URL] = [:]
    private var rows: [CatalogRow] = []

    private let baseURL: String
    private let anonKey: String

    init() {
        let info = Bundle.main.infoDictionary
        self.baseURL = (info?["SUPABASE_URL"] as? String) ?? "https://hzkvrnatlmacwyzegecv.supabase.co"
        self.anonKey = (info?["SUPABASE_ANON_KEY"] as? String) ?? ""
    }

    func imageURL(english: String, original: String = "", wikiTitle: String = "") async -> URL? {
        await ensureCatalogLoaded()

        let candidates = candidateKeys(english: english, original: original, wikiTitle: wikiTitle)
        for key in candidates {
            if let hit = byKey[key] {
                return hit
            }
        }

        // Token-based fallback against our own curated DB rows only (e.g. "Spicy Kimchi Stew" -> "kimchi-jjigae")
        let engTokens = Set(normalizeSlug(english).split(separator: "-").map(String.init).filter { $0.count >= 3 })
        if !engTokens.isEmpty {
            var bestURL: URL?
            var bestScore = 0
            for row in rows {
                let rowTokens = Set(row.slug.split(separator: "-").map(String.init))
                let overlap = engTokens.intersection(rowTokens).count
                if overlap >= 2 || (overlap == 1 && rowTokens.count == 1 && engTokens.contains(row.slug)) {
                    if overlap > bestScore, let url = URL(string: row.publicUrl) {
                        bestScore = overlap
                        bestURL = url
                    }
                }
            }
            if let bestURL { return bestURL }
        }

        // If missed local catalog (e.g. background generation just finished after scan), do a targeted live lookup.
        if let fresh = await lookupRemoteDish(english: english, original: original, wikiTitle: wikiTitle) {
            return fresh
        }

        return nil
    }

    private func lookupRemoteDish(english: String, original: String, wikiTitle: String) async -> URL? {
        let slug = normalizeSlug(english.isEmpty ? wikiTitle : english)
        guard !slug.isEmpty,
              let encodedSlug = slug.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "\(baseURL)/rest/v1/dish_images?select=slug,english_name,original_name,aliases,public_url&status=eq.ready&public_url=neq.&slug=eq.\(encodedSlug)&limit=1") else {
            return nil
        }
        var req = URLRequest(url: url)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if !anonKey.isEmpty {
            req.setValue(anonKey, forHTTPHeaderField: "apikey")
            req.setValue("Bearer \(anonKey)", forHTTPHeaderField: "Authorization")
        }
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            let decoded = try JSONDecoder().decode([CatalogRow].self, from: data)
            guard let row = decoded.first, let pub = URL(string: row.publicUrl) else { return nil }
            storeCatalog([row])
            return pub
        } catch {
            return nil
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
            guard let url = URL(string: "\(baseURL)/rest/v1/dish_images?select=slug,english_name,original_name,aliases,public_url&status=eq.ready&public_url=neq.&limit=500") else {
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
                await self.storeCatalog(decoded)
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

    private func storeCatalog(_ decoded: [CatalogRow]) {
        rows = decoded
        for row in decoded {
            guard let pub = URL(string: row.publicUrl) else { continue }
            let keys = [row.slug, row.englishName, row.originalName] + row.aliases
            for k in keys {
                let norm = clean(k)
                if !norm.isEmpty { byKey[norm] = pub }
                let slug = normalizeSlug(k)
                if !slug.isEmpty { byKey[slug] = pub }
            }
        }
    }

    private func clean(_ s: String) -> String {
        s.replacingOccurrences(of: #"\s*\(.*?\)"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    private func normalizeSlug(_ s: String) -> String {
        clean(s)
            .replacingOccurrences(of: #"[^a-z0-9]+"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }

    private func candidateKeys(english: String, original: String, wikiTitle: String) -> [String] {
        var out: [String] = []
        for s in [english, original, wikiTitle] {
            let c = clean(s)
            if !c.isEmpty { out.append(c) }
            let sl = normalizeSlug(s)
            if !sl.isEmpty { out.append(sl) }
        }
        return out
    }
}
