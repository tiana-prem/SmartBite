import SwiftUI

struct RecipeFilterMenu: View {
    let category: String
    @Binding var filters: RecipeFilters
    var changed: () -> Void
    private let diets = ["vegan", "vegetarian", "paleo", "keto-friendly", "kosher"]
    private let allergies = ["dairy-free", "egg-free", "gluten-free", "wheat-free", "peanut-free", "tree-nut-free", "soy-free", "sesame-free", "fish-free", "shellfish-free", "celery-free", "mustard-free", "sulfite-free", "lupine-free", "mollusk-free"]
    var body: some View {
        switch category {
        case "Diet":
            Section("Diet") { healthChoices(diets) }
            Section("Nutrition") {
                Picker("Nutrition", selection: Binding(get: { filters.diet }, set: { filters.diet = $0; changed() })) {
                    Text("Any nutrition").tag("")
                    ForEach(["balanced", "high-protein", "high-fiber", "low-carb", "low-fat", "low-sodium"], id: \.self) { Text(title($0)).tag($0) }
                }
            }
            Button("Clear diet filters") { filters.health.subtract(diets); filters.diet = ""; changed() }
        case "Time":
            Picker("Ready in", selection: Binding(get: { filters.minutes }, set: { filters.minutes = $0; changed() })) {
                Text("Any time").tag(0)
                ForEach([15, 30, 45, 60], id: \.self) { Text("Up to \($0) min").tag($0) }
            }
        case "Cuisine":
            Picker("Cuisine", selection: Binding(get: { filters.cuisine }, set: { filters.cuisine = $0; changed() })) {
                Text("Any cuisine").tag("")
                ForEach(["american", "asian", "british", "caribbean", "central europe", "chinese", "eastern europe", "french", "greek", "indian", "italian", "japanese", "korean", "mediterranean", "mexican", "middle eastern", "nordic", "south american", "south east asian"], id: \.self) { Text(title($0)).tag($0) }
            }
        case "Meal":
            Picker("Meal", selection: Binding(get: { filters.meal }, set: { filters.meal = $0; changed() })) {
                Text("Any meal").tag("")
                ForEach(["breakfast", "lunch", "dinner", "snack", "teatime"], id: \.self) { Text(title($0)).tag($0) }
            }
        default:
            healthChoices(allergies)
            Button("Clear allergy filters") { filters.health.subtract(allergies); changed() }
        }
    }
    private func title(_ value: String) -> String { value.replacingOccurrences(of: "-", with: " ").capitalized }
    private func healthChoices(_ values: [String]) -> some View {
        ForEach(values, id: \.self) { value in
            Toggle(title(value), isOn: Binding(get: { filters.health.contains(value) }, set: {
                if $0 { filters.health.insert(value) } else { filters.health.remove(value) }; changed()
            }))
        }
    }
}
