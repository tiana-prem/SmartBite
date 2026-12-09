import SwiftUI

struct SocialFeedView: View {
    @EnvironmentObject private var social: SocialStore
    @State private var section = 0
    @State private var composing = false
    var body: some View {
        VStack(spacing: 12) {
            SocialSegments(labels: ["Feed", "Requests\(social.incomingRequests.isEmpty ? "" : " (\(social.incomingRequests.count))")", "Activity\(social.unreadActivity == 0 ? "" : " (\(social.unreadActivity))")"], selection: $section).padding(.horizontal, 20)
            if social.socialSetupNeeded {
                Text("Friend requests and activity aren’t available yet. Pull down to retry after backend setup.").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 20)
            }
            if section == 0 {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 20) {
                        if social.profile == nil {
                            NavigationLink { AccountView() } label: { Label("Set up your profile", systemImage: "person.crop.circle.badge.plus") }.buttonStyle(BitePill())
                        } else {
                            Button { composing = true } label: {
                                HStack { BiteAvatar(name: social.profile?.username ?? "You", path: social.profile?.avatar_path); Text("Share what you’re cooking").font(.subheadline); Spacer(); Image(systemName: "plus.square") }
                            }.buttonStyle(.plain).biteCard()
                        }
                        if let error = social.feedError { Text(error).font(.footnote).foregroundStyle(.secondary) }
                        if social.loadingFeed { ProgressView("Loading your feed…").frame(maxWidth: .infinity) }
                        if social.posts.isEmpty && !social.loadingFeed {
                            ContentUnavailableView("Your cooking circle", systemImage: "person.2", description: Text("Find friends and share your first meal."))
                            NavigationLink("Find friends") { FindFriendsView() }.buttonStyle(BitePill())
                        }
                        ForEach(social.posts.filter { $0.image_path != nil }) { SocialPostCard(post: $0) }
                        if social.posts.count >= 100 { Text("Showing the latest 100 posts.").font(.caption).foregroundStyle(.secondary) }
                    }.padding(20)
                }.refreshable { await social.refreshFeed() }
            } else if section == 1 { FriendRequestsView() }
            else { SocialActivityView() }
        }.background(SocialSurface.background).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { NavigationLink { FindFriendsView() } label: { Image(systemName: "person.badge.plus") }.accessibilityLabel("Find friends") }
                ToolbarItem(placement: .topBarTrailing) {
                    if let id = social.userID { NavigationLink { SocialProfileView(id: id) } label: { Image(systemName: "person.crop.circle").font(.title2) }.accessibilityLabel("My profile") }
                }
            }
            .sheet(isPresented: $composing) { NavigationStack { CreatePostView { section = 0 } }.presentationDragIndicator(.visible) }
            .task { await social.refreshFeed() }
    }
}

struct SocialPostCard: View {
    @EnvironmentObject private var social: SocialStore
    let post: BitePost
    @State private var deleting = false
    private var current: BitePost { social.posts.first { $0.id == post.id } ?? post }
    private var expanded: Bool { social.expandedCommentIDs.contains(post.id) }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                NavigationLink { SocialProfileView(id: current.user_id) } label: {
                    HStack(spacing: 10) {
                        BiteAvatar(name: current.profiles?.username ?? "member", path: current.profiles?.avatar_path)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("@\(current.profiles?.username ?? "member")").font(.subheadline.bold())
                            if let date = ISO8601DateFormatter.socialDate(current.created_at) { SocialPostTimestamp(date: date).font(.caption2).foregroundStyle(.secondary) }
                        }
                    }
                }.buttonStyle(.plain)
                Spacer()
                if current.user_id == social.userID {
                    Button { deleting = true } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44) }.accessibilityLabel("Post options")
                }
            }
            if let path = current.image_path { PostPhotoView(path: path) }
            Text(current.body).font(.subheadline).fixedSize(horizontal: false, vertical: true)
            PostRecipeLink(post: current)
            HStack {
                let liked = current.likes.contains { $0.user_id == social.userID }
                Button { Task { await social.perform { try await social.like(current) } } } label: {
                    Label("\(current.likes.count)", systemImage: liked ? "heart.fill" : "heart").font(.subheadline).frame(minWidth: 44, minHeight: 44)
                }.foregroundStyle(liked ? BiteStyle.green : BiteStyle.ink).buttonStyle(.plain).disabled(social.busy).accessibilityLabel(liked ? "Unlike post" : "Like post")
                Button {
                    if expanded { social.expandedCommentIDs.remove(post.id) } else { social.expandedCommentIDs.insert(post.id) }
                } label: { Label("\(current.comments.count)", systemImage: "bubble.right").font(.subheadline).frame(minWidth: 44, minHeight: 44) }.buttonStyle(.plain).accessibilityLabel("Comments")
                Spacer()
            }
            InlinePostComments(post: current, expanded: expanded)
        }.biteCard()
            .confirmationDialog("Delete this post?", isPresented: $deleting, titleVisibility: .visible) {
                Button("Delete post", role: .destructive) { Task { await social.perform { try await social.delete(current) } } }
                Button("Cancel", role: .cancel) { }
            }
    }
}
extension ISO8601DateFormatter {
    static func socialDate(_ value: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: value) ?? ISO8601DateFormatter().date(from: value)
    }
}

