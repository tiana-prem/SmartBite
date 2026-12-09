import SwiftUI
import PhotosUI

struct SignInView: View {
    @EnvironmentObject var social: SocialStore
    @State private var email = ""
    @State private var password = ""
    @State private var signup = false
    @State private var recovering = false
    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 24) {
                    VStack(spacing: 2) {
                        Image("SmartBiteMark").resizable().scaledToFit().frame(width: 100, height: 100).accessibilityHidden(true)
                        Text("smartbite").font(.system(size: 30, weight: .bold, design: .rounded)).foregroundStyle(BiteStyle.green)
                    }
                    Text(signup ? "Create account" : "Sign in").font(BiteStyle.title)
                    VStack(spacing: 14) {
                        TextField("Email", text: $email).textContentType(.emailAddress).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled().biteField().accessibilityLabel("Email")
                        SecureField(signup ? "Password (8+ characters)" : "Password", text: $password).textContentType(signup ? .newPassword : .password).biteField().accessibilityLabel("Password")
                    }
                    Button {
                        Task { await social.perform { try await social.authenticate(email: email, password: password, signup: signup); password = "" } }
                    } label: {
                        HStack { Spacer(); if social.busy { ProgressView().tint(.white) }; Text(signup ? "Create account" : "Sign in"); Spacer() }
                    }.buttonStyle(BitePill()).disabled(social.busy || email.isEmpty || password.isEmpty || (signup && password.count < 8))
                    VStack(spacing: 16) {
                        if !signup { Button("Forgot password?") { recovering = true } }
                        Button(signup ? "Sign in" : "Create account") { signup.toggle(); password = "" }
                    }.font(.subheadline.weight(.medium)).disabled(social.busy)
                }
                .padding(.horizontal, 28).padding(.vertical, 32)
                .frame(maxWidth: 440)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }.scrollDismissesKeyboard(.interactively)
        }.background(BiteStyle.cream.ignoresSafeArea())
            .sheet(isPresented: $recovering) { PasswordRecoveryView(email: email).environmentObject(social) }
    }
}

