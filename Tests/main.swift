import Foundation

@MainActor final class SocialStore { func hostedRequest(_ payload: [String: Any]) async throws -> Data { throw URLError(.notConnectedToInternet) } }
func recipe(_ id: String, _ names: [String]) -> Recipe {
    Recipe(id: id, name: id, category: "", imageURL: nil, sourceURL: nil, instructions: "", ingredients: names.map { .init(name: $0, measure: "") }, providerName: "Edamam")
}
let ranked = RecipeRanking.matches([recipe("two", ["egg", "milk", "flour"]), recipe("all", ["eggs"]), recipe("one", ["egg", "milk"]), recipe("duplicate", ["egg", "egg"])], pantry: ["eggs"])
assert(ranked.map(\.id) == ["all", "duplicate", "one", "two"])
assert(ranked[1].usedCount == 1)
assert(IngredientNames.normalize("coconut milk") != IngredientNames.normalize("milk"))
assert(IngredientNames.fromLine("2 cups chopped tomatoes") == "tomato")
assert(IngredientNames.fromLine("1/2 teaspoon salt") == "salt")
var filters = RecipeFilters()
filters.health = ["peanut-free", "dairy-free"]
filters.cuisine = "italian"; filters.meal = "dinner"; filters.minutes = 30
assert(filters.query.filter { $0.name == "health" }.count == 2)
assert(filters.query.contains(URLQueryItem(name: "cuisineType", value: "Italian")))
assert(filters.query.contains(URLQueryItem(name: "mealType", value: "Dinner")))
assert(filters.query.contains(URLQueryItem(name: "time", value: "1-30")))
let fixture = #"{"hits":[{"recipe":{"uri":"http://www.edamam.com/ontologies/edamam.owl#recipe_abc123","label":"Eggs","ingredientLines":["2 eggs"],"totalTime":0,"url":"javascript:alert(1)"}}],"_links":{"next":{"href":"https://api.edamam.com/api/recipes/v2?next=1"}}}"#
let page = try JSONDecoder().decode(EdamamProvider.Page.self, from: Data(fixture.utf8))
let decoded = page.hits[0].recipe.recipe
assert(decoded.ingredients[0].name == "egg")
assert(decoded.minutes == nil && decoded.sourceURL == nil)
assert(page._links?.next != nil)
print("PASS: ranking, deduped ingredients, conservative aliases, line parsing, filter encoding, Basic-plan decoding, unknown time, unsafe URL rejection, pagination")

let fullPantry = ["eggs", "milk", "salt", "sugar", "all purpose flour", "butter", "kale", "lettuce", "tomatoes", "mozzarella cheese", "parmesan cheese", "spaghetti", "water", "pepper", "oregano", "rice", "soy sauce", "fish sauce"]
let discovery = RecipeDiscovery.queries(pantry: fullPantry)
assert(discovery.contains("vegetable fried rice"))
assert(!discovery.contains("cupcakes"))
assert(discovery == RecipeDiscovery.queries(pantry: fullPantry.reversed()))
assert(!discovery.contains("salt") && !discovery.contains("milk"))
assert(discovery.contains { $0.contains("kale") })
assert(RecipeDiscovery.queries(pantry: fullPantry, dish: "  chocolate cupcakes  ") == ["chocolate cupcakes"])
assert(IngredientNames.normalize("all-purpose flour") == IngredientNames.normalize("flour"))
assert(IngredientNames.normalize("almond flour") != IngredientNames.normalize("flour"))
assert(IngredientNames.normalize("condensed milk") != IngredientNames.normalize("milk"))
assert(IngredientNames.normalize("cooked white rice") == IngredientNames.normalize("rice"))
assert(RecipeRanking.matches([recipe("unrelated", ["lobster", "saffron"]), recipe("empty", [])], pantry: fullPantry).isEmpty)
var salt = recipe("Herb Salt", ["salt", "oregano"])
salt.dishTypes = ["condiments and sauces"]
var cupcake = recipe("Cupcakes", ["all-purpose flour", "granulated sugar", "large eggs", "whole milk", "butter", "baking powder"])
cupcake.dishTypes = ["desserts"]
var friedRice = recipe("Fried rice", ["cooked white rice", "eggs", "soy sauce", "salt"])
friedRice.dishTypes = ["main course"]
assert(!RecipeDiscovery.isDish(salt) && !RecipeDiscovery.isDish(cupcake) && RecipeDiscovery.isDish(friedRice))
let mealMatches = RecipeRanking.matches([cupcake, friedRice], pantry: fullPantry)
assert(mealMatches.first?.recipe.id == "Fried rice" && mealMatches.first?.missing.isEmpty == true)
assert(mealMatches.last?.missing == ["baking powder"])
print("PASS: whole-pantry discovery, entry-order independence, dish search, condiment exclusion, dessert retention, zero-overlap rejection, rice/cupcake ranking and safe aliases")

