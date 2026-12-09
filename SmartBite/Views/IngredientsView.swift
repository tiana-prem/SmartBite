import SwiftUI

struct IngredientPortrait: View {
    let name: String
    var size: CGFloat = 48
    private var url: URL? {
        let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name
        return URL(string: "https://www.themealdb.com/images/ingredients/\(encoded)-Small.png")
    }
    var body: some View {
        AsyncImage(url: url) { phase in
            if let image = phase.image {
                image.resizable().scaledToFit().padding(5)
            } else {
                Image(systemName: "carrot").font(.system(size: size * 0.45)).foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .background(BiteStyle.sage, in: RoundedRectangle(cornerRadius: 10))
        .clipShape(RoundedRectangle(cornerRadius: 10)).accessibilityHidden(true)
    }
}

struct IngredientsView: View {
    @EnvironmentObject private var social: SocialStore
    let images: [IdentifiableImage]
    @EnvironmentObject private var store: SmartBiteStore
    private var ingredients: [String] { store.pantry }
    @State private var entry = ""
    @State private var confirmingReset = false
    @StateObject private var dictation = IngredientDictation()
    @State private var dictationPrefix = ""
    @Environment(\.scenePhase) private var scenePhase
    @State private var filter = ""
    @State private var searching = false
    @State private var category = "All"
    @State private var isIdentifying = false
    @State private var hasStarted = false
    @State private var identificationError: String?
    @FocusState private var entryFocused: Bool
    @FocusState private var searchFocused: Bool
    private let accent = BiteStyle.green
    var body: some View {
        VStack(spacing: 14) {
            HStack {
                BiteHeader(title: "Ingredients")
                Button { confirmingReset = true } label: { Image(systemName: "arrow.counterclockwise").frame(width: 44, height: 44) }
                    .accessibilityLabel("Reset ingredients").disabled(ingredients.isEmpty || isIdentifying)
            }
            HStack(spacing: 10) {
                TextField("Add an ingredient", text: $entry).biteField().submitLabel(.done).focused($entryFocused).onSubmit(addIngredients)
                Button {
                    if dictation.recording || dictation.requesting { dictation.stop() }
                    else { entryFocused = false; dictationPrefix = entry; Task { await dictation.start() } }
                } label: {
                    Image(systemName: dictation.recording ? "stop.circle.fill" : "mic.fill")
                        .font(.system(size: 20)).frame(width: 44, height: 44)
                        .foregroundStyle(dictation.recording ? .red : BiteStyle.green)
                }.accessibilityLabel(dictation.recording || dictation.requesting ? "Stop voice input" : "Dictate ingredients")
                Button("Add", action: addIngredients).buttonStyle(BitePill()).disabled(IngredientNames.parse(entry).isEmpty)
            }
            if dictation.recording || dictation.requesting {
                HStack { ProgressView(); Text(dictation.requesting ? "Requesting microphone access…" : "Listening… Say items separated by ‘and’ or ‘comma’.").font(.footnote); Spacer() }
            }
            if let error = dictation.error { Text(error).font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading) }
            if searching {
                TextField("Search your fridge", text: $filter).biteField()
                    .focused($searchFocused).autocorrectionDisabled().submitLabel(.search)
                    .onSubmit { searchFocused = false }
                    .task { searchFocused = true }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(["All", "Produce", "Dairy and eggs", "Pantry"], id: \.self) { item in
                        Button { category = item } label: {
                            Text(item).font(.system(size: 13, weight: .semibold)).padding(.horizontal, 13).padding(.vertical, 10)
                                .foregroundStyle(category == item ? .white : BiteStyle.ink)
                                .background(category == item ? BiteStyle.ink : BiteStyle.sage, in: Capsule())
                        }.buttonStyle(.plain).accessibilityAddTraits(category == item ? .isSelected : [])
                    }
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if isIdentifying { ProgressView("Identifying ingredients…").padding() }
                    if let identificationError { Text(identificationError).font(.subheadline); Button("Retry photo") { Task { await identify() } }.disabled(isIdentifying) }
                    if ingredients.isEmpty { Text("Your fridge starts here. Add an item or scan a shelf.").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(30).biteCard() }
                    IngredientRows(ingredients: ingredients, filter: filter, category: category) { ingredient in
                        store.pantry.removeAll { $0 == ingredient }
                    }.equatable()

                }
            }.scrollDismissesKeyboard(.interactively)
            Button { store.showRecipes() } label: {
                Text("See recipes you can make").frame(maxWidth: .infinity)
            }.buttonStyle(BitePill()).disabled(ingredients.isEmpty).opacity(ingredients.isEmpty ? 0.5 : 1)
        }.padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 16).background(BiteStyle.cream)
            .confirmationDialog("Clear your ingredient list?", isPresented: $confirmingReset, titleVisibility: .visible) {
                Button("Reset ingredients", role: .destructive) {
                    dictation.stop(); store.pantry = []; entry = ""; filter = ""; category = "All"; dictationPrefix = ""
                }
                Button("Cancel", role: .cancel) { }
            } message: { Text("This removes all ingredients from this device. Your saved recipes and posts stay saved.") }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button { entryFocused = false; searching.toggle(); if !searching { searchFocused = false; filter = "" } } label: { Image(systemName: "magnifyingglass") }.accessibilityLabel("Search ingredients") } }
            .onChange(of: dictation.transcript) { _, text in
                guard !text.isEmpty else { return }
                let spoken = IngredientNames.spokenList(text)
                entry = dictationPrefix.isEmpty ? spoken : dictationPrefix + ", " + spoken
            }
            .onDisappear { dictation.stop() }
            .onChange(of: scenePhase) { _, phase in if phase != .active { dictation.stop() } }
            .task { guard !hasStarted else { return }; hasStarted = true; if !images.isEmpty { await identify() } }
    }

    private func addIngredients() {
        dictation.stop()
        store.pantry = IngredientNames.parse((ingredients + [entry]).joined(separator: ","))
        entry = ""
        filter = ""
        entryFocused = false
    }

    private func identify() async {
        isIdentifying = true
        identificationError = nil
        defer { isIdentifying = false }
        do {
            let result = try await ingredientIdentify(social: social).analyzeObject(images: images)
            try Task.checkCancellation()
            let detected = IngredientNames.parse(result.joined(separator: ", "))
            if detected.isEmpty { identificationError = "No ingredients were identified. Try another photo or add them manually." }
            store.pantry = IngredientNames.parse((ingredients + detected).joined(separator: ","))
        } catch is CancellationError { }
        catch { identificationError = error.localizedDescription }

    }

}

