import Foundation

// MARK: - Auth Models

struct SupabaseUser: Codable, Equatable {
    let id: String
    let email: String?
    let isAnonymous: Bool?

    enum CodingKeys: String, CodingKey {
        case id
        case email
        case isAnonymous = "is_anonymous"
    }

    var isGuest: Bool {
        isAnonymous == true || (email == nil || email?.isEmpty == true)
    }
}

struct SupabaseSession: Codable, Equatable {
    let accessToken: String
    let refreshToken: String
    let expiresAt: TimeInterval?
    let user: SupabaseUser

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresAt = "expires_at"
        case user
    }

    var isExpired: Bool {
        guard let expiresAt else { return false }
        return Date().timeIntervalSince1970 >= (expiresAt - 60)
    }
}

// MARK: - Domain Models

struct Profile: Codable, Equatable {
    var id: String
    var spice: Int
    var allergies: [String]
    var diet: String
    var favorites: [String]
    var dislikes: [String]
    var notes: String?

    init(
        id: String,
        spice: Int = 1,
        allergies: [String] = [],
        diet: String = "none",
        favorites: [String] = [],
        dislikes: [String] = [],
        notes: String? = ""
    ) {
        self.id = id
        self.spice = spice
        self.allergies = allergies
        self.diet = diet
        self.favorites = favorites
        self.dislikes = dislikes
        self.notes = notes
    }
}

enum MenuCategory: String, CaseIterable, Codable, Equatable, Hashable, Identifiable {
    case all
    case mains
    case addons
    case appetizers
    case soups
    case sides
    case sets
    case desserts
    case drinks
    case alcohol
    case other

    var id: String { rawValue }

    @MainActor
    var label: String {
        switch self {
        case .all: return L10n.t("All", ru: "Всё", ko: "전체")
        case .mains: return L10n.t("Mains", ru: "Основное", ko: "메인")
        case .addons: return L10n.t("Add-ons", ru: "Допы", ko: "추가")
        case .appetizers: return L10n.t("Starters", ru: "Закуски", ko: "에피타이저")
        case .soups: return L10n.t("Soups", ru: "Супы", ko: "국·찌개")
        case .sides: return L10n.t("Sides", ru: "Гарниры", ko: "사이드")
        case .sets: return L10n.t("Sets", ru: "Сеты", ko: "세트")
        case .desserts: return L10n.t("Desserts", ru: "Десерты", ko: "디저트")
        case .drinks: return L10n.t("Drinks", ru: "Напитки", ko: "음료")
        case .alcohol: return L10n.t("Alcohol", ru: "Алкоголь", ko: "주류")
        case .other: return L10n.t("Other", ru: "Другое", ko: "기타")
        }
    }

    var icon: String {
        switch self {
        case .all: return "square.grid.2x2"
        case .mains: return "flame.fill"
        case .addons: return "plus.circle.fill"
        case .appetizers: return "fork.knife"
        case .soups: return "takeoutbag.and.cup.and.straw"
        case .sides: return "leaf.fill"
        case .sets: return "rectangle.stack.fill"
        case .desserts: return "birthday.cake.fill"
        case .drinks: return "cup.and.saucer.fill"
        case .alcohol: return "wineglass.fill"
        case .other: return "ellipsis.circle"
        }
    }

    static func from(raw: String?) -> MenuCategory? {
        guard let key = raw?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else {
            return nil
        }
        switch key {
        case "mains", "main", "entrees", "entree", "meat", "bbq", "grill": return .mains
        case "addons", "add-ons", "addon", "extra", "extras", "toppings": return .addons
        case "appetizers", "appetizer", "starters", "starter", "snacks", "snack": return .appetizers
        case "soups", "soup", "stews", "stew", "hotpot": return .soups
        case "sides", "side", "side_dishes", "noodles", "rice": return .sides
        case "sets", "set", "combos", "combo": return .sets
        case "desserts", "dessert", "sweets", "sweet": return .desserts
        case "drinks", "drink", "beverages", "beverage", "soft_drinks": return .drinks
        case "alcohol", "alcoholic", "liquor", "beer", "soju", "wine", "spirits": return .alcohol
        case "other": return .other
        default: return nil
        }
    }
}

struct Dish: Codable, Equatable, Hashable {
    let originalName: String
    /// Canonical English name used for image catalog lookups and backend compatibility.
    let englishName: String
    /// Optional localized display name in the user's UI language (when provided by backend).
    let localizedName: String?
    let description: String
    let spice: Int
    let price: String
    let allergens: [String]?
    let contains: [String]?
    let kcal: Int?
    let category: String?
    let portion: String?

    /// User-facing dish name: prefers `localizedName` when present, falling back to `englishName`
    /// for older scans and English UI while keeping `englishName` separate for image lookup.
    var displayName: String {
        if let loc = localizedName?.trimmingCharacters(in: .whitespacesAndNewlines), !loc.isEmpty {
            return loc
        }
        return englishName.isEmpty ? originalName : englishName
    }

    enum CodingKeys: String, CodingKey {
        case originalName = "original_name"
        case englishName = "english_name"
        case localizedName = "localized_name"
        case description
        case spice
        case price
        case allergens
        case contains
        case kcal
        case category
        case portion
    }

    private enum AlternateKeys: String, CodingKey {
        case displayName = "display_name"
        case translatedName = "translated_name"
    }

