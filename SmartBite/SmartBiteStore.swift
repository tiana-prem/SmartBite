import SwiftUI
import Combine
import Security

@MainActor
final class SmartBiteStore: ObservableObject {
    @Published var recipeTabRequest = UUID()
    func showRecipes() { recipeTabRequest = UUID() }
    @Published var pantry: [String] { didSet { UserDefaults.standard.set(pantry, forKey: "pantry") } }
    @Published var saved: [Bookmark] { didSet { if let data = try? JSONEncoder().encode(saved) { UserDefaults.standard.set(data, forKey: "bookmarks") } } }
    // Session-only details keep saved cards rich without persisting API content.
    @Published var recentRecipeLinks: [Bookmark] = []
    var recipeDetails: [String: Recipe] = [:]
    struct Bookmark: Codable, Identifiable { let id: String; let name: String }
    init() {
        pantry = UserDefaults.standard.stringArray(forKey: "pantry") ?? []
        saved = (UserDefaults.standard.data(forKey: "bookmarks").flatMap { try? JSONDecoder().decode([Bookmark].self, from: $0) }) ?? []
    }
    func contains(_ id: String) -> Bool { saved.contains { $0.id == id } }
    func toggle(_ recipe: Recipe) {
        recipeDetails[recipe.id] = recipe
        if contains(recipe.id) { saved.removeAll { $0.id == recipe.id } }
        else { saved.append(Bookmark(id: recipe.id, name: recipe.name)) }
    }
}

enum BiteStyle {
    static let cream = Color.white
    static let green = Color(red: 0.025, green: 0.51, blue: 0.23)
    static let ink = Color(white: 0.10)
    static let sage = Color(white: 0.95)
    static let card = Color.white
    static let sand = Color(white: 0.94)
    static let body = Font.system(size: 16)
    static let heading = Font.system(size: 17, weight: .bold)
    static let title = Font.system(size: 26, weight: .bold)
}

