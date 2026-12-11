import Foundation

/// Mirrors `lib/wiki.ts`: returns a Wikipedia lead image only when the article describes a food/dish,
/// otherwise falls back to a Wikimedia Commons bitmap search.
actor DishImageService {
    static let shared = DishImageService()

    private var cache: [String: URL?] = [:]

    private let foodPattern = #/(?i)dish|food|soup|stew|cuisine|noodle|porridge|rice|pancake|dumpling|salad|bread|cake|dessert|drink|beverage|snack|sauce|curry|barbecue|kebab|sandwich|pasta|sushi|liquor|tea\b|coffee|wine|beer|spirit/#
    private let badFilePattern = #/(?i)ingredient|logo|map|diagram|raw|living|market|sign|menu|\.svg|\.png/#
    private let notDishPattern = #/(?i)paste|condiment|ingredient|species|genus|plant|animal|seasoning|spice\b|sauce/#

    func imageURL(english: String, original: String = "", wikiTitle: String = "") async -> URL? {
        let key = "\(english)|\(original)|\(wikiTitle)"
        if let cached = cache[key] {
            return cached
        }

        let candidates: [() async -> URL?] = [
            { await self.wikiLead(title: english) },
            { wikiTitle.isEmpty || wikiTitle == english ? nil : await self.wikiLead(title: wikiTitle) },
            { await self.commonsSearch(query: "\(english) food") },
            { original.isEmpty ? nil : await self.commonsSearch(query: original) }
        ]

        for attempt in candidates {
            if let url = await attempt() {
                cache[key] = url
                return url
            }
        }
        cache[key] = nil
        return nil
    }

    private func clean(_ s: String) -> String {
        s.replacingOccurrences(of: #"\s*\(.*?\)"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func wikiLead(title: String) async -> URL? {
        let slug = clean(title).replacingOccurrences(of: " ", with: "_")
        guard !slug.isEmpty,
              let encoded = slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://en.wikipedia.org/api/rest_v1/page/summary/\(encoded)") else {
            return nil
        }

        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            struct Summary: Decodable {
                struct Thumb: Decodable { let source: String? }
                let description: String?
                let extract: String?
                let thumbnail: Thumb?
            }
            let summary = try JSONDecoder().decode(Summary.self, from: data)
            let desc = summary.description ?? ""
            let about = "\(desc) \(String((summary.extract ?? "").prefix(200)))"
            guard about.contains(foodPattern), !desc.contains(notDishPattern),
                  let src = summary.thumbnail?.source,
                  let thumbURL = URL(string: src) else {
                return nil
            }
            return thumbURL
        } catch {
            return nil
        }
    }

    private func commonsSearch(query: String) async -> URL? {
        let cleaned = clean(query)
        guard !cleaned.isEmpty,
              let encoded = "\(cleaned) filetype:bitmap".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://commons.wikimedia.org/w/api.php?action=query&format=json&origin=*&generator=search&gsrnamespace=6&gsrlimit=6&gsrsearch=\(encoded)&prop=imageinfo&iiprop=url&iiurlwidth=400") else {
            return nil
        }

        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            struct CommonsResponse: Decodable {
                struct Query: Decodable {
                    struct Page: Decodable {
                        struct ImageInfo: Decodable { let thumburl: String? }
                        let title: String
                        let index: Int?
                        let imageinfo: [ImageInfo]?
                    }
                    let pages: [String: Page]?
                }
                let query: Query?
            }
            let decoded = try JSONDecoder().decode(CommonsResponse.self, from: data)
            let pages = (decoded.query?.pages?.values.map { $0 } ?? [])
                .sorted { ($0.index ?? 999) < ($1.index ?? 999) }
            for page in pages {
                if !page.title.contains(badFilePattern),
                   let thumb = page.imageinfo?.first?.thumburl,
                   let thumbURL = URL(string: thumb) {
                    return thumbURL
                }
            }
            return nil
        } catch {
            return nil
        }
    }
}