    init(
        originalName: String,
        englishName: String,
        localizedName: String? = nil,
        description: String,
        spice: Int = 0,
        price: String = "",
        allergens: [String]? = nil,
        contains: [String]? = nil,
        kcal: Int? = nil,
        category: String? = nil,
        portion: String? = nil
    ) {
        self.originalName = originalName
        self.englishName = englishName
        self.localizedName = localizedName
        self.description = description
        self.spice = spice
        self.price = price
        self.allergens = allergens
        self.contains = contains
        self.kcal = kcal
        self.category = category
        self.portion = portion
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let alt = try decoder.container(keyedBy: AlternateKeys.self)
        originalName = (try? c.decode(String.self, forKey: .originalName)) ?? ""
        englishName = (try? c.decode(String.self, forKey: .englishName)) ?? ""
        localizedName = (try? c.decode(String.self, forKey: .localizedName))
            ?? (try? alt.decode(String.self, forKey: .displayName))
            ?? (try? alt.decode(String.self, forKey: .translatedName))
        description = (try? c.decode(String.self, forKey: .description)) ?? ""
        spice = (try? c.decode(Int.self, forKey: .spice)) ?? 0
        price = (try? c.decode(String.self, forKey: .price)) ?? ""
        allergens = try? c.decode([String].self, forKey: .allergens)
        contains = try? c.decode([String].self, forKey: .contains)
        category = try? c.decode(String.self, forKey: .category)
        portion = try? c.decode(String.self, forKey: .portion)
        if let k = try? c.decode(Int.self, forKey: .kcal) {
            kcal = k
        } else if let kd = try? c.decode(Double.self, forKey: .kcal) {
            kcal = Int(kd.rounded())
        } else {
            kcal = nil
        }
    }

    private static func matchesKeyword(_ key: String, in text: String) -> Bool {
        if key.allSatisfy({ $0.isASCII }) {
            let escaped = NSRegularExpression.escapedPattern(for: key)
            return text.range(of: "\\b\(escaped)\\b", options: [.regularExpression, .caseInsensitive]) != nil
        }
        return text.contains(key)
    }

    /// Resolves the dish's display category — uses explicit backend `category` when present,
    /// and cleanly classifies legacy saved scans by word-boundary keywords.
    var resolvedCategory: MenuCategory {
        if let explicit = MenuCategory.from(raw: category) {
            return explicit
        }
        let hay = "\(originalName) \(englishName) \(description)".lowercased()
        let alcoholKeys = ["soju", "beer", "makgeolli", "cheongha", "hwayo", "jinro", "wine", "whiskey", "sake", "highball", "draft beer", "cocktail", "소주", "맥주", "막걸리", "청하", "화요", "생맥주", "주류"]
        if alcoholKeys.contains(where: { Self.matchesKeyword($0, in: hay) }) { return .alcohol }

        let drinkKeys = ["cola", "coke", "sprite", "cider", "tonic", "tonic water", "juice", "tea", "iced tea", "green tea", "coffee", "lemonade", "water", "soda", "soft drink", "음료", "콜라", "사이다", "토닉"]
        if drinkKeys.contains(where: { Self.matchesKeyword($0, in: hay) }) { return .drinks }

        let soupKeys = ["stew", "soup", "jjigae", "tang", "guk", "ramen", "찌개", "탕", "국", "라면"]
        if soupKeys.contains(where: { Self.matchesKeyword($0, in: hay) }) { return .soups }

        let dessertKeys = ["dessert", "ice cream", "bingsu", "cake", "pudding", "gelato", "tiramisu", "빙수", "디저트"]
        if dessertKeys.contains(where: { Self.matchesKeyword($0, in: hay) }) { return .desserts }

        let sideKeys = ["steamed rice", "fried rice", "gimbap", "kimbap", "noodle", "noodles", "naengmyeon", "nurungji", "pancake", "pajeon", "tteokbokki", "japchae", "공기밥", "냉면", "국수", "누룽지", "김밥", "떡볶이", "파전", "잡채"]
        if sideKeys.contains(where: { Self.matchesKeyword($0, in: hay) }) { return .sides }

        return .mains
    }

    /// Parses numeric price for order subtotal estimation while preserving decimals
    /// (e.g. "9,000원" -> 9000.0, "$12.50" -> 12.5, "12,50€" -> 12.5).
    /// Returns nil when missing, zero, or ambiguous (e.g. a price range like "10,000~15,000").
    var numericPrice: Double? {
        let trimmed = price.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let regex = try? NSRegularExpression(pattern: #"\d+(?:[.,]\d+)*"#) else { return nil }
        let nsRange = NSRange(trimmed.startIndex..., in: trimmed)
        let matches = regex.matches(in: trimmed, range: nsRange)
        // Reject ambiguous multi-number price strings (e.g. "10,000~15,000" or "700g 29,400")
        guard matches.count == 1, let r = Range(matches[0].range, in: trimmed) else { return nil }
        var token = String(trimmed[r])

        let dotCount = token.filter { $0 == "." }.count
        let commaCount = token.filter { $0 == "," }.count
        if dotCount > 0 && commaCount > 0 {
            // Whichever separator appears last is the decimal separator.
            if let lastDot = token.lastIndex(of: "."), let lastComma = token.lastIndex(of: ",") {
                if lastDot > lastComma {
                    token = token.replacingOccurrences(of: ",", with: "")
                } else {
                    token = token.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
                }
            }
        } else if commaCount == 1 {
            let parts = token.split(separator: ",", omittingEmptySubsequences: false)
            if parts.count == 2 && parts[1].count <= 2 {
                // European decimal (e.g. "12,50")
                token = "\(parts[0]).\(parts[1])"
            } else {
                // Thousands separator (e.g. "9,000")
                token = token.replacingOccurrences(of: ",", with: "")
            }
        } else if commaCount > 1 {
            token = token.replacingOccurrences(of: ",", with: "")
        } else if dotCount > 1 {
            token = token.replacingOccurrences(of: ".", with: "")
        }

        guard let val = Double(token), val > 0 else { return nil }
        return val
    }

    func matchingAllergens(for userAllergies: [String]) -> [String] {
        guard !userAllergies.isEmpty else { return [] }
        let userSet = Set(userAllergies.map { $0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) })
        return (allergens ?? []).filter { a in
            let low = a.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            return userSet.contains { ua in low == ua || low.contains(ua) || ua.contains(low) }
        }
    }

