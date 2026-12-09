import SwiftUI

struct RecipeResultsView: View {
    let ingredients: [String]
    @EnvironmentObject private var store: SmartBiteStore
    @EnvironmentObject private var social: SocialStore
    @State private var recipes: [Recipe] = []
    @State private var nextPages: [URL] = []
    @State private var pendingQueries: [String] = []
    @State private var dishEntry = ""
    @State private var dishQuery = ""
    @State private var filters = RecipeFilters()
    @State private var loading = false
    @State private var error: String?
    @State private var recipeTab = 0
    @State private var showSimilar = false
    private var savedTab: Bool { recipeTab == 2 }
    @State private var revision = UUID()
    @State private var completedSearchID: String?
    private var matches: [RecipeMatch] { RecipeRanking.matches(recipes.filter { !dishQuery.isEmpty || RecipeDiscovery.isDish($0) }, pantry: ingredients) }
    private var eligibleMatches: [RecipeMatch] { recipeTab == 1 ? matches.filter { $0.missing.isEmpty } : matches }
    private var displayedMatches: [RecipeMatch] {
        showSimilar || !dishQuery.isEmpty ? eligibleMatches : RecipeDiscovery.variedMatches(eligibleMatches)
    }
    private var searchID: String { ingredients.joined(separator: ",") + dishQuery + revision.uuidString }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                BiteHeader(title: "Recipes")
                BiteSegments(labels: ["Meals", "Can make", "Saved"], selection: $recipeTab)
                if savedTab {
                    if store.saved.isEmpty { empty("No saved recipes", icon: "bookmark", detail: "Tap a bookmark to save a recipe.") }
                    LazyVStack(spacing: 14) {
                        ForEach(store.saved) { bookmark in
                            SavedRecipeCard(bookmark: bookmark)
                        }
                    }

                } else {
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("Search a dish", text: $dishEntry)
                            .submitLabel(.search).onSubmit(submitDish)
                        if !dishEntry.isEmpty || !dishQuery.isEmpty {
                            Button { dishEntry = ""; submitDish() } label: { Image(systemName: "xmark.circle.fill") }
                                .accessibilityLabel("Clear dish search")
                        }
                        Button(action: submitDish) { Image(systemName: "magnifyingglass.circle.fill") }
                            .accessibilityLabel("Search recipes")
                    }.padding(12).background(BiteStyle.sage, in: RoundedRectangle(cornerRadius: 10))
                    filterBar
                    if ingredients.isEmpty { empty("Your fridge is empty", icon: "refrigerator", detail: "Add ingredients to find recipes.") }
                    else {
                        HStack {
                            Text(dishQuery.isEmpty ? "From your fridge" : dishQuery).font(BiteStyle.heading)
                            Spacer()
                            Text("\(displayedMatches.count) results").font(.caption).foregroundStyle(.secondary)
                        }
                        if let error {
                            VStack(alignment: .leading, spacing: 14) {
                                Text(recipes.isEmpty ? "Couldn’t load recipes" : "More recipes couldn’t load").font(BiteStyle.heading)
                                Text(error).font(.subheadline).foregroundStyle(.secondary)
                                HStack {
                                    Button("Retry") { Task { await search(more: true) } }.disabled(loading)
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading).biteCard()
                        }
                        ForEach(Array(displayedMatches.enumerated()), id: \.element.id) { index, match in
                            if recipeTab == 0 && (index == 0 || (displayedMatches[index - 1].missing.isEmpty && !match.missing.isEmpty)) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(match.missing.isEmpty ? "Ready with your ingredients" : "Closest meals").font(BiteStyle.heading)
                                    if !match.missing.isEmpty {
                                        Text("These need additional ingredients, listed on each card.").font(.caption).foregroundStyle(.secondary)
                                    }
                                }.frame(maxWidth: .infinity, alignment: .leading)
                            }
                            RecipeCard(match: match, featured: index == 0)
                        }
                        if dishQuery.isEmpty && (showSimilar || displayedMatches.count < eligibleMatches.count) {
                            Button(showSimilar ? "Show fewer similar recipes" : "Show all versions (\(eligibleMatches.count - displayedMatches.count) more)") { showSimilar.toggle() }.font(.subheadline)
                        }
                        if loading { ProgressView("Finding meals… Results appear as they load.").frame(maxWidth: .infinity).padding() }
                        if !loading && error == nil && displayedMatches.isEmpty {
                            empty(recipeTab == 1 ? "No meals with every ingredient yet" : "No matching meals found yet", icon: "fork.knife", detail: recipeTab == 1 ? "Meals shows the closest options and exactly what’s missing. Salt, oil, and other staples only count if you add them." : "Try fewer filters or search for a dish. You can also continue searching below.")
                            if recipeTab == 1 && !matches.isEmpty { Button("See closest meals") { recipeTab = 0 }.buttonStyle(BitePill()).frame(maxWidth: .infinity, alignment: .center) }
                        }
                        if !loading && error == nil && (!pendingQueries.isEmpty || !nextPages.isEmpty) {
                            Button("Find more meals") { Task { await search(more: true) } }
                                .buttonStyle(BitePill()).frame(maxWidth: .infinity)
                        }
                        Text("Checks ingredient availability, not quantities. Results come from recipes found so far; more searches may find more matches.").font(.caption).foregroundStyle(.secondary)
                    }
                    EdamamAttribution()
                }
            }.padding(20)
        }
        .background(BiteStyle.cream)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: searchID) { if completedSearchID != searchID { await search() } }
    }
    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(["Diet", "Time", "Cuisine", "Meal", "Allergies"], id: \.self) { title in
                    Menu {
                        RecipeFilterMenu(category: title, filters: $filters) { revision = UUID() }
                    } label: {
                        HStack(spacing: 6) { Text(filterLabel(title)); Image(systemName: "chevron.down").font(.caption2) }
                            .font(.subheadline.weight(.medium)).padding(.horizontal, 14).padding(.vertical, 11)
                            .background(BiteStyle.sage, in: Capsule())
                    }
                }
                if filters.active { Button("Reset") { filters = RecipeFilters(); revision = UUID() } }
            }
        }
    }
    private func filterLabel(_ title: String) -> String {
        switch title {
        case "Time": return filters.minutes == 0 ? title : "≤ \(filters.minutes) min"
        case "Cuisine": return filters.cuisine.isEmpty ? title : filters.cuisine.capitalized
        case "Meal": return filters.meal.isEmpty ? title : filters.meal.capitalized
        case "Diet":
            let count = filters.health.intersection(["vegan", "vegetarian", "paleo", "keto-friendly", "kosher"]).count + (filters.diet.isEmpty ? 0 : 1)
            return count == 0 ? title : "Diet · \(count)"
        default:
            let count = filters.health.subtracting(["vegan", "vegetarian", "paleo", "keto-friendly", "kosher"]).count
            return count == 0 ? title : "Allergies · \(count)"
        }
    }
    private func empty(_ title: String, icon: String, detail: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.largeTitle)
            Text(title).font(.headline)
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity).padding(.vertical, 40)
    }
    private func submitDish() {
        dishQuery = dishEntry.trimmingCharacters(in: .whitespacesAndNewlines)
        revision = UUID()
    }
    private func search(more: Bool = false) async {
        if more && loading { return }
        guard !ingredients.isEmpty else { recipes = []; nextPages = []; pendingQueries = []; loading = false; return }
        let requestID = searchID
        loading = true; error = nil
        if !more {
            recipes = StarterRecipes.matching(pantry: ingredients, dish: dishQuery, filters: filters); nextPages = []
            store.recentRecipeLinks = recipes.map { SmartBiteStore.Bookmark(id: $0.id, name: $0.name) }
            pendingQueries = RecipeDiscovery.queries(pantry: ingredients, dish: dishQuery)
        }
        // Cover the pantry automatically instead of stopping after three dish guesses.
        // Remaining combinations are resumable, ahead of provider pagination.
        let budget = RecipeDiscovery.requestBudget(pantry: ingredients, dish: dishQuery, more: more)
        let queryBatch = Array(pendingQueries.prefix(budget))
        let page = queryBatch.isEmpty ? nextPages.first : nil
        let queries = page == nil ? queryBatch : [dishQuery]
        do {
            for query in queries {
                try Task.checkCancellation()
                guard requestID == searchID else { return }
                let result = try await EdamamProvider(social: social).search(query: query, filters: filters, next: page)
                try Task.checkCancellation()
                guard requestID == searchID else { return }
                var seen = Set(recipes.map(\.id))
                recipes += result.recipes.filter { seen.insert($0.id).inserted }
                store.recentRecipeLinks = recipes.map { SmartBiteStore.Bookmark(id: $0.id, name: $0.name) }
                if page != nil { nextPages.removeFirst() }
                else { pendingQueries.removeFirst() }
                if let next = result.next { nextPages.append(next) }
            }
            completedSearchID = requestID
            loading = false
        } catch {
            guard !Task.isCancelled, requestID == searchID else { return }
            // Retain successful batches and leave the failed query queued for retry.
            completedSearchID = requestID
            self.error = error.localizedDescription
            loading = false
        }
    }

}

