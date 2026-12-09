import Foundation

/// Retrieve plausible meals, then separately check every required ingredient.
/// Search phrases are discovery hints, never recipes or proof of cookability.
enum RecipeDiscovery {
    static let staples: Set<String> = ["salt", "pepper", "black pepper", "water", "sugar", "flour", "milk", "butter", "oil", "olive oil", "vegetable oil", "baking powder", "baking soda", "vanilla extract", "soy sauce", "fish sauce", "oregano"]

    static func queries(pantry: [String], dish: String = "") -> [String] {
        let requested = dish.trimmingCharacters(in: .whitespacesAndNewlines)
        if !requested.isEmpty { return [requested] }
        let foods = Set(pantry.map(IngredientNames.matchingKey)).subtracting([""])
        guard !foods.isEmpty else { return [] }
        var families: [[String]] = []
        let vegetables = foods.intersection(["broccoli", "spinach", "kale", "tomato", "bell pepper", "potato", "sweet potato", "mushroom", "zucchini", "carrot", "corn", "cabbage", "cauliflower", "eggplant"]).sorted()
        if foods.contains("egg") {
            var dishes = [String]()
            if foods.contains("potato") { dishes.append("potato frittata") }
            if let vegetable = vegetables.first(where: { $0 != "potato" }) { dishes.append("\(vegetable) omelette") }
            dishes += ["vegetable omelette", "frittata", "scrambled eggs vegetables"]
            if foods.contains("tomato") { dishes.append("shakshuka") }
            families.append(dishes)
        }
        for rice in foods.intersection(["rice", "brown rice", "basmati rice", "jasmine rice"]).sorted() {
            families.append(["vegetable fried rice", "\(rice) bowl", "\(rice) pilaf"])
        }
        for pasta in foods.intersection(["pasta", "spaghetti", "penne", "fusilli", "linguine", "macaroni", "noodles"]).sorted() {
            var dishes: [String] = []
            if foods.contains("parmesan"), foods.contains("butter") {
                dishes += ["fettuccine alfredo", "fettuccine alfredo without cream", "pasta butter parmesan"]
            }
            if let vegetable = vegetables.first {
                dishes += ["\(pasta) \(vegetable)", "vegetable \(pasta) bake"]
            }
            if dishes.isEmpty { dishes = ["simple \(pasta)"] }
            families.append(dishes)
        }
        for protein in foods.intersection(["chicken", "chicken breast", "chicken thigh", "beef", "ground beef", "salmon", "tuna", "shrimp", "tofu", "pork", "chickpea", "lentil", "black beans", "kidney beans"]).sorted() {
            families.append(["\(protein) \(vegetables.first ?? "vegetable") skillet", "\(protein) stew", "\(protein) salad", "\(protein) stir fry"])
        }
        if foods.contains("potato") {
            families.append(["stuffed baked potato", "potato vegetable soup", "potato vegetable skillet"])
        }
        for vegetable in vegetables where !["potato", "sweet potato"].contains(vegetable) {
            families.append(["\(vegetable) soup", "\(vegetable) casserole", "\(vegetable) salad"])
        }
        if !foods.isDisjoint(with: ["lettuce", "cucumber", "arugula"]) {
            families.append([foods.contains("egg") ? "egg vegetable salad" : "chopped vegetable salad", "vegetable lettuce wraps"])
        }
        if foods.contains("flour"), foods.contains("egg"), foods.contains("milk") {
            families.append(["savory crepes", "vegetable pancakes"])
        }
        // Interleave meal families, not arbitrary ingredient pairs. Condiments,
        // fruit drinks, and syrups never become discovery anchors.
        var queries: [String] = []
        for index in 0..<(families.map(\.count).max() ?? 0) {
            for family in families where index < family.count { queries.append(family[index]) }
        }
        if queries.isEmpty { queries = ["simple meals"] }
        var seen = Set<String>()
        let unique = queries.filter { seen.insert($0).inserted }
        // Round-robin cooking styles so several vegetables do not create a
        // soup-heavy first batch before salads and other meals are searched.
        var order: [String] = []
        var buckets: [String: [String]] = [:]
        for query in unique {
            let style = mealStyle(query)
            if buckets[style] == nil { order.append(style) }
            buckets[style, default: []].append(query)
        }
        var varied: [String] = []
        for index in 0..<(buckets.values.map(\.count).max() ?? 0) {
            for style in order { if let bucket = buckets[style], index < bucket.count { varied.append(bucket[index]) } }
        }
        return varied
    }

    static func mealStyle(_ title: String) -> String {
        let words = Set(title.lowercased().split { !$0.isLetter }.map(String.init))
        for (style, variants) in [
            ("soup", ["soup", "bisque", "chowder"]),
            ("eggs", ["omelette", "omelet", "frittata", "scramble", "scrambled", "shakshuka"]),
            ("salad", ["salad"]), ("casserole", ["casserole", "bake", "gratin"]),
            ("wrap", ["wrap", "wraps", "sandwich", "sandwiches"]),
            ("rice", ["rice", "risotto", "pilaf"]), ("pasta", ["pasta", "spaghetti", "penne", "noodles", "fettuccine", "fettucine", "macaroni", "alfredo"]),
            ("skillet", ["skillet", "fry"]), ("stew", ["stew", "curry", "chili"])
        ] where !words.isDisjoint(with: variants) { return style }
        return title.lowercased()
    }

