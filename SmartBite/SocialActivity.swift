import Foundation

struct BiteFriendRequest: Decodable, Identifiable {
    let id: UUID
    let sender_id: UUID
    let recipient_id: UUID
    let status: String
    let created_at: String
    let sender: BiteProfile?
    let recipient: BiteProfile?
}
struct BiteNotification: Decodable, Identifiable {
    let id: UUID
    let actor_id: UUID
    let kind: String
    let post_id: UUID?
    let read_at: String?
    let created_at: String
    let actor: BiteProfile?
    var summary: String {
        switch kind {
        case "friend_request": return "sent you a friend request"
        case "friend_accepted": return "accepted your friend request"
        case "comment": return "commented on your post"
        case "comment_like": return "liked your comment"
        default: return "liked your post"
        }
    }
}
struct BiteNotificationPreferences: Codable {
    var likes = true
    var comments = true
}