struct RecipeCard: View {
    let match: RecipeMatch
    let featured: Bool
    @EnvironmentObject private var store: SmartBiteStore
    @EnvironmentObject private var social: SocialStore
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NavigationLink { RecipeDetailView(recipe: match.recipe) } label: { RecipePhoto(url: match.recipe.imageURL).frame(height: 180).clipped().clipShape(RoundedRectangle(cornerRadius: 12)) }
            HStack(alignment: .top, spacing: 4) {
                NavigationLink { RecipeDetailView(recipe: match.recipe) } label: { summary }
                saveButton
            }.padding(14)
        }.background(Color(red: 0.97, green: 0.98, blue: 0.97), in: RoundedRectangle(cornerRadius: 16))
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(BiteStyle.green.opacity(0.20), lineWidth: 1))
    }
    private var saveButton: some View {
        Button { store.toggle(match.recipe) } label: {
            Image(systemName: store.contains(match.id) ? "bookmark.fill" : "bookmark")
                .frame(width: 44, height: 44).background(BiteStyle.card, in: RoundedRectangle(cornerRadius: 10))
        }.accessibilityLabel(store.contains(match.id) ? "Unsave recipe" : "Save recipe")
    }
    private var summary: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(match.recipe.name).font(BiteStyle.heading).foregroundStyle(BiteStyle.ink).multilineTextAlignment(.leading)
            HStack(spacing: 8) {
                if let minutes = match.recipe.minutes { Label("\(minutes) min", systemImage: "clock") }
                if featured { Text(match.recipe.category) }
            }.font(.caption).foregroundStyle(.secondary)
            Text(match.missing.isEmpty ? "You have all \(match.usedCount)" : "\(match.usedCount) on hand · Missing: \(match.missing.joined(separator: ", "))")
                .font(.caption.weight(.medium)).foregroundStyle(BiteStyle.green)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct RecipePhoto: View {
    let url: URL?
    var body: some View {
        AsyncImage(url: url) { phase in
            if let image = phase.image { image.resizable().scaledToFill() }
            else {
                BiteStyle.sage.overlay {
                    VStack(spacing: 8) {
                        Image(systemName: "photo").font(.title2)
                        Text(phase.error == nil && url != nil ? "Loading photo…" : "Photo unavailable").font(.caption)
                    }.foregroundStyle(.secondary)
                }
            }
        }.accessibilityHidden(true)
    }
}

