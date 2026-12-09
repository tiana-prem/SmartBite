import SwiftUI

struct SocialProfileView: View {
    @EnvironmentObject private var social: SocialStore
    let id: UUID
    @State private var member: BiteProfile?
    @State private var entries: [BitePost] = []
    @State private var loading = true
    @State private var error: String?
    private var canRead: Bool { id == social.userID || social.following.contains(id) }
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                if let member {
                    VStack(spacing: 12) {
                        BiteAvatar(name: member.username, path: member.avatar_path, size: 84)
                        Text("@\(member.username)").font(BiteStyle.title)
                        if !member.bio.isEmpty { Text(member.bio).font(.subheadline).multilineTextAlignment(.center) }
                        if canRead { Text("\(entries.count)\(entries.count == 100 ? "+" : "") posts").font(.caption).foregroundStyle(.secondary) }
                        FriendAction(person: member)
                    }.frame(maxWidth: .infinity).padding(20).background(.white, in: RoundedRectangle(cornerRadius: 18))
                        .overlay(RoundedRectangle(cornerRadius: 18).stroke(BiteStyle.green.opacity(0.10), lineWidth: 1))
                    if !canRead {
                        ContentUnavailableView("Friends-only posts", systemImage: "lock", description: Text("Connect with @\(member.username) to see their cooking."))
                    } else {
                        if entries.isEmpty && !loading { ContentUnavailableView("No posts yet", systemImage: "photo") }
                        ForEach(entries) { SocialPostCard(post: $0) }
                    }
                } else if !loading && error == nil { ContentUnavailableView("Profile unavailable", systemImage: "person.crop.circle") }
                if loading { ProgressView().frame(maxWidth: .infinity) }
                if let error { Text(error).font(.footnote); Button("Retry") { Task { await reload() } } }
            }.padding(20)
        }.background(SocialSurface.background).navigationTitle(id == social.userID ? "My profile" : "Profile").navigationBarTitleDisplayMode(.inline)
            .refreshable { await reload() }
            .task(id: social.socialRevision) { await reload() }
    }
    private func reload() async {
        loading = member == nil; error = nil
        do {
            let result = try await social.profilePage(id)
            try Task.checkCancellation()
            member = result.0; entries = result.1
        } catch is CancellationError { }
        catch { self.error = error.localizedDescription }
        loading = false
    }
}

struct SocialActivityView: View {
    @EnvironmentObject private var social: SocialStore
    var body: some View {
        List {
            Section {
                NavigationLink { NotificationSettingsView() } label: { Label("Notification settings", systemImage: "slider.horizontal.3") }.buttonStyle(SocialActionStyle(secondary: true))
                if social.unreadActivity > 0 { Button("Mark all as read") { Task { await social.perform { try await social.markRead() } } }.buttonStyle(SocialActionStyle(secondary: true)).disabled(social.busy) }
            }
            if social.notifications.isEmpty { ContentUnavailableView("You’re all caught up", systemImage: "bell", description: Text("Likes, comments, and friend requests appear here.")) }
            ForEach(social.notifications) { item in
                NavigationLink { ActivityDestination(item: item) } label: {
                    HStack(spacing: 12) {
                        BiteAvatar(name: item.actor?.username ?? "member", path: item.actor?.avatar_path)
                        VStack(alignment: .leading, spacing: 4) {
                            (Text("@\(item.actor?.username ?? "member") ").bold() + Text(item.summary)).font(.subheadline)
                            if let date = ISO8601DateFormatter.socialDate(item.created_at) { Text(date, style: .relative).font(.caption).foregroundStyle(.secondary) }
                        }
                        Spacer(minLength: 0)
                        if item.read_at == nil { Circle().fill(BiteStyle.green).frame(width: 8, height: 8).accessibilityLabel("Unread") }
                    }.padding(.vertical, 6)
                }
            }
        }.listStyle(.insetGrouped).scrollContentBackground(.hidden).background(SocialSurface.background).refreshable { await social.refreshFeed() }
    }
}
struct ActivityDestination: View {
    @EnvironmentObject private var social: SocialStore
    let item: BiteNotification
    var body: some View {
        Group {
            if let id = item.post_id { SocialPostPage(id: id) }
            else { SocialProfileView(id: item.actor_id) }
        }.task { do { try await social.markRead(item) } catch { social.feedError = "Couldn’t mark activity as read." } }
    }
}
struct SocialPostPage: View {
    @EnvironmentObject private var social: SocialStore
    let id: UUID
    @State private var post: BitePost?
    @State private var loading = true
    @State private var error: String?
    var body: some View {
        ScrollView {
            if let post { SocialPostCard(post: post).padding(20) }
            else if loading { ProgressView().padding() }
            else { ContentUnavailableView("Post unavailable", systemImage: "photo", description: Text(error ?? "It may have been removed or is no longer shared with you.")) }
        }.navigationTitle("Post").navigationBarTitleDisplayMode(.inline)
            .task(id: social.socialRevision) {
                do { post = try await social.fetchPost(id); social.expandedCommentIDs.insert(id) }
                catch { self.error = error.localizedDescription }
                loading = false
            }
    }
}
struct NotificationSettingsView: View {
    @EnvironmentObject private var social: SocialStore
    @State private var preferences = BiteNotificationPreferences()
    var body: some View {
        Form {
            Section("In-app activity") {
                Toggle("Likes on posts and comments", isOn: $preferences.likes)
                Toggle("Comments on my posts", isOn: $preferences.comments)
            }
            Section {
                Text("Friend requests always appear in Requests. These settings apply to new activity. Push notifications aren’t enabled yet.").font(.footnote).foregroundStyle(.secondary)
                Button("Save settings") { Task { await social.perform { try await social.savePreferences(preferences); social.message = "Notification settings saved." } } }.buttonStyle(SocialActionStyle()).disabled(social.busy || social.socialSetupNeeded)
            }
        }.navigationTitle("Notifications").navigationBarTitleDisplayMode(.inline)
            .onAppear { preferences = social.notificationPreferences }
    }
}
