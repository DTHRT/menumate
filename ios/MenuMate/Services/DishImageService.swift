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

    private func matchLocalCache(english: String, original: String, wikiTitle: String) -> URL? {
        let candidates = candidateKeys(english: english, original: original, wikiTitle: wikiTitle)
        for key in candidates {
            if let hit = byKey[key] {
                return hit
            }
        }

        // Token-based fallback against our own curated DB rows only
        let engTokens = Set(normalizeSlug(english).split(separator: "-").map(String.init).filter { $0.count >= 3 })
        if !engTokens.isEmpty {
            var bestURL: URL?
            var bestScore = 0
            for row in rowsBySlug.values {
                guard !row.publicUrl.isEmpty else { continue }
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
        return nil
    }

    private func lookupRemoteStatus(english: String, original: String, wikiTitle: String) async -> DishImageStatus {
        let slug = normalizeSlug(english.isEmpty ? wikiTitle : english)
        guard !slug.isEmpty,
              let encodedSlug = slug.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "\(baseURL)/rest/v1/dish_images?select=slug,english_name,original_name,aliases,public_url,status&slug=eq.\(encodedSlug)&limit=1") else {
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
            guard let row = decoded.first else { return .missing }
            if row.status == "ready", !row.publicUrl.isEmpty, let pub = URL(string: row.publicUrl) {
                mergeCatalog([row])
                return .ready(pub)
            }
            if row.status == "pending" || row.status == "generating" {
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
