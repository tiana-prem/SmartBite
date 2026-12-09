import SwiftUI

struct ReviewPhotosView: View {
    @EnvironmentObject private var store: SmartBiteStore
    @Binding var images: [IdentifiableImage]
    @Binding var selectedIndex: Int
    @Binding var isPresented: Bool
    var body: some View {
        VStack(spacing: 20) {
            BiteHeader(title: "Your photos", subtitle: "Review your shelf before finding ingredients.")
            TabView(selection: $selectedIndex) {
                ForEach(Array(images.enumerated()), id: \.element.id) { index, item in
                    Image(uiImage: item.image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 20)).padding(.horizontal, 4).tag(index)
                }
            }.tabViewStyle(.page(indexDisplayMode: .never))
            Text("\(images.isEmpty ? 0 : selectedIndex + 1) of \(images.count)").font(.subheadline).foregroundStyle(.secondary)
            if !images.isEmpty {
                Button("Remove this photo", role: .destructive) {
                    images.remove(at: min(selectedIndex, images.count - 1))
                    selectedIndex = min(selectedIndex, max(0, images.count - 1))
                }
            }
            Text("Up to 3 photos per scan. Photos are sent securely to OpenAI to identify ingredients. Review the results before using them.")
                .font(.footnote).foregroundStyle(.secondary)
            NavigationLink { IngredientsView(images: images) } label: { Text("Find ingredients").frame(maxWidth: .infinity) }.buttonStyle(BitePill()).disabled(images.isEmpty || images.count > 3)
        }.padding(20).background(BiteStyle.cream).navigationBarTitleDisplayMode(.inline)
            .onChange(of: store.recipeTabRequest) { _, _ in isPresented = false }
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button("Close") { isPresented = false } } }
    }
}