    @MainActor func dietViolation(for diet: String?) -> String? {
        guard let rawDiet = diet?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines),
              !rawDiet.isEmpty, rawDiet != "none" else { return nil }
        let tags = Set((contains ?? []).map { $0.lowercased() })
        let allg = Set((allergens ?? []).map { $0.lowercased() })
        let hasMeat = tags.contains("meat") || tags.contains("pork") || tags.contains("beef") || tags.contains("chicken")
        let hasSeafood = tags.contains("seafood") || allg.contains("shellfish") || allg.contains("fish")
        let hasDairyOrEgg = tags.contains("dairy") || tags.contains("egg") || allg.contains("dairy") || allg.contains("eggs")

        if rawDiet.contains("vegan") && (hasMeat || hasSeafood || hasDairyOrEgg) {
            return L10n.t("Not vegan", ru: "Не веганское", ko: "비건 아님")
        }
        if (rawDiet.contains("vegetarian") || rawDiet.contains("veggie")) && (hasMeat || hasSeafood) {
            return L10n.t("Not vegetarian", ru: "Не вегетарианское", ko: "채식 아님")
        }
        if rawDiet.contains("pescatarian") && hasMeat {
            return L10n.t("Not pescatarian", ru: "Не пескетарианское", ko: "페스코 아님")
        }
        if (rawDiet.contains("halal") || rawDiet.contains("no pork") || rawDiet.contains("kosher")) && tags.contains("pork") {
            return L10n.t("Contains pork", ru: "Содержит свинину", ko: "돼지고기 포함")
        }
        if rawDiet.contains("no beef") && tags.contains("beef") {
            return L10n.t("Contains beef", ru: "Содержит говядину", ko: "소고기 포함")
        }
        return nil
    }

    /// Original menu dish name including its printed portion/size if not already embedded in `originalName`.
    var serverOrderTitle: String {
        let trimmedPortion = (portion ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPortion.isEmpty else { return originalName }
        if originalName.localizedCaseInsensitiveContains(trimmedPortion) {
            return originalName
        }
        return "\(originalName) (\(trimmedPortion))"
    }

    /// Display name including portion/size if not already embedded in `displayName`.
    @MainActor
    var displayTitleWithPortion: String {
        let trimmedPortion = (portion ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPortion.isEmpty else { return displayName }
        if displayName.localizedCaseInsensitiveContains(trimmedPortion) {
            return displayName
        }
        return "\(displayName) (\(trimmedPortion))"
    }

    /// Parses multi-size price strings such as "Single 14,900 / Double 24,900",
    /// "S 8,000 / M 10,000 / L 12,000", or "Regular 9,000 / Large 13,000".
    var portionOptions: [PortionOption] {
        PortionOption.parse(price: price, baseKcal: kcal)
    }

    @MainActor
    func applyingPortion(_ option: PortionOption, language: String?) -> Dish {
        let localTag = option.localLabel(for: language)
        let newOriginal = localTag.isEmpty ? originalName : "\(originalName) (\(localTag))"
        let newEnglish = "\(englishName) (\(option.label))"
        let newLocalized: String? = {
            guard let loc = localizedName?.trimmingCharacters(in: .whitespacesAndNewlines), !loc.isEmpty else { return nil }
            return "\(loc) (\(option.displayLabel))"
        }()
        return Dish(
            originalName: newOriginal,
            englishName: newEnglish,
            localizedName: newLocalized,
            description: description,
            spice: spice,
            price: option.price.isEmpty ? price : option.price,
            allergens: allergens,
            contains: contains,
            kcal: option.kcal ?? kcal,
            category: category,
            portion: localTag.isEmpty ? (option.menuLabel.isEmpty ? option.label : option.menuLabel) : localTag
        )
    }
}

// MARK: - Portion / Size Options & Preference Memory

struct PortionOption: Identifiable, Equatable, Hashable {
    let id: String
    let canonicalKey: String
    let label: String
    /// The size exactly as the menu writes it (e.g. "곱빼기").
    let menuLabel: String
    let price: String
    let kcal: Int?
    let kcalDelta: Int?

    /// Size name in the app language.
    @MainActor
    var displayLabel: String {
        switch canonicalKey {
        case "single": return L10n.t("Single", ru: "Одинарная", ko: "싱글")
        case "double": return L10n.t("Double", ru: "Двойная", ko: "더블")
        case "triple": return L10n.t("Triple", ru: "Тройная", ko: "트리플")
        case "small": return L10n.t("Small", ru: "Маленькая", ko: "소")
        case "medium": return L10n.t("Medium", ru: "Средняя", ko: "중")
        case "regular": return L10n.t("Regular", ru: "Обычная", ko: "보통")
        case "large": return L10n.t("Large", ru: "Большая", ko: "대")
        case "xl": return L10n.t("XL", ru: "Очень большая", ko: "특대")
        case "half": return L10n.t("Half", ru: "Половина", ko: "반")
        case "full": return L10n.t("Full", ru: "Целая", ko: "한 마리")
        default: return label
        }
    }

    func localLabel(for language: String?) -> String {
        // A size the menu itself writes in its own script is what the server recognises.
        if menuLabel.unicodeScalars.contains(where: { !$0.isASCII }) {
            return menuLabel
        }
        let lang = (language ?? "").lowercased()
        if lang.contains("korean") {
            switch canonicalKey {
            case "single": return "싱글"
            case "double": return "더블"
            case "triple": return "트리플"
            case "small": return "소"
            case "medium": return "중"
            case "large": return "대"
            case "regular": return "보통"
            case "half": return "하프"
            case "full": return "풀"
            default: return label
            }
        } else if lang.contains("japanese") {
            switch canonicalKey {
            case "single": return "シングル"
            case "double": return "ダブル"
            case "small": return "小"
            case "medium": return "中"
            case "large": return "大"
            case "regular": return "並"
            default: return label
            }
        } else if lang.contains("chinese") {
            switch canonicalKey {
            case "single": return "单人份"
            case "double": return "双人份"
            case "small": return "小份"
            case "medium": return "中份"
            case "large": return "大份"
            case "regular": return "标准份"
            default: return label
            }
        }
        return label
    }

    static func parse(price: String, baseKcal: Int?) -> [PortionOption] {
        let trimmed = price.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let rawParts = trimmed
            .components(separatedBy: CharacterSet(charactersIn: "/|"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard rawParts.count >= 2 else { return [] }

        struct RawOpt {
            let key: String
            let label: String
            let menuLabel: String
            let price: String
            let multiplier: Double
        }

        var parsed: [RawOpt] = []
        for part in rawParts {
            guard let match = part.range(of: #"^([^\d₩$€¥£]+?)[\s:\-–]*([\d,\.]+\s*[₩$€¥£원]?)?$"#, options: .regularExpression) else {
                continue
            }
            let full = String(part[match]).trimmingCharacters(in: .whitespacesAndNewlines)
            let tokens = full.split(maxSplits: 1, whereSeparator: { $0.isWhitespace || $0 == ":" })
            guard let firstTok = tokens.first else { continue }
            let rawLabel = String(firstTok).trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespaces))
            let rawPrice = tokens.count > 1 ? String(tokens[1]).trimmingCharacters(in: .whitespacesAndNewlines) : ""
            guard !rawLabel.isEmpty else { continue }

            let (key, display, mult) = normalizeSize(rawLabel)
            guard !key.isEmpty else { continue }
            parsed.append(RawOpt(key: key, label: display, menuLabel: rawLabel, price: rawPrice, multiplier: mult))
        }

        guard parsed.count >= 2 else { return [] }

        let baseMult = parsed[0].multiplier
        let baseCal: Int? = baseKcal

        return parsed.enumerated().map { idx, opt in
            let estKcal: Int?
            let delta: Int?
            if let baseCal {
                let ratio = baseMult > 0 ? (opt.multiplier / baseMult) : 1.0
                let rawCal = Int((Double(baseCal) * ratio / 10.0).rounded() * 10.0)
                estKcal = rawCal
                delta = idx == 0 ? 0 : (rawCal - baseCal)
            } else {
                estKcal = nil
                delta = nil
            }
            return PortionOption(
                id: "\(opt.key)-\(idx)",
                canonicalKey: opt.key,
                label: opt.label,
                menuLabel: opt.menuLabel,
                price: opt.price,
                kcal: estKcal,
                kcalDelta: delta
            )
        }
    }

    private static func normalizeSize(_ raw: String) -> (String, String, Double) {
        let lower = raw.lowercased()
        switch lower {
        case "single", "1인", "1인분", "싱글":
            return ("single", "Single", 1.0)
        case "double", "2인", "2인분", "더블":
            return ("double", "Double", 1.8)
        case "triple", "3인", "3인분", "트리플":
            return ("triple", "Triple", 2.5)
        case "s", "small", "소", "소자":
            return ("small", "Small", 0.75)
        case "m", "medium", "중", "중자":
            return ("medium", "Medium", 1.0)
        case "r", "reg", "regular", "보통":
            return ("regular", "Regular", 1.0)
        case "l", "large", "대", "대자", "곱빼기":
            return ("large", "Large", 1.35)
        case "xl", "extra", "특대":
            return ("xl", "XL", 1.65)
        case "half", "반", "반마리", "하프":
            return ("half", "Half", 0.55)
        case "full", "whole", "한마리", "풀":
            return ("full", "Full", 1.0)
        default:
            return (lower, raw.capitalized, 1.0)
        }
    }
}

enum PortionPreferenceStore {
    private static let storageKey = "mm_portion_pref_counts"

    static func record(_ canonicalKey: String) {
        var counts = loadCounts()
        counts[canonicalKey, default: 0] += 1
        UserDefaults.standard.set(counts, forKey: storageKey)
    }

    static func preferredKey(among options: [PortionOption]) -> String? {
        let counts = loadCounts()
        var bestKey: String?
        var bestCount = 0
        for opt in options {
            let c = counts[opt.canonicalKey] ?? 0
            if c > bestCount {
                bestCount = c
                bestKey = opt.canonicalKey
            }
        }
        return bestKey
    }

    private static func loadCounts() -> [String: Int] {
        (UserDefaults.standard.dictionary(forKey: storageKey) as? [String: Int]) ?? [:]
    }
}

struct DishPick: Codable, Equatable, Hashable {
    let index: Int
    let reason: String
    let ingredients: [String]?
    let story: String?
    let peopleSay: String?
    let image: String?

    enum CodingKeys: String, CodingKey {
        case index
        case reason
        case ingredients
        case story
        case peopleSay = "people_say"
        case image
    }

    init(
        index: Int,
        reason: String = "",
        ingredients: [String]? = nil,
        story: String? = nil,
        peopleSay: String? = nil,
        image: String? = nil
    ) {
        self.index = index
        self.reason = reason
        self.ingredients = ingredients
        self.story = story
        self.peopleSay = peopleSay
        self.image = image
    }
}

struct ScanResult: Codable, Equatable, Hashable {
    let restaurantLanguage: String?
    let currency: String?
    let dishes: [Dish]
    let country: String?
    let topPicks: [DishPick]
    let menuNotes: [String]?
    let unreadable: Bool?
    let unreadableReason: String?

    enum CodingKeys: String, CodingKey {
        case restaurantLanguage = "restaurant_language"
        case currency
        case dishes
        case country
        case topPicks = "top_picks"
        case menuNotes = "menu_notes"
        case unreadable
        case unreadableReason = "unreadable_reason"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        restaurantLanguage = try? c.decode(String.self, forKey: .restaurantLanguage)
        currency = try? c.decode(String.self, forKey: .currency)
        dishes = (try? c.decode([Dish].self, forKey: .dishes)) ?? []
        country = try? c.decode(String.self, forKey: .country)
        topPicks = (try? c.decode([DishPick].self, forKey: .topPicks)) ?? []
        menuNotes = try? c.decode([String].self, forKey: .menuNotes)
        unreadable = try? c.decode(Bool.self, forKey: .unreadable)
        unreadableReason = try? c.decode(String.self, forKey: .unreadableReason)
    }

    init(
        restaurantLanguage: String?,
        currency: String?,
        dishes: [Dish],
        country: String?,
        topPicks: [DishPick],
        menuNotes: [String]? = nil,
        unreadable: Bool? = nil,
        unreadableReason: String? = nil
    ) {
        self.restaurantLanguage = restaurantLanguage
        self.currency = currency
        self.dishes = dishes
        self.country = country
        self.topPicks = topPicks
        self.menuNotes = menuNotes
        self.unreadable = unreadable
        self.unreadableReason = unreadableReason
    }
}

struct ScanPayload: Codable, Equatable, Hashable, Identifiable {
    let id: String
    let result: ScanResult
}

struct ScanRecord: Codable, Equatable, Identifiable {
    let id: String
    let createdAt: String
    let result: ScanResult?

    enum CodingKeys: String, CodingKey {
        case id
        case createdAt = "created_at"
        case result
    }

    func formattedDate(locale: Locale = .current) -> String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = iso.date(from: createdAt) ?? ISO8601DateFormatter().date(from: createdAt)
        guard let date else { return createdAt }
        let df = DateFormatter()
        df.locale = locale
        df.dateStyle = .medium
        df.timeStyle = .short
        return df.string(from: date)
    }
}

