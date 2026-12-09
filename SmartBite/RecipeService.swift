import Foundation

struct Recipe: Identifiable, Decodable {
    let id: String
    let name: String
    let category: String
    let imageURL: URL?
    let sourceURL: URL?
    let instructions: String
    let ingredients: [Ingredient]
    var providerName: String = "TheMealDB"
    var minutes: Int? = nil
    var publisher: String = ""
    var dishTypes: [String] = []

    init(id: String, name: String, category: String, imageURL: URL?, sourceURL: URL?, instructions: String, ingredients: [Ingredient], providerName: String) {
        self.id = id; self.name = name; self.category = category
        self.imageURL = imageURL; self.sourceURL = sourceURL
        self.instructions = instructions; self.ingredients = ingredients
        self.providerName = providerName
    }

    struct Ingredient: Identifiable {
        var id: String { name }
        let name: String
        let measure: String
    }

    private struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(_ value: String) { stringValue = value }
        init?(stringValue: String) { self.init(stringValue) }
        init?(intValue: Int) { return nil }
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        func text(_ key: String) -> String {
            (try? values.decodeIfPresent(String.self, forKey: Key(key)))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        id = text("idMeal")
        name = text("strMeal")
        category = text("strCategory")
        imageURL = URL(string: text("strMealThumb"))
        let source = URL(string: text("strSource"))
        sourceURL = ["http", "https"].contains(source?.scheme ?? "") ? source : URL(string: "https://www.themealdb.com/meal/\(id)")
        instructions = text("strInstructions")
        ingredients = (1...20).compactMap { index in
            let name = text("strIngredient\(index)")
            return name.isEmpty ? nil : Ingredient(name: name, measure: text("strMeasure\(index)"))
        }
    }

    func canMake(with pantry: [String]) -> Bool {
        let available = Set(pantry.map(IngredientNames.normalize))
        return !ingredients.isEmpty && ingredients.allSatisfy { IngredientNames.isAvailable($0.name, pantry: available) }
    }
}