struct FriendAction: View {
    @EnvironmentObject private var social: SocialStore
    let person: BiteProfile
    @State private var removing = false
    var body: some View {
        Group {
            if person.id == social.userID { NavigationLink { AccountView() } label: { Label("Edit profile", systemImage: "pencil") }.buttonStyle(SocialActionStyle()) }
            else if let incoming = social.incomingRequests.first(where: { $0.sender_id == person.id }) {
                HStack {
                    Button("Accept") { Task { await social.perform { try await social.respond(incoming, accept: true) } } }.buttonStyle(SocialActionStyle())
                    Button("Decline", role: .destructive) { Task { await social.perform { try await social.respond(incoming, accept: false) } } }.buttonStyle(SocialActionStyle(secondary: true))
                }
            } else if let outgoing = social.outgoingRequests.first(where: { $0.recipient_id == person.id }) {
                Button("Requested · Cancel") { Task { await social.perform { try await social.cancel(outgoing) } } }.buttonStyle(SocialActionStyle(secondary: true))
            } else if social.following.contains(person.id) {
                Button { removing = true } label: { Label("Friends", systemImage: "checkmark") }.buttonStyle(SocialActionStyle(secondary: true)).accessibilityHint("Manage this friendship")
            } else {
                Button("Add friend") { Task { await social.perform { try await social.requestFriend(person) } } }.buttonStyle(SocialActionStyle())
            }
        }.font(.subheadline.bold()).disabled(social.busy || (social.socialSetupNeeded && person.id != social.userID))
            .confirmationDialog("Remove @\(person.username) from friends?", isPresented: $removing, titleVisibility: .visible) {
                Button("Remove friend", role: .destructive) { Task { await social.perform { try await social.removeFriend(person) } } }
            }
    }
}
struct FindFriendsView: View {
    @EnvironmentObject private var social: SocialStore
    @State private var query = ""
    @State private var searched = false
    var body: some View {
        List {
            Section {
                HStack {
                    TextField("Search username", text: $query).textInputAutocapitalization(.never).autocorrectionDisabled().onSubmit(search)
                    Button("Search", action: search).buttonStyle(SocialActionStyle()).disabled(query.count < 3 || social.busy)
                }
            }
            if searched && social.people.isEmpty { Text("No matching members.").foregroundStyle(.secondary) }
            ForEach(social.people.filter { $0.id != social.userID }) { person in
                VStack(alignment: .leading, spacing: 12) {
                    NavigationLink { SocialProfileView(id: person.id) } label: {
                        HStack { BiteAvatar(name: person.username, path: person.avatar_path); Text("@\(person.username)") }
                    }
                    FriendAction(person: person)
                }.padding(.vertical, 6)
            }
            Section("Your friends") {
                ForEach(social.friends) { person in
                    NavigationLink { SocialProfileView(id: person.id) } label: {
                        HStack { BiteAvatar(name: person.username, path: person.avatar_path); Text("@\(person.username)") }
                    }
                }
            }
            Section { Text("New friends must accept your request before you can see each other’s posts.").font(.footnote) }
        }.listStyle(.insetGrouped).scrollContentBackground(.hidden).background(SocialSurface.background).navigationTitle("Find friends").navigationBarTitleDisplayMode(.inline)
    }
    private func search() { Task { await social.perform { try await social.search(query); searched = true } } }
}
struct FriendRequestsView: View {
    @EnvironmentObject private var social: SocialStore
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 14) {
                    Label("Grow your cooking circle", systemImage: "person.2.fill")
                        .font(.headline).foregroundStyle(BiteStyle.green)
                    Text("Find friends and see what’s cooking.").font(.subheadline).foregroundStyle(.secondary)
                    NavigationLink { FindFriendsView() } label: {
                        Label("Find friends", systemImage: "person.badge.plus").frame(maxWidth: .infinity)
                    }.buttonStyle(SocialActionStyle())
                }.padding(18).background(BiteStyle.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
                requestSection("Received", icon: "tray.and.arrow.down", items: social.incomingRequests, incoming: true)
                requestSection("Sent", icon: "paperplane", items: social.outgoingRequests, incoming: false)
            }.padding(20)
        }.background(SocialSurface.background).refreshable { await social.refreshFeed() }
    }
    private func requestSection(_ title: String, icon: String, items: [BiteFriendRequest], incoming: Bool) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label(title, systemImage: icon).font(.headline)
                Spacer()
                Text("\(items.count)").font(.caption.bold()).foregroundStyle(BiteStyle.green)
                    .padding(.horizontal, 10).padding(.vertical, 5).background(BiteStyle.green.opacity(0.08), in: Capsule())
            }
            if items.isEmpty {
                Text(incoming ? "New friend requests will appear here." : "Requests you send will appear here.")
                    .font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
            }
            ForEach(items) { item in
                if let person = incoming ? item.sender : item.recipient {
                    if item.id != items.first?.id { Divider() }
                    VStack(alignment: .leading, spacing: 14) {
                        NavigationLink { SocialProfileView(id: person.id) } label: {
                            HStack(spacing: 12) {
                                BiteAvatar(name: person.username, path: person.avatar_path, size: 44)
                                Text("@\(person.username)").font(.subheadline.bold())
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        FriendAction(person: person)
                    }
                }
            }
        }.padding(18).background(.white, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(BiteStyle.green.opacity(0.10), lineWidth: 1))
    }
}
