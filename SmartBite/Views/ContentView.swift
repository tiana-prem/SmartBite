import SwiftUI

struct ContentView: View {
    @StateObject private var store = SmartBiteStore()
    @StateObject private var social = SocialStore()
    @State private var selected: BiteTab = .camera
    @Environment(\.scenePhase) private var scenePhase
    @State private var restoring = true
    @State private var account = false
    enum BiteTab: String, CaseIterable {
        case camera = "Camera", ingredients = "Ingredients", recipes = "Recipes", feed = "Friends"
        var icon: String {
            switch self {
            case .camera: return "camera"
            case .ingredients: return "list.bullet"
            case .recipes: return "fork.knife"
            case .feed: return "person.2"
            }
        }
    }
    var body: some View {
        Group {
            if restoring {
                VStack(spacing: 28) { SmartBiteBrand(); ProgressView().accessibilityLabel("Signing in") }.frame(maxWidth: .infinity, maxHeight: .infinity).background(BiteStyle.cream)
            } else if social.userID == nil {
                SignInView()
            } else {
                VStack(spacing: 0) {
                    TabView(selection: $selected) {
                        NavigationStack { CameraView().toolbar { accountButton } }.toolbar(.hidden, for: .tabBar).tag(BiteTab.camera)
                        NavigationStack { IngredientsView(images: []).toolbar { accountButton } }.toolbar(.hidden, for: .tabBar).tag(BiteTab.ingredients)
                        NavigationStack { RecipeResultsView(ingredients: store.pantry).toolbar { accountButton } }.toolbar(.hidden, for: .tabBar).tag(BiteTab.recipes)
                        NavigationStack { SocialFeedView() }.toolbar(.hidden, for: .tabBar).tag(BiteTab.feed)
                    }.toolbar(.hidden, for: .tabBar)
                    HStack(spacing: 0) {
                        ForEach(BiteTab.allCases, id: \.self) { tab in
                            Button { selected = tab } label: {
                                VStack(spacing: 5) {
                                    Image(systemName: tab.icon).font(.system(size: 19, weight: selected == tab ? .semibold : .regular))
                                    .overlay(alignment: .topTrailing) {
                                        if tab == .feed && social.unreadActivity > 0 {
                                            Circle().fill(BiteStyle.green).frame(width: 8, height: 8).offset(x: 5, y: -3)
                                        }
                                    }
                                    Text(tab.rawValue).font(.system(size: 11, weight: selected == tab ? .bold : .regular))
                                }.foregroundStyle(selected == tab ? BiteStyle.green : BiteStyle.ink.opacity(0.7))
                                    .frame(maxWidth: .infinity).frame(minHeight: 54).contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityAddTraits(selected == tab ? .isSelected : [])
                        }
                    }.padding(.horizontal, 12).background(.white).overlay(alignment: .top) { Divider() }
                }.background(BiteStyle.cream)
            }
        }
        .environmentObject(store).environmentObject(social)
        .font(BiteStyle.body).foregroundStyle(BiteStyle.ink).tint(BiteStyle.green).preferredColorScheme(.light)
        .task { await social.restore(); restoring = false }
        .sheet(isPresented: $account) { NavigationStack { AccountView().toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { account = false } } } }.environmentObject(social).environmentObject(store).font(BiteStyle.body).foregroundStyle(BiteStyle.ink).tint(BiteStyle.green).preferredColorScheme(.light).presentationDragIndicator(.visible) }
        .onChange(of: store.recipeTabRequest) { _, _ in selected = .recipes }
        .onChange(of: social.userID) { _, id in
            if id == nil { social.stopLive(); account = false; selected = .camera }
            else if scenePhase == .active { social.startLive() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { social.startLive(); Task { await social.refreshFeed() } }
            else { social.stopLive() }
        }
        .alert("SmartBite", isPresented: Binding(get: { social.message != nil }, set: { if !$0 { social.message = nil } })) {
            Button("OK") { social.message = nil }
        } message: { Text(social.message ?? "") }
    }
    private var accountButton: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button { account = true } label: { Image(systemName: "person.crop.circle").font(.system(size: 24)) }
                .foregroundStyle(selected == .camera ? Color.white : BiteStyle.green).accessibilityLabel("Account")
        }
    }
}
