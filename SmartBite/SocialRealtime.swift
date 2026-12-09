import Foundation

/// Supabase's documented Phoenix v1 JSON protocol over an authenticated socket.
@MainActor
final class SocialRealtime {
    private var worker: Task<Void, Never>?
    private var socket: URLSessionWebSocketTask?
    private let transport = URLSession(configuration: .ephemeral)
    private var generation = UUID()
    private var lastReply = Date()

    func stop() {
        generation = UUID()
        worker?.cancel(); worker = nil
        socket?.cancel(with: .goingAway, reason: nil); socket = nil
    }
    func start(base: String, key: String, token: @escaping () async throws -> String,
               status: @escaping (String) -> Void, changed: @escaping () -> Void) {
        guard worker == nil else { return }
        let run = generation
        worker = Task { [weak self] in
            guard let self else { return }
            var failures = 0
            while !Task.isCancelled && run == self.generation {
                var heartbeat: Task<Void, Never>?
                do {
                    status(failures == 0 ? "Connecting…" : "Reconnecting…")
                    let jwt = try await token()
                    guard !Task.isCancelled, run == self.generation else { break }
                    var parts = URLComponents(string: base)!
                    parts.scheme = "wss"; parts.path = "/realtime/v1/websocket"
                    parts.queryItems = [URLQueryItem(name: "apikey", value: key), URLQueryItem(name: "vsn", value: "1.0.0")]
                    let connection = self.transport.webSocketTask(with: parts.url!)
                    self.socket = connection; connection.resume(); self.lastReply = Date()
                    let tables = ["posts", "comments", "likes", "comment_likes", "follows", "friend_requests", "notifications", "profiles"]
                    try await Self.send(connection, event: "phx_join", ref: "join", payload: [
                        "access_token": jwt,
                        "config": ["broadcast": ["self": false], "presence": ["enabled": false],
                                   "postgres_changes": tables.map { ["event": "*", "schema": "public", "table": $0] }]
                    ])
                    heartbeat = Task { [weak self] in
                        while !Task.isCancelled {
                            do {
                                try await Task.sleep(for: .seconds(20))
                                guard let self, run == self.generation else { return }
                                guard Date().timeIntervalSince(self.lastReply) < 55 else { throw URLError(.timedOut) }
                                let fresh = try await token()
                                try await Self.send(connection, event: "access_token", ref: UUID().uuidString, payload: ["access_token": fresh])
                                try await Self.send(connection, event: "heartbeat", ref: UUID().uuidString, payload: [:], topic: "phoenix")
                            } catch {
                                if !Task.isCancelled { connection.cancel(with: .goingAway, reason: nil) }
                                return
                            }
                        }
                    }
                    while !Task.isCancelled && run == self.generation {
                        let frame = try await connection.receive()
                        guard run == self.generation else { break }
                        self.lastReply = Date()
                        let data: Data
                        switch frame { case .data(let bytes): data = bytes; case .string(let text): data = Data(text.utf8); @unknown default: continue }
                        guard let message = try JSONSerialization.jsonObject(with: data) as? [String: Any], let event = message["event"] as? String else { continue }
                        let payload = message["payload"] as? [String: Any] ?? [:]
                        if event == "phx_error" || event == "phx_close" || (event == "system" && payload["status"] as? String == "error") { throw URLError(.cannotConnectToHost) }
                        if event == "phx_reply", message["ref"] as? String == "join" {
                            guard payload["status"] as? String == "ok" else { throw URLError(.userAuthenticationRequired) }
                            failures = 0; status("Live"); changed() // resync anything missed while offline
                        }
                        if event == "postgres_changes" { changed() }
                    }
                } catch { if !Task.isCancelled && run == self.generation { status("Offline · pull to refresh") } }
                heartbeat?.cancel()
                if run == self.generation { self.socket?.cancel(with: .goingAway, reason: nil); self.socket = nil }
                guard !Task.isCancelled, run == self.generation else { break }
                failures += 1
                do { try await Task.sleep(for: .seconds(min(30, pow(2, Double(min(failures, 5)))))) } catch { break }
            }
        }
    }
    private static func send(_ socket: URLSessionWebSocketTask, event: String, ref: String,
                             payload: [String: Any], topic: String = "realtime:smartbite-social") async throws {
        let message: [String: Any] = ["topic": topic, "event": event, "payload": payload, "ref": ref, "join_ref": "join"]
        let data = try JSONSerialization.data(withJSONObject: message)
        try await socket.send(.string(String(decoding: data, as: UTF8.self)))
    }
}