struct OrderRecord: Codable, Equatable, Identifiable {
    let id: String
    let dishName: String
    let englishName: String?
    let createdAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case dishName = "dish_name"
        case englishName = "english_name"
        case createdAt = "created_at"
    }
}

// MARK: - Chat Models

// MARK: - Mascots

enum MascotCharacter: String, CaseIterable, Codable, Equatable, Identifiable {
    case bao
    case remy
    case bramble
    case yuzu
    case mochi

    static let available: [Self] = [.mochi]
    static var canChoose: Bool { available.count > 1 }

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .bao: return "Bao"
        case .remy: return "Remy"
        case .bramble: return "Bramble"
        case .yuzu: return "Yuzu"
        case .mochi: return "Mochi"
        }
    }

    @MainActor
    var species: String {
        switch self {
        case .bao: return L10n.t("Panda", ru: "Панда", ko: "판다")
        case .remy: return L10n.t("Mouse Chef", ru: "Мышонок-повар", ko: "생쥐 셰프")
        case .bramble: return L10n.t("Hedgehog", ru: "Ёжик", ko: "고슴도치")
        case .yuzu: return L10n.t("Red Panda", ru: "Красная панда", ko: "레서판다")
        case .mochi: return L10n.t("Hamster", ru: "Хомячок", ko: "햄스터")
        }
    }

    var emoji: String {
        switch self {
        case .bao: return "🐼"
        case .remy: return "🐭"
        case .bramble: return "🦔"
        case .yuzu: return "🦊"
        case .mochi: return "🐹"
        }
    }

    @MainActor
    var tagline: String {
        switch self {
        case .bao:
            return L10n.t(
                "Chill chopstick pro who always finds the tastiest local gems.",
                ru: "Спокойный знаток палочек, который всегда находит лучшие местные блюда.",
                ko: "현지 맛집을 쏙쏙 찾아주는 여유로운 젓가락 고수."
            )
        case .remy:
            return L10n.t(
                "Tiny gourmet chef with a sharp nose for bold flavors.",
                ru: "Маленький гурман-шеф с тонким чутьём на яркие вкусы.",
                ko: "풍부한 맛을 기가 막히게 찾아내는 꼬마 미식가 셰프."
            )
        case .bramble:
            return L10n.t(
                "Cozy foodie who keeps your allergies 100% safe.",
                ru: "Уютный гурман, который строго бережёт от аллергенов.",
                ko: "알레르기를 100% 꼼꼼히 지켜주는 다정한 미식가."
            )
        case .yuzu:
            return L10n.t(
                "Ramen & comfort-food fanatic with endless energy.",
                ru: "Неугомонный фанат рамена и сытной домашней еды.",
                ko: "라멘과 소울푸드를 사랑하는 에너지 넘치는 친구."
            )
        case .mochi:
            return L10n.t(
                "Sweet snack hunter always ready for the next delicious bite.",
                ru: "Любитель вкусняшек, всегда готовый помочь с выбором блюда.",
                ko: "맛있는 한 입을 언제나 찾아다니는 귀여운 미식가."
            )
        }
    }

    func assetName(for mood: MascotMood) -> String {
        "mascot_\(rawValue)_\(mood.rawValue)"
    }
}