for pair in [("sea salt", "salt"), ("kosher salt", "table salt"), ("freshly ground black pepper", "black pepper"), ("scallions", "green onion"), ("yellow onion", "white onion"), ("canola oil", "vegetable oil"), ("bicarbonate of soda", "baking soda"), ("icing sugar", "powdered sugar")] {
    assert(IngredientNames.matchingKey(pair.0) == IngredientNames.matchingKey(pair.1), "Expected equivalent: \(pair)")
}
for pair in [("garlic salt", "salt"), ("coconut milk", "milk"), ("almond flour", "flour"), ("baking powder", "baking soda"), ("dried basil", "basil"), ("salted butter", "unsalted butter"), ("sesame oil", "vegetable oil"), ("brown sugar", "sugar")] {
    assert(IngredientNames.matchingKey(pair.0) != IngredientNames.matchingKey(pair.1), "Unsafe collapse: \(pair)")
}
let equivalentRecipe = recipe("Salt test", ["sea salt", "ground black pepper", "green onion"])
let equivalentPantry = ["salt", "pepper", "scallions"]
assert(equivalentRecipe.canMake(with: equivalentPantry))
let equivalentMatch = RecipeRanking.matches([equivalentRecipe], pantry: equivalentPantry).first!
assert(equivalentMatch.missing.isEmpty && equivalentMatch.usedCount == 3)
assert(IngredientNames.isAvailable("sea salt", pantry: Set(equivalentPantry)))
assert(IngredientNames.parse(IngredientNames.spokenList("Eggs and milk and sea salt.")) == ["egg", "milk", "sea salt"])
assert(IngredientNames.parse(IngredientNames.spokenList("Olive oil comma tomatoes")) == ["olive oil", "tomato"])
assert(IngredientNames.spokenList("coriander") == "coriander")
print("PASS: close equivalents, distinct ingredient safeguards, matching consistency, spoken-list parsing")