enum IngredientNames {
    static func normalize(_ value: String) -> String {
        let cleaned = value.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "_", with: " ")
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        // Explicit aliases avoid treating different foods (e.g. milk and coconut milk) as interchangeable.
        let aliases = ["tomatoes": "tomato", "potatoes": "potato", "eggs": "egg", "onions": "onion",
                       "carrots": "carrot", "mushrooms": "mushroom", "lemons": "lemon", "limes": "lime",
                       "apples": "apple", "bananas": "banana", "pears": "pear",
                       "oranges": "orange", "mangoes": "mango", "mangos": "mango",
                       "cherry tomatoes": "cherry tomato", "grape tomatoes": "grape tomato",
                       "red onions": "red onion", "bell peppers": "bell pepper",
                       "red bell peppers": "red bell pepper", "yellow bell peppers": "yellow bell pepper",
                       "broccoli florets": "broccoli", "celery stalks": "celery", "stalks celery": "celery", "garlic clove": "garlic",
                       "garlic cloves": "garlic", "cloves garlic": "garlic", "spring onions": "spring onion",
                       "scallions": "spring onion", "green onions": "spring onion", "chickpeas": "chickpea",
                       "garbanzo beans": "chickpea", "aubergine": "eggplant", "courgette": "zucchini",
                       "all-purpose flour": "flour", "all purpose flour": "flour", "plain flour": "flour",
                       "granulated sugar": "sugar", "white sugar": "sugar", "caster sugar": "sugar",
                       "whole milk": "milk", "large eggs": "egg", "large egg": "egg",
                       "cooked rice": "rice", "cooked white rice": "rice", "white rice": "rice",
                       "mozzarella cheese": "mozzarella", "parmesan cheese": "parmesan",
                       "extra virgin olive oil": "olive oil", "extra-virgin olive oil": "olive oil",
                       "fresh spinach": "spinach", "fresh tomatoes": "tomato",
                       "chicken breasts": "chicken breast", "chicken thighs": "chicken thigh"]
        return aliases[cleaned] ?? cleaned
    }

    // Matching-only equivalents: keep pantry labels and recipe instructions intact.
    // Do not collapse flavored salts, plant milks, flour types, leaveners, or dried herbs.
    static func matchingKey(_ value: String) -> String {
        var name = fromLine(value)
        name = name.replacingOccurrences(of: #"^(finely |roughly )?(chopped|diced|sliced|minced|grated) "#, with: "", options: .regularExpression)
        name = normalize(name)
        let families: [[String]] = [
            ["butter", "unsalted butter"],
            // Plain, unfilled wheat pasta shapes can stand in for one another.
            // Keep stuffed pasta, lasagna sheets, and specialty noodles distinct.
            ["pasta", "elbow macaroni", "elbow macaroni pasta", "macaroni", "macaroni pasta", "elbow pasta", "fettuccine", "fettucine", "fettuccine pasta", "spaghetti", "penne", "penne pasta", "fusilli", "rigatoni", "linguine", "tagliatelle", "dry pasta", "dried pasta"],
            ["parmesan", "parmigiano reggiano", "parmigiano-reggiano", "parmigiano reggiano cheese", "parmigiano-reggiano cheese", "freshly grated parmesan", "freshly grated parmesan cheese"],
            ["tomato", "cherry tomato", "grape tomato", "roma tomato", "plum tomato"],
            ["lettuce", "romaine lettuce", "iceberg lettuce", "leaf lettuce"],
            ["broccoli", "broccoli floret"],
            ["celery", "celery stalk"],
            ["corn", "sweet corn", "corn kernels", "sweetcorn"],
            ["salt", "sea salt", "fine sea salt", "coarse sea salt", "kosher salt", "table salt", "fine salt", "coarse salt", "iodized salt", "flaky sea salt"],
            ["black pepper", "pepper", "ground black pepper", "freshly ground black pepper", "freshly ground pepper", "black peppercorns"],
            ["spring onion", "scallion", "green onion"],
            ["onion", "yellow onion", "white onion", "brown onion", "red onion"],
            ["bell pepper", "red bell pepper", "green bell pepper", "yellow bell pepper", "orange bell pepper"],
            ["vegetable oil", "canola oil", "rapeseed oil", "sunflower oil"],
            ["cilantro", "fresh cilantro", "coriander leaves", "fresh coriander"],
            ["baking soda", "bicarbonate of soda", "sodium bicarbonate"],
            ["cornstarch", "corn starch"],
            ["powdered sugar", "icing sugar", "confectioners sugar", "confectioners' sugar"]
        ]
        for family in families where family.contains(name) { return family[0] }
        return name
    }

    static func isAvailable(_ ingredient: String, pantry: Set<String>) -> Bool {
        pantry.contains { matchingKey($0) == matchingKey(ingredient) }
    }

    static func spokenList(_ text: String) -> String {
        text.replacingOccurrences(of: #"\s+(and|comma)\s+"#, with: ", ", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: CharacterSet(charactersIn: ".!? "))
    }

    // Conservative fallback for plans that omit structured food names.
    static func fromLine(_ line: String) -> String {
        var value = line.lowercased()
        value = value.replacingOccurrences(of: #"\([^)]*\)"#, with: " ", options: .regularExpression)
        value = value.components(separatedBy: ",").first ?? value
        value = value.replacingOccurrences(of: #"^[\s\d¼½¾⅓⅔⅛⅜⅝⅞./–-]+"#, with: "", options: .regularExpression)
        value = value.replacingOccurrences(of: #"^(cups?|tablespoons?|teaspoons?|tbsp|tsp|ounces?|oz|pounds?|lbs?|grams?|kg|g|ml|liters?|cloves?)\b\s*(of\s+)?"#, with: "", options: .regularExpression)
        value = value.replacingOccurrences(of: #"\s+(to taste|as needed|divided)$"#, with: "", options: .regularExpression)
        value = value.replacingOccurrences(of: #"\b(fresh|chopped|diced|sliced|minced|large|medium|small|finely|roughly|peeled)\b"#, with: "", options: .regularExpression)
        return normalize(value)
    }

    static func substitute(for ingredient: String, pantry: Set<String>) -> String? {
        let alternatives = ["lemon": "lime", "lime": "lemon", "parsley": "cilantro", "cilantro": "parsley", "penne": "fusilli", "fusilli": "penne"]
        guard let candidate = alternatives[normalize(ingredient)], pantry.contains(candidate) else { return nil }
        return candidate
    }

    static func parse(_ text: String) -> [String] {
        var seen = Set<String>()
        return text.components(separatedBy: CharacterSet(charactersIn: ",\n;"))
            .map(normalize).filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}

@MainActor
final class RecipeService {
    static let shared = RecipeService()
    private var cached: [Recipe]?
    private var pending: Task<[Recipe], Error>?
    private struct Response: Decodable { let meals: [Recipe]? }

    func recipes() async throws -> [Recipe] {
        if let cached { return cached }
        if let pending { return try await pending.value }
        let task = Task { () throws -> [Recipe] in
            var recipes: [Recipe] = []
            // Full details are needed: an ingredient filter alone cannot prove a recipe is cookable.
            for letter in "abcdefghijklmnopqrstuvwxyz" {
                try Task.checkCancellation()
                let url = URL(string: "https://www.themealdb.com/api/json/v1/1/search.php?f=\(letter)")!
                let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 20))
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                    throw URLError(.badServerResponse)
                }
                recipes += try JSONDecoder().decode(Response.self, from: data).meals ?? []
            }
            var seen = Set<String>()
            return recipes.filter { seen.insert($0.id).inserted }.sorted { $0.name < $1.name }
        }
        pending = task
        defer { pending = nil }
        let result = try await task.value
        cached = result
        return result
    }
}