enum MascotMood: String, Codable, Equatable {
    case happy
    case think
    case warn
    case celebrate
    case blink
    case walk
    case walk2
    case idle2
    case plane
    case plane2
    case inspect
    case inspect2
}

enum ChatRole: String, Codable, Equatable {
    case assistant
    case user
}

struct ChatMessage: Codable, Equatable, Identifiable {
    let id: String
    let role: ChatRole
    var text: String?
    var imageJPEG: Data?
    var scan: ScanPayload?
    var quickReplies: [String]?
    var mood: MascotMood?
    var serveDish: Dish?
    var serveLang: String?

    init(
        id: String = UUID().uuidString,
        role: ChatRole,
        text: String? = nil,
        imageJPEG: Data? = nil,
        scan: ScanPayload? = nil,
        quickReplies: [String]? = nil,
        mood: MascotMood? = nil,
        serveDish: Dish? = nil,
        serveLang: String? = nil
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.imageJPEG = imageJPEG
        self.scan = scan
        self.quickReplies = quickReplies
        self.mood = mood
        self.serveDish = serveDish
        self.serveLang = serveLang
    }
}

struct ChatContext: Codable, Equatable {
    var dish: Dish?
    var country: String?
    var language: String?
    var scanId: String?
    var shown: [Int]?
}

