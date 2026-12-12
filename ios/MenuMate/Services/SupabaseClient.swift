import Foundation
import Security

enum SupabaseError: LocalizedError {
    case missingConfig
    case notSignedIn
    case serverError(String)
    case decodingError(String)

    var errorDescription: String? {
        switch self {
        case .missingConfig:
            return "Supabase configuration is missing in Info.plist."
        case .notSignedIn:
            return "Not signed in."
        case .serverError(let msg):
            return msg
        case .decodingError(let msg):
            return "Unexpected response: \(msg)"
        }
    }
}

actor SupabaseClient {
    static let shared = SupabaseClient()

    private let baseURL: String
    private let anonKey: String
    private let urlSession: URLSession
    private let keychainKey = "com.menumate.ios.supabase.session.v1"
    private var cachedSession: SupabaseSession?

    init() {
        let info = Bundle.main.infoDictionary
        self.baseURL = (info?["SUPABASE_URL"] as? String) ?? "https://hzkvrnatlmacwyzegecv.supabase.co"
        self.anonKey = (info?["SUPABASE_ANON_KEY"] as? String) ?? ""

        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 90
        self.urlSession = URLSession(configuration: config)
        self.cachedSession = Self.loadSessionFromStorage(key: "com.menumate.ios.supabase.session.v1")
    }

    // MARK: - Session Persistence

    private static func loadSessionFromStorage(key: String) -> SupabaseSession? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
           let data = result as? Data,
           let session = try? JSONDecoder().decode(SupabaseSession.self, from: data) {
            return session
        }
        if let data = UserDefaults.standard.data(forKey: key),
           let session = try? JSONDecoder().decode(SupabaseSession.self, from: data) {
            return session
        }
        return nil
    }

    private func saveSession(_ session: SupabaseSession?) {
        cachedSession = session
        let deleteQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: keychainKey
        ]
        SecItemDelete(deleteQuery as CFDictionary)
        UserDefaults.standard.removeObject(forKey: keychainKey)

        guard let session, let data = try? JSONEncoder().encode(session) else { return }
        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: keychainKey,
            kSecValueData as String: data
        ]
        let status = SecItemAdd(addQuery as CFDictionary, nil)
        if status != errSecSuccess {
            UserDefaults.standard.set(data, forKey: keychainKey)
        }
    }

    func currentSession() -> SupabaseSession? {
        cachedSession
    }

    // MARK: - Auth

    func ensureSession() async throws -> SupabaseSession {
        if let session = cachedSession {
            if !session.isExpired {
                return session
            }
            if let refreshed = try? await refreshSession(refreshToken: session.refreshToken) {
                return refreshed
            }
        }
        return try await signInAnonymously()
    }

    func signInAnonymously() async throws -> SupabaseSession {
        let data = try await request(
            path: "/auth/v1/signup",
            method: "POST",
            body: try JSONSerialization.data(withJSONObject: [:]),
            authenticated: false
        )
        let session = try decodeSession(from: data)
        saveSession(session)
        return session
    }

    func signUp(email: String, password: String) async throws -> SupabaseSession {
        let payload = ["email": email, "password": password]
        let data = try await request(
            path: "/auth/v1/signup",
            method: "POST",
            body: try JSONSerialization.data(withJSONObject: payload),
            authenticated: false
        )
        let session = try decodeSession(from: data)
        saveSession(session)
        return session
    }

    func signIn(email: String, password: String) async throws -> SupabaseSession {
        let payload = ["email": email, "password": password]
        let data = try await request(
            path: "/auth/v1/token?grant_type=password",
            method: "POST",
            body: try JSONSerialization.data(withJSONObject: payload),
            authenticated: false
        )
        let session = try decodeSession(from: data)
        saveSession(session)
        return session
    }

    func upgradeAnonymousUser(email: String, password: String) async throws -> SupabaseSession {
        let current = try await ensureSession()
        let payload = ["email": email, "password": password]
        let data = try await request(
            path: "/auth/v1/user",
            method: "PUT",
            body: try JSONSerialization.data(withJSONObject: payload),
            authenticated: true
        )
        let updatedUser = try JSONDecoder().decode(SupabaseUser.self, from: data)
        let refreshed = (try? await refreshSession(refreshToken: current.refreshToken)) ?? SupabaseSession(
            accessToken: current.accessToken,
            refreshToken: current.refreshToken,
            expiresAt: current.expiresAt,
            user: updatedUser
        )
        saveSession(refreshed)
        return refreshed
    }

    func refreshSession(refreshToken: String) async throws -> SupabaseSession {
        let payload = ["refresh_token": refreshToken]
        let data = try await request(
            path: "/auth/v1/token?grant_type=refresh_token",
            method: "POST",
            body: try JSONSerialization.data(withJSONObject: payload),
            authenticated: false
        )
        let session = try decodeSession(from: data)
        saveSession(session)
        return session
    }

    func signOut() async {
        if cachedSession != nil {
            _ = try? await request(path: "/auth/v1/logout", method: "POST", authenticated: true)
        }
        saveSession(nil)
    }

    private func decodeSession(from data: Data) throws -> SupabaseSession {
        let decoder = JSONDecoder()
        if let session = try? decoder.decode(SupabaseSession.self, from: data) {
            return session
        }
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let msg = (json["error_description"] as? String) ?? (json["msg"] as? String) ?? (json["error"] as? String) {
            throw SupabaseError.serverError(msg)
        }
        throw SupabaseError.decodingError("Could not parse auth session.")
    }

    // MARK: - Profiles

    func getProfile(userId: String) async throws -> Profile? {
        let data = try await request(
            path: "/rest/v1/profiles?id=eq.\(userId)&select=*",
            method: "GET",
            authenticated: true
        )
        let rows = try JSONDecoder().decode([Profile].self, from: data)
        return rows.first
    }

    func upsertProfile(_ profile: Profile) async throws {
        var dict: [String: Any] = [
            "id": profile.id,
            "spice": max(0, min(3, profile.spice)),
            "allergies": profile.allergies,
            "diet": profile.diet.isEmpty ? "none" : profile.diet,
            "favorites": profile.favorites,
            "dislikes": profile.dislikes,
            "notes": profile.notes ?? "",
            "updated_at": ISO8601DateFormatter().string(from: Date())
        ]
        if dict["diet"] as? String == "None" {
            dict["diet"] = "none"
        }
        let body = try JSONSerialization.data(withJSONObject: dict)
        _ = try await request(
            path: "/rest/v1/profiles",
            method: "POST",
            body: body,
            extraHeaders: ["Prefer": "resolution=merge-duplicates,return=minimal"],
            authenticated: true
        )
    }

    // MARK: - Scans & Orders

    func fetchScans(limit: Int = 20) async throws -> [ScanRecord] {
        let data = try await request(
            path: "/rest/v1/scans?select=id,created_at,result&order=created_at.desc&limit=\(limit)",
            method: "GET",
            authenticated: true
        )
        return try JSONDecoder().decode([ScanRecord].self, from: data)
    }

    func fetchScan(id: String) async throws -> ScanResult? {
        let data = try await request(
            path: "/rest/v1/scans?id=eq.\(id)&select=result",
            method: "GET",
            authenticated: true
        )
        struct Row: Codable { let result: ScanResult? }
        return try JSONDecoder().decode([Row].self, from: data).first?.result
    }

    func fetchOrders(limit: Int = 30) async throws -> [OrderRecord] {
        let data = try await request(
            path: "/rest/v1/orders?select=id,dish_name,english_name,created_at&order=created_at.desc&limit=\(limit)",
            method: "GET",
            authenticated: true
        )
        return try JSONDecoder().decode([OrderRecord].self, from: data)
    }

    func insertOrder(scanId: String, dish: Dish) async throws {
        let payload: [String: Any] = [
            "scan_id": scanId,
            "dish_name": dish.originalName,
            "english_name": dish.englishName
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        _ = try await request(
            path: "/rest/v1/orders",
            method: "POST",
            body: body,
            extraHeaders: ["Prefer": "return=minimal"],
            authenticated: true
        )
    }

    // MARK: - Storage

    func uploadMenuImage(userId: String, jpegData: Data) async throws -> String {
        let timestamp = Int(Date().timeIntervalSince1970 * 1000)
        let objectPath = "\(userId)/\(timestamp).jpg"
        _ = try await request(
            path: "/storage/v1/object/menus/\(objectPath)",
            method: "POST",
            body: jpegData,
            contentType: "image/jpeg",
            extraHeaders: ["x-upsert": "true"],
            authenticated: true
        )
        return objectPath
    }

    // MARK: - Edge Functions

    func invokeChat(
        task: String,
        messages: [(role: ChatRole, content: String)],
        context: ChatContext
    ) async throws -> ChatFunctionResponse {
        struct Payload: Encodable {
            struct Msg: Encodable {
                let role: String
                let content: String
            }
            let task: String
            let messages: [Msg]
            let context: ChatContext
            let user_language: String
        }
        let userLang = await MainActor.run { L10n.currentPromptLanguage() }
        let body = try JSONEncoder().encode(
            Payload(
                task: task,
                messages: messages.map { .init(role: $0.role.rawValue, content: $0.content) },
                context: context,
                user_language: userLang
            )
        )
        let data = try await request(
            path: "/functions/v1/chat",
            method: "POST",
            body: body,
            authenticated: true
        )
        let decoded = try JSONDecoder().decode(ChatFunctionResponse.self, from: data)
        if let err = decoded.error, !err.isEmpty {
            throw SupabaseError.serverError(err)
        }
        if decoded.reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw SupabaseError.decodingError(
                await MainActor.run { L10n.t("The chat returned no answer. Please try again.", ru: "Чат не вернул ответ. Попробуйте снова.", ko: "채팅에서 응답이 없습니다. 다시 시도하세요.") }
            )
        }
        return decoded
    }

    func invokeRecommend(path: String, sample: Bool, ocrLines: [String] = []) async throws -> RecommendFunctionResponse {
        let userLang = await MainActor.run { L10n.currentPromptLanguage() }
        var payload: [String: Any] = ["path": path, "sample": sample, "user_language": userLang]
        if !ocrLines.isEmpty {
            payload["ocr_lines"] = Array(ocrLines.prefix(250))
        }
        let body = try JSONSerialization.data(withJSONObject: payload)
        let data = try await request(
            path: "/functions/v1/recommend",
            method: "POST",
            body: body,
            authenticated: true
        )
        let decoded = try JSONDecoder().decode(RecommendFunctionResponse.self, from: data)
        if let err = decoded.error, !err.isEmpty {
            throw SupabaseError.serverError(err)
        }
        return decoded
    }

    func invokeRepick(
        scanId: String,
        requestText: String,
        message: String,
        exclude: [Int]
    ) async throws -> RecommendFunctionResponse {
        let userLang = await MainActor.run { L10n.currentPromptLanguage() }
        let payload: [String: Any] = [
            "scan_id": scanId,
            "request": requestText,
            "message": message,
            "exclude": exclude,
            "user_language": userLang
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        let data = try await request(
            path: "/functions/v1/recommend",
            method: "POST",
            body: body,
            authenticated: true
        )
        let decoded = try JSONDecoder().decode(RecommendFunctionResponse.self, from: data)
        if let err = decoded.error, !err.isEmpty {
            throw SupabaseError.serverError(err)
        }
        return decoded
    }

    // MARK: - Core HTTP

    private func request(
        path: String,
        method: String,
        body: Data? = nil,
        contentType: String = "application/json",
        extraHeaders: [String: String] = [:],
        authenticated: Bool
    ) async throws -> Data {
        guard !anonKey.isEmpty, let url = URL(string: baseURL + path) else {
            throw SupabaseError.missingConfig
        }

        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue(anonKey, forHTTPHeaderField: "apikey")
        if body != nil {
            req.setValue(contentType, forHTTPHeaderField: "Content-Type")
            req.httpBody = body
        }
        if authenticated {
            let session = try await ensureSession()
            req.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
        } else {
            req.setValue("Bearer \(anonKey)", forHTTPHeaderField: "Authorization")
        }
        for (k, v) in extraHeaders {
            req.setValue(v, forHTTPHeaderField: k)
        }

        let (data, response) = try await urlSession.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw SupabaseError.serverError("No HTTP response")
        }
        guard (200..<300).contains(http.statusCode) else {
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let msg = (json["error"] as? String)
                ?? (json["error_description"] as? String)
                ?? (json["message"] as? String)
                ?? (json["msg"] as? String) {
                throw SupabaseError.serverError(msg)
            }
            let text = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            throw SupabaseError.serverError(text.isEmpty ? "HTTP \(http.statusCode)" : text)
        }
        return data
    }
}
