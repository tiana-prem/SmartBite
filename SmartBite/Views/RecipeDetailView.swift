import SwiftUI
import SafariServices

struct RecipeDetailView: View {
    let recipe: Recipe
    @EnvironmentObject private var store: SmartBiteStore
    @State private var browser = false
    private var available: Set<String> { Set(store.pantry.map(IngredientNames.normalize)) }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                RecipePhoto(url: recipe.imageURL).frame(height: 280).clipped().clipShape(RoundedRectangle(cornerRadius: 24))
                VStack(alignment: .leading, spacing: 10) {
                    Text(recipe.name).font(BiteStyle.title).foregroundStyle(BiteStyle.ink)
                    Text(recipe.publisher).font(.subheadline).foregroundStyle(.secondary)
                    if let minutes = recipe.minutes { Label("\(minutes) min", systemImage: "clock").font(.subheadline) }
                }
                Text("Ingredients").font(BiteStyle.heading)
                VStack(spacing: 16) {
                    ForEach(Array(recipe.ingredients.enumerated()), id: \.offset) { _, ingredient in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: IngredientNames.isAvailable(ingredient.name, pantry: available) ? "checkmark.circle.fill" : "circle").foregroundStyle(BiteStyle.green)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(ingredient.measure.isEmpty ? ingredient.name : ingredient.measure)
                                if !available.contains(IngredientNames.normalize(ingredient.name)), IngredientNames.isAvailable(ingredient.name, pantry: available), let equivalent = available.sorted().first(where: { IngredientNames.matchingKey($0) == IngredientNames.matchingKey(ingredient.name) }) {
                                    Text("On hand: \(equivalent) · close equivalent").font(.caption).foregroundStyle(BiteStyle.green)
                                }
                                if !IngredientNames.isAvailable(ingredient.name, pantry: available), let substitute = IngredientNames.substitute(for: ingredient.name, pantry: available) {
                                    Text("Possible swap: \(substitute). Check the recipe.").font(.caption).foregroundStyle(.secondary)
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }.padding(20).background(BiteStyle.card, in: RoundedRectangle(cornerRadius: 22))
                if recipe.providerName == "SmartBite" {
                    Text("Directions · serves 4").font(BiteStyle.heading)
                    Text(recipe.instructions).font(.body)
                }
                if recipe.sourceURL != nil {
                    Button { browser = true } label: {
                        Text(recipe.providerName == "SmartBite" ? "View original inspiration" : "View instructions").frame(maxWidth: .infinity)
                            .fontWeight(.semibold).padding(18).foregroundStyle(.white).background(BiteStyle.green, in: Capsule())
                    }
                } else { Text("Instructions are unavailable for this recipe.").foregroundStyle(.secondary) }
                if recipe.providerName == "Edamam" { EdamamAttribution() }
            }.padding(20)
        }.background(BiteStyle.cream)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) {
                Button { store.toggle(recipe) } label: { Image(systemName: store.contains(recipe.id) ? "bookmark.fill" : "bookmark") }
                    .accessibilityLabel(store.contains(recipe.id) ? "Unsave recipe" : "Save recipe")
            } }
            .sheet(isPresented: $browser) { if let url = recipe.sourceURL { RecipeBrowser(url: url).ignoresSafeArea() } }
    }
}

struct RecipeBrowser: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        let controller = SFSafariViewController(url: url)
        controller.preferredControlTintColor = UIColor(BiteStyle.green)
        controller.dismissButtonStyle = .close
        return controller
    }
    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}

struct SavedRecipeView: View {
    @EnvironmentObject private var social: SocialStore
    let id: String
    @State private var recipe: Recipe?
    @State private var error: String?
    @State private var attempt = UUID()
    var body: some View {
        Group {
            if let recipe { RecipeDetailView(recipe: recipe) }
            else if let error { VStack(spacing: 16) { Text(error); Button("Retry") { attempt = UUID() } }.padding() }
            else { ProgressView("Loading recipe…") }
        }.task(id: attempt) {
            error = nil
            do {
                if let starter = StarterRecipes.recipe(id: id) { recipe = starter }
                else { recipe = try await EdamamProvider(social: social).detail(uri: id) }
            }
            catch { self.error = error.localizedDescription }
        }
    }
}

struct EdamamAttribution: View {
    var body: some View {
        Link(destination: URL(string: "https://www.edamam.com")!) {
            AsyncImage(url: URL(string: "https://developer.edamam.com/images/white.png")) { image in
                image.resizable().scaledToFit()
            } placeholder: { Text("Powered by Edamam").font(.caption) }
            .frame(width: 150, height: 36)
        }.frame(maxWidth: .infinity).accessibilityLabel("Powered by Edamam")
    }
}