struct ChatFunctionResponse: Codable {
    let reply: String
    let quickReplies: [String]
    let profileSaved: Bool
    let repick: String?
    let error: String?

    enum CodingKeys: String, CodingKey {
        case reply
        case quickReplies = "quick_replies"
        case profileSaved = "profile_saved"
        case repick
        case error
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        reply = (try? c.decode(String.self, forKey: .reply)) ?? ""
        quickReplies = (try? c.decode([String].self, forKey: .quickReplies)) ?? []
        profileSaved = (try? c.decode(Bool.self, forKey: .profileSaved)) ?? false
        repick = try? c.decode(String.self, forKey: .repick)
        error = try? c.decode(String.self, forKey: .error)
    }
}

struct RecommendFunctionResponse: Codable {
    let scanId: String?
    let result: ScanResult?
    let intro: String?
    let error: String?
    let unreadable: Bool?
    let unreadableReason: String?

    enum CodingKeys: String, CodingKey {
        case scanId = "scan_id"
        case result
        case intro
        case error
        case unreadable
        case unreadableReason = "unreadable_reason"
    }
}

// MARK: - Sheet Selections

struct DishSheetSelection: Identifiable {
    let id = UUID()
    let scan: ScanPayload
    let pick: DishPick
    let rank: Int

    var dish: Dish? {
        guard pick.index >= 0 && pick.index < scan.result.dishes.count else { return nil }
        return scan.result.dishes[pick.index]
    }
}

struct OrderItem: Identifiable, Equatable, Hashable {
    let id: String
    let dish: Dish
    var quantity: Int

    init(dish: Dish, quantity: Int = 1) {
        self.id = "\(dish.originalName)|\(dish.portion ?? "")|\(dish.price)"
        self.dish = dish
        self.quantity = max(1, quantity)
    }
}

struct ShowServerSelection: Identifiable {
    let id = UUID()
    let items: [OrderItem]
    let language: String?

    var dish: Dish { items.first?.dish ?? Dish(originalName: "", englishName: "", description: "") }

    init(dish: Dish, language: String?) {
        self.items = [OrderItem(dish: dish, quantity: 1)]
        self.language = language
    }

    init(items: [OrderItem], language: String?) {
        self.items = items
        self.language = language
    }
}

// MARK: - Static Constants

enum TasteOptions {
    static let allergies = [
        "Peanuts", "Tree nuts", "Shellfish", "Fish", "Dairy", "Eggs", "Gluten", "Soy", "Sesame"
    ]

    static let diets = [
        "None", "Vegetarian", "Vegan", "Pescatarian", "Halal", "No pork", "No beef"
    ]