struct SavedRecipeCard: View {
    let bookmark: SmartBiteStore.Bookmark
    @EnvironmentObject private var store: SmartBiteStore
    @EnvironmentObject private var social: SocialStore
    @State private var recipe: Recipe?
    @State private var failed = false
    @State private var retry = 0

    var body: some View {
        Group {
            if let recipe {
                let names = Set(recipe.ingredients.map { IngredientNames.matchingKey($0.name) })
                let pantry = Set(store.pantry.map(IngredientNames.matchingKey))
                RecipeCard(match: RecipeMatch(recipe: recipe, missing: names.subtracting(pantry).sorted(), usedCount: names.intersection(pantry).count), featured: false)
            } else {
                HStack(spacing: 14) {
                    RoundedRectangle(cornerRadius: 16).fill(BiteStyle.sage)
                        .frame(width: 96, height: 110)
                        .overlay { if !failed { ProgressView() } else { Image(systemName: "fork.knife") } }
                    VStack(alignment: .leading, spacing: 8) {
                        NavigationLink { SavedRecipeView(id: bookmark.id) } label: {
                            Text(bookmark.name).font(BiteStyle.heading).foregroundStyle(BiteStyle.ink)
                        }
                        if failed { Button("Retry") { retry += 1 }.font(.caption) }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    Button { store.saved.removeAll { $0.id == bookmark.id } } label: {
                        Image(systemName: "bookmark.fill").frame(width: 44, height: 44)
                    }.accessibilityLabel("Unsave recipe")
                }.padding(12).background(BiteStyle.card, in: RoundedRectangle(cornerRadius: 24))
            }
        }.task(id: retry) {
            if let starter = StarterRecipes.recipe(id: bookmark.id) { recipe = starter; return }
            if let cached = store.recipeDetails[bookmark.id] { recipe = cached; return }
            failed = false
            do {
                let loaded = try await EdamamProvider(social: social).detail(uri: bookmark.id)
                try Task.checkCancellation()
                store.recipeDetails[bookmark.id] = loaded
                recipe = loaded
            } catch { if !Task.isCancelled { failed = true } }
        }
    }
}