struct AccountView: View {
    @EnvironmentObject var social: SocialStore
    @State private var avatarSelection: PhotosPickerItem?
    @State private var preparingAvatar = false
    @State private var username = ""
    @State private var bio = ""
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                BiteHeader(title: "Your account", subtitle: "A little about the cook behind the meals.")
                HStack(spacing: 14) { BiteAvatar(name: social.profile?.username ?? "You", path: social.profile?.avatar_path, size: 64); VStack(alignment: .leading, spacing: 4) { Text(social.profile.map { "@\($0.username)" } ?? "Make yourself at home").font(BiteStyle.heading); Text(social.email).font(.subheadline).foregroundStyle(.secondary) } }.frame(maxWidth: .infinity, alignment: .leading).biteCard()
                PhotosPicker(selection: $avatarSelection, matching: .images) {
                    Label(preparingAvatar ? "Saving photo…" : "Change profile photo", systemImage: "camera.fill")
                        .frame(maxWidth: .infinity)
                }.buttonStyle(BitePill()).disabled(preparingAvatar || social.busy || social.profile == nil)
                if social.profile == nil { Text("Save your username first, then add a photo.").font(.footnote).foregroundStyle(.secondary) }
                VStack(alignment: .leading, spacing: 10) {
                    Text("Username").font(.subheadline.bold())
                    TextField("Choose a username", text: $username).textInputAutocapitalization(.never).autocorrectionDisabled().biteField()
                    Text("3–24 letters, numbers, or underscores.").font(.footnote).foregroundStyle(.secondary)
                    Text("About you").font(.subheadline.bold()).padding(.top, 12)
                    TextField("What do you love to cook?", text: $bio, axis: .vertical).lineLimit(3...5).biteField()
                    Text("\(bio.count)/280 · Visible to signed-in members").font(.footnote).foregroundStyle(.secondary)
                }
                Button { Task { await social.perform { try await social.saveProfile(username: username, bio: bio); social.message = "Profile saved." } } } label: { Text(social.busy ? "Saving…" : "Save profile").frame(maxWidth: .infinity) }.buttonStyle(BitePill()).disabled(social.busy || bio.count > 280)
                Button("Sign out") { Task { await social.perform { try await social.signOut() } } }.font(.subheadline.bold()).frame(maxWidth: .infinity).padding().disabled(social.busy)
            }.padding(20)
        }.background(BiteStyle.cream).navigationBarTitleDisplayMode(.inline)
            .task(id: avatarSelection) {
                guard let selection = avatarSelection else { return }
                preparingAvatar = true
                defer { preparingAvatar = false }
                do {
                    guard let data = try await selection.loadTransferable(type: Data.self) else { throw PostPhotoError.unreadable }
                    let jpeg = try await Task.detached { try PostPhotoPreparation.jpeg(data) }.value
                    try Task.checkCancellation()
                    await social.perform { try await social.saveAvatar(jpeg) }
                } catch is CancellationError { }
                catch { social.message = "Couldn’t open this profile photo. Try another image." }
            }
            .onAppear { username = social.profile?.username ?? ""; bio = social.profile?.bio ?? "" }
    }
}
struct InlinePostComments: View {
    @EnvironmentObject private var social: SocialStore
    let post: BitePost
    let expanded: Bool
    private var draft: String { social.commentDrafts[post.id] ?? "" }
    @State private var sending = false
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        Group {
            if expanded {
                VStack(alignment: .leading, spacing: 14) {
                    Divider()
                    if post.comments.isEmpty {
                        Text("Be the first to comment.").font(.subheadline).foregroundStyle(.secondary)
                    }
                    ForEach(post.comments) { comment in
                        HStack(alignment: .top, spacing: 10) {
                            BiteAvatar(name: comment.profiles?.username ?? "member", path: comment.profiles?.avatar_path, size: 28)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("@\(comment.profiles?.username ?? "member")").font(.caption.bold())
                                Text(comment.body).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            let likes = comment.comment_likes ?? []
                            let liked = likes.contains { $0.user_id == social.userID }
                            Button {
                                Task {
                                    error = nil
                                    await social.perform {
                                        do { try await social.likeComment(comment, on: post.id) }
                                        catch { self.error = error.localizedDescription }
                                    }
                                }
                            } label: {
                                VStack(spacing: 3) {
                                    Image(systemName: liked ? "heart.fill" : "heart").font(.system(size: 16))
                                        .foregroundStyle(liked ? BiteStyle.green : Color.secondary)
                                    Text("\(likes.count)").font(.caption2).foregroundStyle(.secondary)
                                }.frame(width: 44, height: 44).contentShape(Rectangle())
                            }.buttonStyle(.plain).disabled(social.busy)
                                .accessibilityLabel(liked ? "Unlike comment" : "Like comment")
                                .accessibilityValue("\(likes.count) likes")
                        }
                    }
                    HStack(alignment: .bottom, spacing: 8) {
                        TextField("Add a comment…", text: Binding(get: { draft }, set: { social.commentDrafts[post.id] = $0 }), axis: .vertical)
                            .lineLimit(1...5).font(.subheadline).focused($focused)
                            .padding(12).background(BiteStyle.sage, in: RoundedRectangle(cornerRadius: 18))
                            .disabled(sending)
                        Button {
                            Task {
                                guard !sending, !social.busy else { return }
                                sending = true; error = nil
                                defer { sending = false }
                                await social.perform {
                                    do {
                                        try await social.comment(draft, on: post)
                                        social.commentDrafts[post.id] = ""; focused = false
                                    } catch { self.error = error.localizedDescription }
                                }
                            }
                        } label: {
                            Group {
                                if sending { ProgressView() }
                                else { Image(systemName: "arrow.up.circle.fill").font(.system(size: 28)) }
                            }.frame(width: 44, height: 44)
                        }.buttonStyle(.plain).accessibilityLabel("Send comment")
                            .disabled(sending || social.busy || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draft.count > 1000)
                    }
                    if draft.count > 900 {
                        Text("\(draft.count)/1000").font(.caption).foregroundStyle(draft.count > 1000 ? Color.red : Color.secondary)
                    }
                    if let error { Text(error).font(.footnote).foregroundStyle(.red) }
                }
            }
        }.onChange(of: expanded) { _, open in focused = open }
    }
}

