import Foundation
import Combine
import Security
import UIKit

struct BiteProfile: Codable, Identifiable {
    let id: UUID
    var username: String
    var bio: String
    var avatar_path: String?
}
struct BitePost: Codable, Identifiable {
    let id: UUID
    let user_id: UUID
    let body: String
    let image_path: String?
    let recipe_id: String?
    let recipe_name: String?
    let created_at: String
    var profiles: BiteProfile?
    var likes: [BiteLike]
    var comments: [BiteComment]
}
struct BiteLike: Codable { let user_id: UUID }
struct BiteComment: Codable, Identifiable {
    let id: UUID
    let user_id: UUID
    let body: String
    var profiles: BiteProfile?
    var comment_likes: [BiteLike]?
}
private struct BiteSession: Codable {
    let access_token: String
    let refresh_token: String
    let expires_in: Double
    let user: BiteUser
}
private struct BiteUser: Codable { let id: UUID; let email: String? }
private struct Follow: Decodable { let following_id: UUID }

@MainActor
final class SocialStore: ObservableObject {
    @Published private(set) var userID: UUID?
    @Published private(set) var email = ""
    @Published var profile: BiteProfile?
    @Published var posts: [BitePost] = []
    @Published var people: [BiteProfile] = []
    @Published var following: Set<UUID> = []
    @Published var friends: [BiteProfile] = []
    @Published var message: String?
    @Published var busy = false
    @Published var friendRequests: [BiteFriendRequest] = []
    @Published var notifications: [BiteNotification] = []
    @Published var notificationPreferences = BiteNotificationPreferences()
    @Published var socialSetupNeeded = false
    @Published var liveStatus = "Connecting…"
    @Published var feedError: String?
    @Published var loadingFeed = false
    @Published var socialRevision = 0
    @Published var commentDrafts: [UUID: String] = [:]
    @Published var expandedCommentIDs: Set<UUID> = []
    private let realtime = SocialRealtime()
    private var reloadTask: Task<Void, Never>?
    private var reloadRevision = 0
    private var reloadGeneration = UUID()
    private var loadTask: Task<Void, Error>?
    private let photos = NSCache<NSString, NSData>()
    var incomingRequests: [BiteFriendRequest] { friendRequests.filter { $0.status == "pending" && $0.recipient_id == userID } }
    var outgoingRequests: [BiteFriendRequest] { friendRequests.filter { $0.status == "pending" && $0.sender_id == userID } }
    var unreadActivity: Int { notifications.filter { $0.read_at == nil }.count }