// User-reported fridge: complete recipes use a subset, never the entire pantry.
let reportedPantry = ["Cherry tomatoes", "red bell pepper", "yellow bell pepper", "red onion", "celery", "lettuce", "potato", "broccoli", "onion", "egg", "milk", "oranges", "mangoes", "banana", "corn", "mayonnaise", "chocolate syrup", "juice drink"]
let samples = [
    recipe("Vegetable salad", ["tomato", "bell pepper", "red onion", "lettuce", "mayonnaise"]),
    recipe("Fruit bowl", ["orange", "mango", "banana"]),
    recipe("Broccoli eggs", ["broccoli florets", "large eggs"]),
    recipe("Needs oil", ["potato", "olive oil"]),
    recipe("Needs two", ["egg", "flour", "salt"]),
    recipe("Unrelated", ["salmon", "lemon"])
]
let reportedMatches = RecipeRanking.matches(samples, pantry: reportedPantry)
assert(reportedMatches.filter { $0.missing.isEmpty }.map(\.id) == ["Vegetable salad", "Fruit bowl", "Broccoli eggs"])
assert(reportedMatches.first(where: { $0.id == "Needs oil" })?.missing == ["olive oil"])
assert(reportedMatches.last?.id == "Needs two")
assert(reportedMatches.filter { $0.missing.isEmpty }.allSatisfy { $0.recipe.canMake(with: reportedPantry) })
let reportedQueries = RecipeDiscovery.queries(pantry: reportedPantry)
let budget = RecipeDiscovery.requestBudget(pantry: reportedPantry, dish: "", more: false)
let firstPass = Array(reportedQueries.prefix(budget))
assert(firstPass.contains("potato frittata"))
assert(firstPass.filter { RecipeDiscovery.mealStyle($0) == "soup" }.count <= 1)
assert(reportedQueries.contains("egg vegetable salad"))
assert(!reportedQueries.contains("mayonnaise") && !reportedQueries.contains("juice drink"))
assert(!reportedQueries.contains("banana bell pepper"))
assert(reportedQueries == RecipeDiscovery.queries(pantry: reportedPantry.reversed()))
assert(Set(reportedQueries).count == reportedQueries.count)
assert(budget == 6 && RecipeDiscovery.requestBudget(pantry: reportedPantry, dish: "", more: true) == 3)
for title in ["Basil Butter", "Garlic Butter Recipe", "Herb Salt", "Tomato Sauce", "Banana Smoothie", "Chocolate Cake", "Pesto"] {
    var item = recipe(title, ["egg"])
    assert(!RecipeDiscovery.isDish(item), "Not a meal: \(title)")
    item.dishTypes = ["main course"]
    assert(!RecipeDiscovery.isDish(item), "Bad metadata must not bypass exclusion: \(title)")
}
for title in ["Butter Chicken", "Broccoli Omelette", "Potato Frittata", "Vegetable Soup", "Egg Salad Sandwich", "Pesto Pasta", "Pasta with Basil Butter", "Chicken in Tomato Sauce"] {
    var item = recipe(title, ["egg", "milk"])
    item.dishTypes = ["main course"]
    assert(RecipeDiscovery.isDish(item), "Keep real meal: \(title)")
}
for pair in [("Cherry tomatoes", "tomato"), ("mangoes", "mango"), ("red onions", "onion"), ("2 large eggs, beaten", "egg"), ("sea salt to taste", "salt"), ("broccoli florets", "broccoli")] {
    assert(IngredientNames.matchingKey(pair.0) == IngredientNames.matchingKey(pair.1), "Wording mismatch: \(pair)")
}
for pair in [("tomato paste", "tomato"), ("juice drink", "orange juice"), ("chocolate syrup", "chocolate"), ("dried milk", "milk"), ("garlic powder", "garlic")] {
    assert(IngredientNames.matchingKey(pair.0) != IngredientNames.matchingKey(pair.1), "Unsafe match: \(pair)")
}
// Exhaustively check all subsets of a small fixture pantry against independent set inclusion.
let universe = ["egg", "milk", "broccoli", "potato", "tomato", "salt"]
let subsetRecipes = (1..<(1 << universe.count)).map { bits in
    recipe("subset-\(bits)", universe.enumerated().filter { bits & (1 << $0.offset) != 0 }.map(\.element))
}
for bits in 1..<(1 << universe.count) {
    let pantry = universe.enumerated().filter { bits & (1 << $0.offset) != 0 }.map(\.element)
    let actual = Set(RecipeRanking.matches(subsetRecipes, pantry: pantry).filter { $0.missing.isEmpty }.map(\.id))
    let expected = Set(subsetRecipes.filter { Set($0.ingredients.map(\.name)).isSubset(of: Set(pantry)) }.map(\.id))
    assert(actual == expected)
}
print("PASS: reported 18-item fridge, complete subset matching, no assumed staples, meal-first discovery, preparation rejection despite incorrect metadata, conservative wording, exhaustive small-pantry subsets")

let soupVariants = (0..<10).map { index -> Recipe in
    var item = recipe("soup-\(index)", ["broccoli", "milk"])
    item = Recipe(id: item.id, name: index % 2 == 0 ? "Creamy Broccoli Soup" : "Easy Broccoli Soup Recipe", category: "", imageURL: nil, sourceURL: nil, instructions: "", ingredients: item.ingredients, providerName: "test")
    return item
}
let variedInput = RecipeRanking.matches(soupVariants + [recipe("Potato Frittata", ["potato", "egg"]), recipe("Tomato Salad", ["tomato", "mayonnaise"])], pantry: reportedPantry)
let variedOutput = RecipeDiscovery.variedMatches(variedInput)
assert(variedOutput.filter { $0.id.hasPrefix("soup-") }.count == 2)
assert(variedOutput.contains { $0.id == "Potato Frittata" })
assert(variedOutput.contains { $0.id == "Tomato Salad" })
assert(variedInput.count == 12) // originals remain available through Show all versions
let ordered = [RecipeMatch(recipe: soupVariants[0], missing: [], usedCount: 2), RecipeMatch(recipe: soupVariants[1], missing: ["cream"], usedCount: 2), RecipeMatch(recipe: soupVariants[2], missing: ["cream", "stock"], usedCount: 2)]
assert(RecipeDiscovery.variedMatches(ordered).map(\.id) == ["soup-0", "soup-1"])
print("PASS: varied initial searches, similar soup variants capped, different meals retained, best matches preserved, originals retained")