    static func similarDishKey(_ recipe: Recipe) -> String {
        let title = recipe.name.lowercased()
        let style = mealStyle(title)
        // Use title ingredients, not every seasoning or side in the recipe.
        let subjects = ["broccoli", "tomato", "potato", "mushroom", "chicken", "beef", "salmon", "tuna", "lentil", "chickpea", "spinach", "corn", "carrot", "cauliflower", "pumpkin", "squash"]
        let words = Set(title.split { !$0.isLetter }.map { IngredientNames.normalize(String($0)) })
        let named = subjects.filter { words.contains($0) }
        if !named.isEmpty { return style + ":" + named.joined(separator: "+") }
        let filler: Set<String> = ["easy", "quick", "best", "simple", "homemade", "recipe", "recipes", "creamy", "classic", "the", "a"]
        return style + ":" + words.subtracting(filler).sorted().joined(separator: " ")
    }

    // Input is already ordered by missing ingredients. Keep the best two in
    // each family without moving incomplete meals ahead of complete meals.
    static func variedMatches(_ matches: [RecipeMatch]) -> [RecipeMatch] {
        var counts: [String: Int] = [:]
        return matches.filter { match in
            let key = similarDishKey(match.recipe)
            counts[key, default: 0] += 1
            return counts[key, default: 0] <= 2
        }
    }

    static func requestBudget(pantry: [String], dish: String, more: Bool) -> Int {
        if !dish.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return 1 }
        return more ? 3 : 6
    }

    static func isDish(_ recipe: Recipe) -> Bool {
        let title = recipe.name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        // Apply title exclusions even when provider metadata says "main course".
        let preparations = ["butter", "salt", "syrup", "dressing", "glaze", "marinade", "sauce", "dip", "spread", "jam", "jelly", "stock", "broth", "dough", "pesto", "mayonnaise", "vinaigrette", "seasoning", "salsa", "guacamole", "hummus"]
        if !title.contains(" with ") && !title.contains(" in "), preparations.contains(where: { title == $0 || title.hasSuffix(" " + $0) || title.hasSuffix(" " + $0 + " recipe") }) { return false }
        let nonMeals: Set<String> = ["condiments and sauces", "preps", "preserve", "drinks", "alcohol cocktail", "desserts", "biscuits and cookies", "sweets"]
        let types = Set(recipe.dishTypes.map { $0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) })
        if !types.isEmpty && types.isSubset(of: nonMeals) { return false }
        let words = Set(title.split { !$0.isLetter }.map(String.init))
        if !words.isDisjoint(with: ["smoothie", "smoothies", "cocktail", "juice", "milkshake", "sorbet", "cupcakes", "cupcake", "cookies", "cookie", "cake", "cakes", "frosting", "icing"]) { return false }
        let meals: Set<String> = ["fettuccine", "fettucine", "macaroni", "alfredo", "omelette", "omelet", "frittata", "shakshuka", "scramble", "scrambled", "soup", "stew", "chili", "curry", "casserole", "lasagna", "pasta", "spaghetti", "noodles", "rice", "risotto", "sandwich", "sandwiches", "wrap", "wraps", "tacos", "taco", "burrito", "bowl", "salad", "skillet", "pizza", "quiche", "pancakes", "crepes", "enchiladas"]
        if !words.isDisjoint(with: meals) { return true }
        return !types.isDisjoint(with: ["main course", "soup", "salad", "sandwiches"])
    }
}

/// A small, attributed recipe available even when the search service is busy.
/// This adaptation explicitly permits plain pasta shapes and either butter type.
enum StarterRecipes {
    static let alfredoID = "smartbite:alfredo-v1"
    static var alfredo: Recipe {
        var recipe = Recipe(id: alfredoID, name: "Fettuccine Alfredo", category: "Italian",
            imageURL: nil, sourceURL: URL(string: "https://www.bonappetit.com/recipe/fettuccine-alfredo"),
            instructions: "Pasta-shape adaptation: use your elbow macaroni instead of fettuccine. Cook until al dente, reserving some cooking water. Off the heat, toss the hot pasta with butter, then gradually add finely grated Parmesan and small splashes of cooking water until glossy. Season to taste; use less salt with salted butter. Milk is not needed.",
            ingredients: [
                .init(name: "pasta", measure: "12 oz fettuccine or plain pasta, including elbow macaroni"),
                .init(name: "butter", measure: "¼ cup butter"),
                .init(name: "parmesan", measure: "75 g Parmesan, finely grated"),
                .init(name: "salt", measure: "Salt, to taste"),
                .init(name: "black pepper", measure: "Black pepper, to taste")
            ], providerName: "SmartBite")
        recipe.publisher = "SmartBite adaptation · inspired by Bon Appétit"
        recipe.minutes = 15; recipe.dishTypes = ["main course"]
        return recipe
    }
    static func recipe(id: String) -> Recipe? { id == alfredoID ? alfredo : nil }
    static func matching(pantry: [String], dish: String, filters: RecipeFilters) -> [Recipe] {
        // Do not bypass dietary filters without verified nutrition metadata.
        guard !filters.active, alfredo.canMake(with: pantry) else { return [] }
        let query = dish.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.isEmpty || ["alfredo", "pasta", "fettuccine", "fettucine", "macaroni"].contains(query) || query == "fettuccine alfredo" || query == "fettucine alfredo" else { return [] }
        return [alfredo]
    }
}
