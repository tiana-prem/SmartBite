import SwiftUI
import PhotosUI

struct CreatePostView: View {
    @EnvironmentObject private var social: SocialStore
    @EnvironmentObject private var store: SmartBiteStore
    @Environment(\.dismiss) private var dismiss
    var published: () -> Void
    @State private var selection: PhotosPickerItem?
    @State private var photo: Data?
    @State private var preparing = false
    @State private var caption = ""
    @State private var draftID = UUID()
    @State private var linkedRecipe: SmartBiteStore.Bookmark?
    @State private var choosingRecipe = false
    @State private var discard = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    BiteAvatar(name: social.profile?.username ?? "You", path: social.profile?.avatar_path)
                    Text("@\(social.profile?.username ?? "you")").font(.headline)
                }
                PhotosPicker(selection: $selection, matching: .images) {
                    VStack(spacing: 12) {
                        if let photo, let image = UIImage(data: photo) {
                            Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 300)
                            Label("Change photo", systemImage: "photo.on.rectangle")
                        } else {
                            Image(systemName: "photo.badge.plus").font(.system(size: 36))
                            Text("Add a photo").font(.headline)
                            Text("One photo per post").font(.caption).foregroundStyle(.secondary)
                        }
                        if preparing { ProgressView() }
                    }.frame(maxWidth: .infinity).padding(.vertical, 28)
                        .background(BiteStyle.green.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(BiteStyle.green.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [6])))
                }.disabled(preparing || social.busy)
                if photo != nil { Button("Remove photo", role: .destructive) { photo = nil; selection = nil; draftID = UUID() }.disabled(social.busy) }
                TextField("Write a caption…", text: $caption, axis: .vertical).lineLimit(3...8).biteField().disabled(social.busy)
                Text("\(caption.count)/2000").font(.caption).foregroundStyle(.secondary)
                if let linkedRecipe {
                    HStack {
                        Label(linkedRecipe.name, systemImage: "fork.knife").font(.subheadline.bold())
                        Spacer()
                        Button { self.linkedRecipe = nil } label: { Image(systemName: "xmark.circle.fill") }.accessibilityLabel("Remove linked recipe")
                    }.biteField().disabled(social.busy)
                }
                Button { choosingRecipe = true } label: {
                    Label(linkedRecipe == nil ? "Link a recipe" : "Change linked recipe", systemImage: "link").frame(maxWidth: .infinity)
                }.padding(14).background(BiteStyle.sage, in: RoundedRectangle(cornerRadius: 10)).disabled(social.busy)
                if let error { Text(error).font(.footnote).foregroundStyle(.red) }
                Button {
                    Task {
                        guard let photo else { return }
                        error = nil
                        await social.perform {
                            do {
                                try await social.publish(caption, image: photo, postID: draftID, recipe: linkedRecipe)
                                published(); dismiss()
                            } catch { self.error = error.localizedDescription }
                        }
                    }
                } label: {
                    HStack { if social.busy { ProgressView().tint(.white) }; Text(social.busy ? "Sharing…" : "Share post") }.frame(maxWidth: .infinity)
                }.buttonStyle(BitePill()).disabled(social.busy || preparing || photo == nil || caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || caption.count > 2000)
            }.padding(20)
        }.navigationTitle("Create post").navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(photo != nil || !caption.isEmpty || social.busy)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { if photo != nil || !caption.isEmpty { discard = true } else { dismiss() } }.disabled(social.busy) } }
            .confirmationDialog("Discard this draft?", isPresented: $discard) { Button("Discard", role: .destructive) { dismiss() } }
            .sheet(isPresented: $choosingRecipe) { NavigationStack { PostRecipePicker { linkedRecipe = $0 } } }
            .task(id: selection) {
                guard let selection else { return }
                preparing = true
                defer { preparing = false }
                do {
                    guard let data = try await selection.loadTransferable(type: Data.self) else { throw PostPhotoError.unreadable }
                    let jpeg = try await Task.detached { try PostPhotoPreparation.jpeg(data) }.value
                    try Task.checkCancellation()
                    photo = jpeg; draftID = UUID()
                } catch is CancellationError { }
                catch { self.error = "Couldn’t open this photo. Please choose another image." }
            }
    }
}

struct PostRecipePicker: View {
    @EnvironmentObject private var store: SmartBiteStore
    @Environment(\.dismiss) private var dismiss
    var choose: (SmartBiteStore.Bookmark) -> Void
    @State private var query = ""
    private var choices: [SmartBiteStore.Bookmark] {
        var seen = Set<String>()
        return (store.saved + store.recentRecipeLinks).filter { seen.insert($0.id).inserted }
            .filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
    }
    var body: some View {
        List {
            if choices.isEmpty {
                ContentUnavailableView("No recipes to link", systemImage: "fork.knife", description: Text("Find or save a recipe in the Recipes tab, then choose it here."))
            }
            ForEach(choices) { recipe in
                Button { choose(recipe); dismiss() } label: {
                    HStack { Image(systemName: store.contains(recipe.id) ? "bookmark.fill" : "fork.knife"); Text(recipe.name); Spacer(); Image(systemName: "plus.circle") }
                }.padding(.vertical, 8)
            }
        }.searchable(text: $query, prompt: "Search saved and recent recipes")
            .navigationTitle("Link a recipe").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
    }
}

struct PostRecipeLink: View {
    let post: BitePost
    var body: some View {
        if let id = post.recipe_id, let name = post.recipe_name {
            NavigationLink { SavedRecipeView(id: id) } label: {
                HStack(spacing: 12) {
                    Image(systemName: "fork.knife")
                    VStack(alignment: .leading, spacing: 3) { Text("Linked recipe").font(.caption); Text(name).font(.subheadline.bold()) }
                    Spacer(); Image(systemName: "chevron.right")
                }.padding(14).background(BiteStyle.green.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
            }
        }
    }
}
