import Foundation

struct RecipeFilters: Equatable {
    var health: Set<String> = []
    var diet = ""
    var cuisine = ""
    var meal = ""
    var minutes = 0
    var active: Bool { !health.isEmpty || !diet.isEmpty || !cuisine.isEmpty || !meal.isEmpty || minutes > 0 }
    var query: [URLQueryItem] {
        var items = health.sorted().map { URLQueryItem(name: "health", value: $0) }
        for (name, value) in [("diet", diet), ("cuisineType", cuisine.capitalized), ("mealType", meal.capitalized), ("time", minutes > 0 ? "1-\(minutes)" : "")] where !value.isEmpty {
            items.append(URLQueryItem(name: name, value: value))
        }
        return items
    }
}

@MainActor
struct EdamamProvider {
    let social: SocialStore
    struct Page: Decodable {
        let hits: [Hit]
        let _links: Links?
    }
    struct Links: Decodable { let next: Link? }
    struct Link: Decodable { let href: String }
    struct Hit: Decodable { let recipe: Item }
    struct Item: Decodable {
        let uri: String
        let label: String
        let image: String?
        let url: String?
        let source: String?
        let totalTime: Double?
        let ingredientLines: [String]
        let ingredients: [Food]?
        let cuisineType: [String]?
        let dishType: [String]?
        struct Food: Decodable { let food: String?; let text: String? }
        var recipe: Recipe {
            var result = Recipe(id: uri, name: label, category: cuisineType?.first?.capitalized ?? "", imageURL: URL(string: image ?? ""), sourceURL: Self.safeURL(url), instructions: "", ingredients: ingredientLines.enumerated().map { index, line in
                let food = ingredients.flatMap { index < $0.count ? $0[index].food : nil }
                return .init(name: food ?? IngredientNames.fromLine(line), measure: line)
            }, providerName: "Edamam")
            result.minutes = totalTime.flatMap { $0 > 0 ? Int($0.rounded(.up)) : nil }
            result.publisher = source ?? "Original recipe"
            result.dishTypes = dishType ?? []
            return result
        }
        static func safeURL(_ value: String?) -> URL? {
            guard let value, let url = URL(string: value), ["https", "http"].contains(url.scheme?.lowercased() ?? "") else { return nil }
            return url
        }
    }
    func search(query: String, filters: RecipeFilters, next: URL? = nil) async throws -> (recipes: [Recipe], next: URL?) {
        var parts = URLComponents(string: "https://api.edamam.com/api/recipes/v2")!
        // Preserve the full dish/combination query; do not truncate it to pantry prefixes.
        parts.queryItems = [URLQueryItem(name: "type", value: "public"), URLQueryItem(name: "q", value: query)] + filters.query
        let data = try await request(next ?? parts.url!)
        let page = try JSONDecoder().decode(Page.self, from: data)
        return (page.hits.map { $0.recipe.recipe }, page._links?.next.flatMap { URL(string: $0.href) })
    }
    func detail(uri: String) async throws -> Recipe {
        guard let id = uri.components(separatedBy: "#recipe_").last, id != uri,
              id.allSatisfy({ $0.isHexDigit }) else { throw ProviderError.message("This saved recipe is unavailable.") }
        let data = try await request(URL(string: "https://api.edamam.com/api/recipes/v2/\(id)?type=public")!)
        return try JSONDecoder().decode(Hit.self, from: data).recipe.recipe
    }
    private func request(_ url: URL) async throws -> Data {
        try await social.hostedRequest(["operation": "recipes", "url": url.absoluteString])
    }
}

enum RecipeRanking {
    static func matches(_ recipes: [Recipe], pantry: [String]) -> [RecipeMatch] {
        let available = Set(pantry.map(IngredientNames.matchingKey))
        return recipes.filter { !$0.ingredients.isEmpty }.map { recipe in
            let names = Set(recipe.ingredients.map { IngredientNames.matchingKey($0.name) })
            let missing = names.subtracting(available).sorted()
            return RecipeMatch(recipe: recipe, missing: missing, usedCount: names.intersection(available).count)
        }.filter { $0.usedCount > 0 }.sorted {
            if $0.missing.count != $1.missing.count { return $0.missing.count < $1.missing.count }
            if $0.usedCount != $1.usedCount { return $0.usedCount > $1.usedCount }
            return $0.recipe.name.localizedStandardCompare($1.recipe.name) == .orderedAscending
        }
    }
}