    private let imageSession = URLSession(configuration: .ephemeral)
    private var recoverySession: BiteSession?
    private var session: BiteSession?
    private var expiry = Date.distantPast
    private var refreshTask: Task<Void, Error>?
    private var recipeQueue: Task<Data, Error>?
    private var recipeInFlight: [String: Task<Data, Error>] = [:]
    private var recipeCache: [String: (date: Date, data: Data)] = [:]
    private var recipeNextStart = Date.distantPast
    private var recipeCooldown = Date.distantPast
    private let base = "https://bcgbspgrgmmrzzkmfotm.supabase.co"
    private let key = "sb_publishable_8YhXIRwncU3WIgtLNA7BPA_4gxPPzLE"
    private let keychain: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "SmartBite.Supabase", kSecAttrAccount as String: "refreshToken"]

    func perform(_ action: () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do { try await action() } catch { message = error.localizedDescription }
    }
    private func request(_ path: String, method: String = "GET", body: [String: Any]? = nil, authenticated: Bool = true, rawData: Data? = nil, bearerToken: String? = nil) async throws -> Data {
        if authenticated { try await refreshIfNeeded() }
        guard let url = URL(string: base + path) else { throw failure("Invalid server address.") }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = path.hasPrefix("/functions/") ? 75 : 30
        req.setValue(key, forHTTPHeaderField: "apikey")
        if authenticated, let token = session?.access_token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let bearerToken { req.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization") }
        req.setValue(rawData == nil ? "application/json" : "image/jpeg", forHTTPHeaderField: "Content-Type")
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.httpBody = rawData
        if let body { req.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let transport = path.hasPrefix("/storage/") ? imageSession : URLSession.shared
        let (data, response) = try await transport.data(for: req)
        guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode) else {
            if path.hasPrefix("/functions/"), let http = response as? HTTPURLResponse, http.statusCode == 404 {
                throw failure("This feature is being set up. Please try again later.")
            }
            let error = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            if ["42P01", "PGRST205", "PGRST200"].contains(error?["code"] as? String ?? "") {
                throw NSError(domain: "SmartBite.SocialSchema", code: 1, userInfo: [NSLocalizedDescriptionKey: "The social backend needs its latest migration."])
            }
            if path.hasPrefix("/functions/"), body?["operation"] as? String == "recipes",
               let http = response as? HTTPURLResponse, http.statusCode == 429 {
                let seconds = max(60, Double(http.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 60)
                recipeCooldown = Date().addingTimeInterval(seconds)
                throw failure("Recipe searches are temporarily rate-limited. Wait at least a minute before retrying. If this continues, check the Edamam plan’s usage limits. Recipes already loaded are still available.")
            }
            throw failure(error?["msg"] as? String ?? error?["message"] as? String ?? error?["error_description"] as? String ?? "The server could not complete this request.")
        }
        return data
    }
    func hostedRequest(_ payload: [String: Any]) async throws -> Data {
        guard payload["operation"] as? String == "recipes", let url = payload["url"] as? String else {
            return try await request("/functions/v1/smartbite-api", method: "POST", body: payload)
        }
        guard let owner = userID else { throw failure("Please sign in to continue.") }
        let cacheKey = owner.uuidString + url
        recipeCache = recipeCache.filter { Date().timeIntervalSince($0.value.date) < 300 }
        if let cached = recipeCache[cacheKey] { return cached.data }
        if let pending = recipeInFlight[cacheKey] { return try await pending.value }
        let previous = recipeQueue
        let pending = Task { @MainActor () throws -> Data in
            // One request at a time across search, pagination, and saved details.
            if let previous { _ = await previous.result }
            guard self.userID == owner else { throw CancellationError() }
            guard Date() >= self.recipeCooldown else {
                throw self.failure("Recipe searches are cooling down. Please wait at least a minute before retrying.")
            }
            let delay = self.recipeNextStart.timeIntervalSinceNow
            if delay > 0 { try await Task.sleep(for: .seconds(delay)) }
            guard self.userID == owner else { throw CancellationError() }
            self.recipeNextStart = Date().addingTimeInterval(7)
            let data = try await self.request("/functions/v1/smartbite-api", method: "POST", body: payload)
            guard self.userID == owner else { throw CancellationError() }
            if self.recipeCache.count >= 100 { self.recipeCache.removeAll() }
            self.recipeCache[cacheKey] = (Date(), data)
            return data
        }
        recipeQueue = pending
        recipeInFlight[cacheKey] = pending
        defer { recipeInFlight[cacheKey] = nil }
        return try await pending.value
    }
    private func failure(_ text: String) -> NSError { NSError(domain: "SmartBite", code: 1, userInfo: [NSLocalizedDescriptionKey: text]) }
    private func accept(_ data: Data) throws {
        let value = try JSONDecoder().decode(BiteSession.self, from: data)
        var entry = keychain
        entry[kSecValueData as String] = Data(value.refresh_token.utf8)
        entry[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        SecItemDelete(keychain as CFDictionary)
        guard SecItemAdd(entry as CFDictionary, nil) == errSecSuccess else { throw failure("Unable to securely save your session.") }
        session = value; userID = value.user.id; email = value.user.email ?? ""
        expiry = Date().addingTimeInterval(value.expires_in - 60)
    }
    private func refreshIfNeeded() async throws {
        guard expiry < Date() else { return }
        if let refreshTask { try await refreshTask.value; return }
        let pending = Task { try await self.refreshSession() }
        refreshTask = pending
        defer { refreshTask = nil }
        try await pending.value
    }
    private func refreshSession() async throws {
        var query = keychain; query[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data, let token = String(data: data, encoding: .utf8) else { throw failure("Please sign in to continue.") }
        try await accept(request("/auth/v1/token?grant_type=refresh_token", method: "POST", body: ["refresh_token": token], authenticated: false))
    }
    func restore() async {
        var query = keychain; query[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return }
        await perform { try await refreshIfNeeded(); try await load() }
    }
    func authenticate(email: String, password: String, signup: Bool) async throws {
        let data = try await request(signup ? "/auth/v1/signup" : "/auth/v1/token?grant_type=password", method: "POST", body: ["email": email.trimmingCharacters(in: .whitespacesAndNewlines), "password": password], authenticated: false)
        if signup, (try? JSONDecoder().decode(BiteSession.self, from: data)) == nil {
            message = "Check your email to confirm your account, then return here to sign in."
            return
        }
        try accept(data)
        try await load()
    }
    func sendRecoveryCode(email: String) async throws {
        recoverySession = nil
        _ = try await request("/auth/v1/recover", method: "POST", body: ["email": email.trimmingCharacters(in: .whitespacesAndNewlines)], authenticated: false)
    }
    func verifyRecoveryCode(email: String, code: String) async throws {
        recoverySession = nil
        let data = try await request("/auth/v1/verify", method: "POST", body: ["email": email.trimmingCharacters(in: .whitespacesAndNewlines), "token": code.trimmingCharacters(in: .whitespacesAndNewlines), "type": "recovery"], authenticated: false)
        recoverySession = try JSONDecoder().decode(BiteSession.self, from: data)
    }
    func resetPassword(_ password: String) async throws {
        guard password.count >= 8 else { throw failure("Use at least 8 characters.") }
        guard let recoverySession else { throw failure("Request a new code and verify it first.") }
        _ = try await request("/auth/v1/user", method: "PUT", body: ["password": password], authenticated: false, bearerToken: recoverySession.access_token)
        self.recoverySession = nil
    }
    func cancelRecovery() { recoverySession = nil }
    func signOut() async throws {
        stopLive(); loadTask?.cancel(); loadTask = nil
        photos.removeAllObjects(); notifications = []; friendRequests = []; friends = []; socialSetupNeeded = false; commentDrafts = [:]; expandedCommentIDs = []

        recipeCache.removeAll()
        recipeInFlight.values.forEach { $0.cancel() }
        recipeInFlight.removeAll(); recipeQueue = nil
        defer {
            SecItemDelete(keychain as CFDictionary)
            session = nil; userID = nil; profile = nil; posts = []; people = []; following = []; email = ""; expiry = .distantPast
        }
        _ = try await request("/auth/v1/logout", method: "POST")
    }
    func load() async throws {
        if let loadTask { try await loadTask.value; return }
        guard let id = userID else { return }
        loadingFeed = posts.isEmpty
        let pending = Task { @MainActor in
            let profiles = try JSONDecoder().decode([BiteProfile].self, from: await self.request("/rest/v1/profiles?id=eq.\(id)&select=*"))
            let follows = try JSONDecoder().decode([Follow].self, from: await self.request("/rest/v1/follows?follower_id=eq.\(id)&select=following_id"))
            let data = try await self.request("/rest/v1/posts?\(self.postSelection)")
            let loaded = try JSONDecoder().decode([BitePost].self, from: data)
            try Task.checkCancellation()
            guard self.userID == id else { return }
            let connections = Set(follows.map(\.following_id))
            if connections != self.following { self.photos.removeAllObjects() }
            self.profile = profiles.first; self.following = connections
            self.posts = loaded; self.feedError = nil; self.socialRevision += 1
            do { try await self.loadActivity() }
            catch {
                self.socialSetupNeeded = (error as NSError).domain == "SmartBite.SocialSchema"
                self.feedError = self.socialSetupNeeded ? nil : "Couldn’t refresh activity. Pull down to retry."
            }
        }
        loadTask = pending
        defer { loadTask = nil; loadingFeed = false }
        try await pending.value
    }
    private var postSelection: String { "select=*,profiles!posts_user_id_fkey(*),likes!likes_post_id_fkey(user_id),comments!comments_post_id_fkey(*,profiles!comments_user_id_fkey(*),comment_likes!comment_likes_comment_id_fkey(user_id))&order=created_at.desc&comments.order=created_at.asc&limit=100" }
    func loadActivity() async throws {
        guard let id = userID else { return }
        let requests = try JSONDecoder().decode([BiteFriendRequest].self, from: await request("/rest/v1/friend_requests?select=*,sender:profiles!friend_requests_sender_id_fkey(*),recipient:profiles!friend_requests_recipient_id_fkey(*)&order=created_at.desc"))
        let connections: [BiteProfile]
        if following.isEmpty { connections = [] }
        else {
            let ids = following.map(\.uuidString).joined(separator: ",")
            connections = try JSONDecoder().decode([BiteProfile].self, from: await request("/rest/v1/profiles?id=in.(\(ids))&select=*&order=username"))
        }
        let inbox = try JSONDecoder().decode([BiteNotification].self, from: await request("/rest/v1/notifications?select=*,actor:profiles!notifications_actor_id_fkey(*)&order=created_at.desc&limit=100"))
        let preferences = try JSONDecoder().decode([BiteNotificationPreferences].self, from: await request("/rest/v1/notification_preferences?user_id=eq.\(id)&select=likes,comments"))
        guard userID == id else { return }
        friendRequests = requests; notifications = inbox; friends = connections
        notificationPreferences = preferences.first ?? BiteNotificationPreferences()
        socialSetupNeeded = false
    }
    func startLive() {
        guard userID != nil else { return }
        realtime.start(base: base, key: key, token: { [weak self] in
            guard let self else { throw CancellationError() }
            try await self.refreshIfNeeded()
            guard let token = self.session?.access_token else { throw CancellationError() }
            return token
        }, status: { [weak self] in self?.liveStatus = $0 }, changed: { [weak self] in self?.scheduleReload() })
    }
    func stopLive() {
        realtime.stop(); reloadGeneration = UUID()
        reloadTask?.cancel(); reloadTask = nil; liveStatus = "Paused"
    }
    private func scheduleReload() {
        reloadRevision += 1
        guard reloadTask == nil else { return }
        let generation = reloadGeneration
        reloadTask = Task { [weak self] in
            guard let self else { return }
            defer { if generation == self.reloadGeneration { self.reloadTask = nil } }
            do {
                repeat {
                    try await Task.sleep(for: .milliseconds(400))
                    if let current = self.loadTask { _ = await current.result }
                    try Task.checkCancellation()
                    let revision = self.reloadRevision
                    try await self.load()
                    try Task.checkCancellation()
                    if revision == self.reloadRevision { break }
                } while generation == self.reloadGeneration
            } catch is CancellationError { }
            catch { self.feedError = "Couldn’t refresh. Pull down to try again." }
        }
    }
    func refreshFeed() async {
        do { try await load() } catch { feedError = error.localizedDescription }
    }
    func requestFriend(_ person: BiteProfile) async throws {
        _ = try await request("/rest/v1/rpc/send_friend_request", method: "POST", body: ["target": person.id.uuidString])
        try await loadActivity()
    }
    func respond(_ item: BiteFriendRequest, accept: Bool) async throws {
        _ = try await request("/rest/v1/rpc/respond_friend_request", method: "POST", body: ["request_id": item.id.uuidString, "accept_request": accept])
        try await load()
    }
    func cancel(_ item: BiteFriendRequest) async throws {
        _ = try await request("/rest/v1/rpc/cancel_friend_request", method: "POST", body: ["request_id": item.id.uuidString])
        try await loadActivity()
    }
    func removeFriend(_ person: BiteProfile) async throws {
        _ = try await request("/rest/v1/rpc/remove_friend", method: "POST", body: ["target": person.id.uuidString])
        photos.removeAllObjects()
        try await load()
    }
    func markRead(_ item: BiteNotification? = nil) async throws {
        let filter = item.map { "id=eq.\($0.id)" } ?? "read_at=is.null"
        _ = try await request("/rest/v1/notifications?\(filter)", method: "PATCH", body: ["read_at": ISO8601DateFormatter().string(from: Date())])
        try await loadActivity()
    }
    func savePreferences(_ value: BiteNotificationPreferences) async throws {
        guard let id = userID else { return }
        let rows = try JSONDecoder().decode([BiteNotificationPreferences].self, from: await request("/rest/v1/notification_preferences?user_id=eq.\(id)&select=likes,comments"))
        _ = try await request("/rest/v1/notification_preferences" + (rows.isEmpty ? "" : "?user_id=eq.\(id)"), method: rows.isEmpty ? "POST" : "PATCH", body: ["user_id": id.uuidString, "likes": value.likes, "comments": value.comments])
        notificationPreferences = value
    }
    func profilePage(_ id: UUID) async throws -> (BiteProfile?, [BitePost]) {
        let members = try JSONDecoder().decode([BiteProfile].self, from: await request("/rest/v1/profiles?id=eq.\(id)&select=*"))
        let entries = try JSONDecoder().decode([BitePost].self, from: await request("/rest/v1/posts?user_id=eq.\(id)&\(postSelection)"))
        return (members.first, entries)
    }
    func fetchPost(_ id: UUID) async throws -> BitePost? {
        try JSONDecoder().decode([BitePost].self, from: await request("/rest/v1/posts?id=eq.\(id)&\(postSelection)")).first
    }
    func saveProfile(username: String, bio: String) async throws {
        guard let id = userID else { return }
        let name = username.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.range(of: "^[a-z0-9_]{3,24}$", options: .regularExpression) != nil else { throw failure("Choose a username with 3–24 letters, numbers, or underscores.") }
        _ = try await request("/rest/v1/profiles" + (profile == nil ? "" : "?id=eq.\(id)"), method: profile == nil ? "POST" : "PATCH", body: ["id": id.uuidString, "username": name, "bio": bio])
        try await load()
    }
    func saveAvatar(_ data: Data) async throws {
        guard let id = userID, profile != nil else { throw failure("Save your profile before adding a photo.") }
        let path = "\(id.uuidString.lowercased())/\(UUID().uuidString.lowercased()).jpg"
        let oldPath = profile?.avatar_path
        _ = try await request("/storage/v1/object/avatars/\(path)", method: "POST", rawData: data)
        _ = try await request("/rest/v1/profiles?id=eq.\(id)", method: "PATCH", body: ["avatar_path": path])
        profile?.avatar_path = path
        if let oldPath { _ = try? await request("/storage/v1/object/avatars", method: "DELETE", body: ["prefixes": [oldPath]]) }
        try await load()
    }
    func postImage(_ path: String, bucket: String = "post-images") async throws -> Data {
        let cacheKey = "\(userID?.uuidString ?? "")/\(bucket)/\(path)" as NSString
        if let cached = photos.object(forKey: cacheKey) { return cached as Data }
        let data = try await request("/storage/v1/object/authenticated/\(bucket)/\(path)")
        photos.totalCostLimit = 30 * 1024 * 1024
        photos.setObject(data as NSData, forKey: cacheKey, cost: data.count)
        return data
    }
    func publish(_ body: String, image: Data, postID: UUID, recipe: SmartBiteStore.Bookmark? = nil) async throws {
        guard let id = userID else { throw failure("Please sign in to continue.") }
        let caption = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !caption.isEmpty, caption.count <= 2000, !image.isEmpty, image.count <= 5_242_880 else {
            throw failure("Add one photo and a caption of up to 2,000 characters.")
        }
        // A stable draft ID makes retries safe if the server saved a post before a connection failed.
        let existing = try await request("/rest/v1/posts?id=eq.\(postID)&select=id")
        if let rows = try JSONSerialization.jsonObject(with: existing) as? [[String: Any]], !rows.isEmpty {
            try? await load()
            return
        }
        let path = "\(id.uuidString.lowercased())/\(postID.uuidString.lowercased()).jpg"
        do {
            _ = try await request("/storage/v1/object/post-images/\(path)", method: "POST", rawData: image)
        } catch {
            // An earlier attempt may already have uploaded this exact image.
            guard let uploaded = try? await postImage(path), uploaded == image else { throw error }
        }
        var payload: [String: Any] = ["id": postID.uuidString, "user_id": id.uuidString, "body": caption, "image_path": path]
        if let recipe { payload["recipe_id"] = recipe.id; payload["recipe_name"] = recipe.name }
        _ = try await request("/rest/v1/posts", method: "POST", body: payload)
        do { try await load() } catch { message = "Your post was shared. Pull to refresh to see it." }
    }
    func delete(_ post: BitePost) async throws {
        _ = try await request("/rest/v1/posts?id=eq.\(post.id)", method: "DELETE")
        posts.removeAll { $0.id == post.id }
        commentDrafts[post.id] = nil; expandedCommentIDs.remove(post.id); socialRevision += 1
        if let path = post.image_path {
            do { _ = try await request("/storage/v1/object/post-images", method: "DELETE", body: ["prefixes": [path]]) }
            catch { message = "Post deleted, but its stored photo could not be removed." }
        }
    }
    func like(_ post: BitePost) async throws {
        guard let id = userID else { return }
        if post.likes.contains(where: { $0.user_id == id }) {
            _ = try await request("/rest/v1/likes?post_id=eq.\(post.id)&user_id=eq.\(id)", method: "DELETE")
        } else {
            _ = try await request("/rest/v1/likes", method: "POST", body: ["post_id": post.id.uuidString, "user_id": id.uuidString])
        }
        try await load()
    }
    func likeComment(_ comment: BiteComment, on postID: UUID) async throws {
        guard let id = userID else { throw failure("Please sign in to continue.") }
        let liked = (comment.comment_likes ?? []).contains { $0.user_id == id }
        if liked {
            _ = try await request("/rest/v1/comment_likes?comment_id=eq.\(comment.id)&user_id=eq.\(id)", method: "DELETE")
        } else {
            _ = try await request("/rest/v1/comment_likes", method: "POST", body: ["comment_id": comment.id.uuidString, "user_id": id.uuidString])
        }
        // Update only after the write succeeds; preserve the open thread and draft.
        guard let postIndex = posts.firstIndex(where: { $0.id == postID }),
              let commentIndex = posts[postIndex].comments.firstIndex(where: { $0.id == comment.id }) else { return }
        var likes = posts[postIndex].comments[commentIndex].comment_likes ?? []
        likes.removeAll { $0.user_id == id }
        if !liked { likes.append(BiteLike(user_id: id)) }
        posts[postIndex].comments[commentIndex].comment_likes = likes
    }
    func comment(_ text: String, on post: BitePost) async throws {
        guard let id = userID else { return }
        _ = try await request("/rest/v1/comments", method: "POST", body: ["post_id": post.id.uuidString, "user_id": id.uuidString, "body": text.trimmingCharacters(in: .whitespacesAndNewlines)])
        try await load()
    }
    func search(_ name: String) async throws {
        let clean = name.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }
        guard clean.count >= 3 else { people = []; return }
        people = try JSONDecoder().decode([BiteProfile].self, from: await request("/rest/v1/profiles?username=ilike.\(clean)*&select=*&order=username&limit=20"))
    }

}