    static func onboardingRestrictions(_ answers: [String]) -> (allergies: [String], diets: [String], explicitlyNone: Bool, reportsAllergy: Bool) {
        func matches(_ pattern: String, _ text: String) -> Bool {
            text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
        }
        let noRestrictions = #"^(?:no allerg(?:y|ies)|no (?:dietary )?restrictions|none|нет аллерги[ий]|без аллерги[ий]|нет ограничений|알레르기 없(?:음|어요)|알레르기가 없어요|제한 없어요)[.!\s]*$"#
        let allergyReport = "allerg|intoleran|аллерг|непереносим|알레르기|알러지"
        let restrictionAnswers = answers.enumerated().compactMap { index, answer in
            (index == 1 || matches(allergyReport + "|can't eat|cannot eat|must avoid|нельзя|못 먹", answer))
                && !matches(noRestrictions, answer) ? answer : nil
        }.joined(separator: "\n")
        let allergies = [
            ("Peanuts", #"\bpeanuts?\b|арахис|땅콩"#),
            ("Tree nuts", #"\b(?:tree[ -]?)?nuts?\b|almond|walnut|cashew|pistachio|hazelnut|орех|견과|아몬드|호두|캐슈"#),
            ("Shellfish", "shellfish|shrimp|prawn|crab|lobster|clam|mussel|oyster|squid|octopus|seafood|ракообраз|кревет|краб|моллюск|морепродукт|갑각류|조개|새우|해산물|굴|오징어|문어"),
            ("Fish", #"\bfish\b|\bseafood\b|рыб|морепродукт|생선|해산물"#),
            ("Dairy", #"dairy|\bmilk\b|cheese|lactose|молок|лактоз|сыр|우유|유제품|치즈"#),
            ("Eggs", #"\beggs?\b|яйц|계란|달걀"#),
            ("Gluten", #"gluten|\bwheat\b|глютен|пшениц|글루텐|밀가루"#),
            ("Soy", #"\bsoy(?:beans?)?\b|\btofu\b|со[ияе]|тофу|대두|두부"#),
            ("Sesame", "sesame|кунжут|참깨"),
        ].compactMap { matches($0.1, restrictionAnswers) ? $0.0 : nil }

        let allAnswers = answers.joined(separator: "\n")
        var diets = [
            ("Vegan", #"\bvegans?\b|веган|비건|완전 채식"#),
            ("Vegetarian", #"\bvegetarian\b|вегетариан|채식"#),
            ("Pescatarian", #"\bpesc[ae]tarian\b|пескетариан|페스코|페스카"#),
            ("Halal", #"\bhalal\b|халяль?|할랄"#),
            ("No pork", #"\bno pork\b|без свинин|не ем свинин|돼지고기.{0,8}(?:안 먹|못 먹|제외|금지)"#),
            ("No beef", #"\bno beef\b|без говядин|не ем говядин|(?:소고기|쇠고기).{0,8}(?:안 먹|못 먹|제외|금지)"#),
        ].compactMap { matches($0.1, allAnswers) ? $0.0 : nil }
        if diets.contains("Vegan") { diets.removeAll { $0 == "Vegetarian" } }
        let explicitlyNone = answers.indices.contains(1) && matches(noRestrictions, answers[1])
        let reportsAllergy = restrictionAnswers.components(separatedBy: CharacterSet(charactersIn: ",;\n")).contains {
            matches(allergyReport, $0) && !matches(noRestrictions, $0.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return (allergies, diets, explicitlyNone, reportsAllergy)
    }

    static let favorites = [
        "Noodles", "Rice dishes", "Soups & stews", "Grilled meat", "Seafood",
        "Fried food", "Veggies", "Street food", "Sweet"
    ]

    static let dislikes = [
        "Organ meat", "Raw fish", "Mushrooms", "Cilantro", "Seaweed",
        "Very sour", "Fermented", "Bitter greens", "Bones"
    ]

    static let spiceLevels: [(value: Int, label: String, icon: String)] = [
        (0, "No spice", "🥛"),
        (1, "Mild", "🌶️"),
        (2, "Medium", "🌶️🌶️"),
        (3, "Bring the fire", "🌶️🌶️🌶️")
    ]

    static func spiceLabel(_ level: Int) -> String {
        switch max(0, min(3, level)) {
        case 0: return "No spice"
        case 1: return "Mild"
        case 2: return "Medium"
        default: return "Extra hot"
        }
    }

    static let pleasePhrase: [String: String] = [
        "Korean": "이거 주세요",
        "Japanese": "これをください",
        "Chinese": "我要这个",
        "Thai": "ขออันนี้",
        "Vietnamese": "Cho tôi món này",
        "Spanish": "Quiero esto, por favor",
        "French": "Je voudrais ceci, s'il vous plaît",
        "Italian": "Vorrei questo, per favore",
        "German": "Das hätte ich gern"
    ]

    static let multiOrderGreeting: [String: String] = [
        "Korean": "안녕하세요! 아래 메뉴 주문할게요:",
        "Japanese": "すみません、こちらをお願いします：",
        "Chinese": "您好，我想点这些：",
        "Thai": "สวัสดีครับ/ค่ะ ขอสั่งตามนี้ครับ/ค่ะ:",
        "Vietnamese": "Xin chào, cho tôi gọi những món này:",
        "Spanish": "¡Hola! Me gustaría pedir esto, por favor:",
        "French": "Bonjour ! Je voudrais commander ceci, s'il vous plaît :",
        "Italian": "Salve! Vorrei ordinare questo, per favore:",
        "German": "Hallo! Ich möchte bitte Folgendes bestellen:"
    ]

    static let multiOrderThanks: [String: String] = [
        "Korean": "감사합니다!",
        "Japanese": "よろしくお願いします！",
        "Chinese": "谢谢！",
        "Thai": "ขอบคุณครับ/ค่ะ!",
        "Vietnamese": "Cảm ơn!",
        "Spanish": "¡Gracias!",
        "French": "Merci !",
        "Italian": "Grazie!",
        "German": "Vielen Dank!"
    ]

    /// Allergen label in the app language. Free-text allergies the user typed are shown as written.
    @MainActor
    static func localizedAllergen(_ raw: String) -> String {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "peanuts": return L10n.t("peanuts", ru: "арахис", ko: "땅콩")
        case "tree nuts": return L10n.t("tree nuts", ru: "орехи", ko: "견과류")
        case "shellfish": return L10n.t("shellfish", ru: "морепродукты", ko: "갑각류·조개류")
        case "fish": return L10n.t("fish", ru: "рыба", ko: "생선")
        case "dairy": return L10n.t("dairy", ru: "молочные продукты", ko: "유제품")
        case "eggs": return L10n.t("eggs", ru: "яйца", ko: "계란")
        case "gluten": return L10n.t("gluten", ru: "глютен", ko: "글루텐")
        case "soy": return L10n.t("soy", ru: "соя", ko: "대두")
        case "sesame": return L10n.t("sesame", ru: "кунжут", ko: "참깨")
        default: return raw.lowercased()
        }
    }

    @MainActor
    static func localizedAllergenList(_ raw: [String]) -> String {
        raw.map(localizedAllergen).joined(separator: ", ")
    }

    /// Maps localized RU/KO/EN standard allergen labels back to canonical English server values,
    /// preserving any custom free-text allergy as typed.
    static func canonicalAllergen(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        switch trimmed.lowercased() {
        case "peanuts", "peanut", "арахис", "땅콩": return "Peanuts"
        case "tree nuts", "nuts", "орехи", "견과류": return "Tree nuts"
        case "shellfish", "морепродукты", "ракообразные", "моллюски", "갑각류", "갑각류·조개류", "조개류": return "Shellfish"
        case "fish", "рыба", "생선": return "Fish"
        case "dairy", "milk", "lactose", "молоко", "молочные продукты", "лактоза", "유제품", "우유": return "Dairy"
        case "eggs", "egg", "яйца", "яйцо", "계란", "달걀": return "Eggs"
        case "gluten", "wheat", "глютен", "пшеница", "글루텐", "밀": return "Gluten"
        case "soy", "соя", "대두", "콩": return "Soy"
        case "sesame", "кунжут", "참깨": return "Sesame"
        default: return trimmed
        }
    }

    @MainActor
    static func localizedDietWarning(_ raw: String) -> String {
        switch raw {
        case "Not vegan": return L10n.t(raw, ru: "Не веганское", ko: "비건 아님")
        case "Not vegetarian": return L10n.t(raw, ru: "Не вегетарианское", ko: "채식 아님")
        case "Not pescatarian": return L10n.t(raw, ru: "Содержит мясо", ko: "육류 포함")
        case "Contains pork": return L10n.t(raw, ru: "Содержит свинину", ko: "돼지고기 포함")
        case "Contains beef": return L10n.t(raw, ru: "Содержит говядину", ko: "소고기 포함")
        default: return raw
        }
    }

    /// Menu language name in the app language (the backend returns it in English).
    @MainActor
    static func localizedLanguageName(_ raw: String) -> String {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "korean": return L10n.t("Korean", ru: "корейский", ko: "한국어")
        case "japanese": return L10n.t("Japanese", ru: "японский", ko: "일본어")
        case "chinese": return L10n.t("Chinese", ru: "китайский", ko: "중국어")
        case "thai": return L10n.t("Thai", ru: "тайский", ko: "태국어")
        case "vietnamese": return L10n.t("Vietnamese", ru: "вьетнамский", ko: "베트남어")
        case "spanish": return L10n.t("Spanish", ru: "испанский", ko: "스페인어")
        case "french": return L10n.t("French", ru: "французский", ko: "프랑스어")
        case "italian": return L10n.t("Italian", ru: "итальянский", ko: "이탈리아어")
        case "german": return L10n.t("German", ru: "немецкий", ko: "독일어")
        case "english": return L10n.t("English", ru: "английский", ko: "영어")
        case "russian": return L10n.t("Russian", ru: "русский", ko: "러시아어")
        default: return raw
        }
    }

    /// Russian plural form for a count: 1 позиция, 2 позиции, 5 позиций.
    static func ruPlural(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
        let m10 = n % 10, m100 = n % 100
        if m10 == 1 && m100 != 11 { return one }
        if (2...4).contains(m10) && !(12...14).contains(m100) { return few }
        return many
    }

    static let koreanAllergies: [String: String] = [
        "Peanuts": "땅콩",
        "Tree nuts": "견과류",
        "Shellfish": "갑각류·조개류",
        "Fish": "생선",
        "Dairy": "유제품",
        "Eggs": "계란",
        "Gluten": "밀(글루텐)",
        "Soy": "대두(콩)",
        "Sesame": "참깨"
    ]

    @MainActor
    static func firstOnboardingQuestion(for mascot: MascotCharacter) -> (text: String, quick: [String]) {
        (
            L10n.t(
                "Hi, I'm **\(mascot.displayName)** \(mascot.emoji). What foods do you love — or hate?",
                ru: "Привет, я **\(mascot.displayName)** \(mascot.emoji). Какие блюда любишь — а какие не ешь?",
                ko: "안녕, 나는 **\(mascot.displayName)**야 \(mascot.emoji). 좋아하는 음식이나 못 먹는 음식이 있어?"
            ),
            [
                L10n.t("Noodles & grilled meat", ru: "Лапша и мясо на гриле", ko: "면과 구이 요리"),
                L10n.t("Seafood, no offal", ru: "Морепродукты, без субпродуктов", ko: "해산물 좋아, 내장 빼고"),
                L10n.t("Anything goes", ru: "Ем всё", ko: "다 잘 먹어")
            ]
        )
    }

    @MainActor
    static func onboardingQuestion(at step: Int, for mascot: MascotCharacter) -> (text: String, quick: [String]) {
        switch step {
        case 0:
            return firstOnboardingQuestion(for: mascot)
        case 1:
            return (
                L10n.t(
                    "Any **allergies or diet rules**?",
                    ru: "Есть **аллергии или ограничения в еде**?",
                    ko: "**알레르기나 식단 제한**이 있어?"
                ),
                [
                    L10n.t("No allergies", ru: "Без аллергий", ko: "알레르기 없음"),
                    L10n.t("Shellfish allergy", ru: "Аллергия на ракообразных и моллюсков", ko: "갑각류·조개류 알레르기"),
                    L10n.t("Vegetarian", ru: "Вегетарианец", ko: "채식주의")
                ]
            )
        default:
            return (
                L10n.t(
                    "How do you handle **spice**? 🌶️",
                    ru: "Как относишься к **острому**? 🌶️",
                    ko: "**매운 음식**은 어느 정도 먹어? 🌶️"
                ),
                [
                    L10n.t("No spice", ru: "Совсем не острое", ko: "안 매운맛"),
                    L10n.t("Mild", ru: "Лёгкая острота", ko: "순한맛"),
                    L10n.t("Medium", ru: "Средне острое", ko: "보통 매운맛"),
                    L10n.t("Bring the heat 🔥", ru: "Люблю поострее 🔥", ko: "아주 매운맛 🔥")
                ]
            )
        }
    }

    @MainActor
    static var scanStatuses: [String] {
        [
            L10n.t("Reading the menu…", ru: "Читаю меню…", ko: "메뉴판 읽는 중…"),
            L10n.t("Translating every dish…", ru: "Перевожу каждое блюдо…", ko: "모든 요리 번역 중…"),
            L10n.t("Checking your allergies…", ru: "Проверяю аллергены…", ko: "알레르기 확인 중…"),
            L10n.t("Matching your taste…", ru: "Подбираю под твой вкус…", ko: "취향에 맞게 고르는 중…"),
            L10n.t("Finding dish photos…", ru: "Подбираю фото блюд…", ko: "요리 사진 찾는 중…")
        ]
    }
}