// Focus and keyboard layout changes should not rebuild every ingredient photo.
private struct IngredientRows: View, Equatable {
    let ingredients: [String]
    let filter: String
    let category: String
    let remove: (String) -> Void
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.ingredients == rhs.ingredients && lhs.filter == rhs.filter && lhs.category == rhs.category
    }
    private static let dairy = ["egg", "milk", "cheese", "feta", "yogurt", "butter", "cream", "mozzarella", "parmesan", "paneer"]
    private static let produce = ["spinach", "tomato", "onion", "potato", "pepper", "lettuce", "carrot", "broccoli", "apple", "lemon", "garlic", "avocado", "mushroom", "kale", "basil", "cucumber", "celery", "zucchini"]
    private var rows: [String] {
        var grouped: [String: [String]] = [:]
        for name in ingredients where filter.isEmpty || name.localizedCaseInsensitiveContains(filter) {
            let value = name.lowercased()
            let group = Self.dairy.contains(where: value.contains) ? "Dairy and eggs" : (Self.produce.contains(where: value.contains) ? "Produce" : "Pantry")
            if category == "All" || group == category { grouped[group, default: []].append(name) }
        }
        return ["Produce", "Dairy and eggs", "Pantry"].flatMap { grouped[$0] ?? [] }
    }
    var body: some View {
        let visible = rows
        LazyVStack(spacing: 0) {
            ForEach(visible, id: \.self) { ingredient in
                HStack(alignment: .center, spacing: 12) {
                    IngredientPortrait(name: ingredient, size: 44)
                    Text(ingredient.capitalized).font(.system(size: 16, weight: .medium))
                        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    Button { remove(ingredient) } label: {
                        Image(systemName: "minus").font(.system(size: 14))
                            .frame(width: 32, height: 32).background(BiteStyle.sage, in: Circle())
                            .frame(width: 44, height: 44)
                    }.buttonStyle(.plain).accessibilityLabel("Remove \(ingredient)")
                }.padding(.vertical, 8).frame(minHeight: 60)
                if ingredient != visible.last { Divider().padding(.leading, 56) }
            }
        }.frame(maxWidth: .infinity)
    }
}