let demoPantry = ["Elbow macaroni (pasta)", "Milk", "Parmesan", "Salt", "Pepper", "Butter"]
let originalAlfredo = recipe("Fettuccine Alfredo", ["fettuccine", "butter", "Parmigiano-Reggiano", "kosher salt", "freshly ground black pepper"])
assert(originalAlfredo.canMake(with: demoPantry))
assert(RecipeRanking.matches([originalAlfredo], pantry: demoPantry).first?.missing.isEmpty == true)
assert(!originalAlfredo.canMake(with: demoPantry.filter { $0 != "Butter" }))
let creamAlfredo = recipe("Cream Alfredo", ["fettuccine", "butter", "parmesan", "heavy cream"])
assert(!creamAlfredo.canMake(with: demoPantry))
assert(RecipeRanking.matches([creamAlfredo], pantry: demoPantry).first?.missing == ["heavy cream"])
for special in ["ravioli", "lasagna sheets", "rice noodles", "gluten-free pasta", "whole wheat pasta"] {
    assert(!IngredientNames.isAvailable(special, pantry: Set(demoPantry)))
}
assert(RecipeDiscovery.queries(pantry: demoPantry).first == "fettuccine alfredo")
assert(RecipeDiscovery.isDish(originalAlfredo))
assert(!RecipeDiscovery.isDish(recipe("Alfredo Sauce", ["butter", "parmesan"])))
print("PASS: demo Alfredo complete with pasta substitution, butter required, cream not inferred, specialty pasta preserved, Alfredo discovered as a meal")

let starters = StarterRecipes.matching(pantry: demoPantry, dish: "", filters: RecipeFilters())
assert(starters.count == 1 && starters[0].id == StarterRecipes.alfredoID)
assert(RecipeRanking.matches(starters, pantry: demoPantry).first?.missing.isEmpty == true)
assert(StarterRecipes.matching(pantry: demoPantry.filter { $0 != "Butter" }, dish: "", filters: RecipeFilters()).isEmpty)
assert(StarterRecipes.matching(pantry: demoPantry, dish: "chicken soup", filters: RecipeFilters()).isEmpty)
var dairyFree = RecipeFilters(); dairyFree.health = ["dairy-free"]
assert(StarterRecipes.matching(pantry: demoPantry, dish: "", filters: dairyFree).isEmpty)
assert(StarterRecipes.recipe(id: StarterRecipes.alfredoID)?.sourceURL != nil)
assert(StarterRecipes.recipe(id: "unrelated") == nil)
print("PASS: attributed Alfredo available without network, true full match, missing butter and filters respected, stable saved recipe resolution")

let unsaltedRecipe = recipe("Unsalted butter match", ["unsalted butter", "parmesan"])
assert(unsaltedRecipe.canMake(with: ["butter", "parmesan"]))
assert(RecipeRanking.matches([unsaltedRecipe], pantry: ["butter", "parmesan"]).first?.missing.isEmpty == true)
assert(IngredientNames.isAvailable("butter", pantry: ["unsalted butter"]))
assert(!IngredientNames.isAvailable("unsalted butter", pantry: ["salted butter"]))
assert(!IngredientNames.isAvailable("unsalted butter", pantry: ["peanut butter"]))
print("PASS: butter and unsalted butter agree across checklist and ranking; salted and nut butters stay distinct")

let screenshotPantry = ["Pepper", "Parmesan", "Butter", "Milk", "Elbow Macaroni Pasta", "Salt"]
assert(IngredientNames.matchingKey("Elbow Macaroni Pasta") == "pasta")
let screenshotMeals = StarterRecipes.matching(pantry: screenshotPantry, dish: "", filters: RecipeFilters())
assert(screenshotMeals.count == 1)
assert(RecipeRanking.matches(screenshotMeals, pantry: screenshotPantry).first?.missing.isEmpty == true)
assert(RecipeDiscovery.queries(pantry: screenshotPantry).first == "fettuccine alfredo")
print("PASS: exact screenshot pantry returns complete Alfredo and discovers pasta meals")
