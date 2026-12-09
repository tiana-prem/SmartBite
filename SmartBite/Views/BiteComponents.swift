import SwiftUI

struct BiteHeader: View {
    let title: String
    var subtitle = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(BiteStyle.title)
            if !subtitle.isEmpty { Text(subtitle).font(.subheadline).foregroundStyle(BiteStyle.ink.opacity(0.7)) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
struct BitePill: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 15, weight: .bold)).padding(.horizontal, 22).padding(.vertical, 13)
            .foregroundStyle(.white).background(BiteStyle.green, in: RoundedRectangle(cornerRadius: 10)).opacity(!enabled ? 0.45 : (configuration.isPressed ? 0.7 : 1))
    }
}
struct BiteSegments: View {
    let labels: [String]
    @Binding var selection: Int
    var body: some View {
        HStack(spacing: 24) {
            ForEach(labels.indices, id: \.self) { index in
                Button { selection = index } label: {
                    VStack(spacing: 10) {
                        Text(labels[index]).font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(selection == index ? BiteStyle.ink : .secondary)
                        Rectangle().fill(selection == index ? BiteStyle.ink : .clear).frame(height: 2)
                    }.fixedSize(horizontal: true, vertical: false)
                }.buttonStyle(.plain).accessibilityAddTraits(selection == index ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }.overlay(alignment: .bottom) { Rectangle().fill(Color.gray.opacity(0.15)).frame(height: 0.5) }

    }
}
extension View {
    func biteCard() -> some View { padding(16).background(.white, in: RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.gray.opacity(0.16), lineWidth: 0.5)) }
    func biteField() -> some View { padding(13).background(BiteStyle.sage, in: RoundedRectangle(cornerRadius: 10)) }
}
struct BiteAvatar: View {
    @EnvironmentObject private var social: SocialStore
    let name: String
    var path: String? = nil
    var size: CGFloat = 36
    @State private var image: UIImage?
    var body: some View {
        Group {
            if let image { Image(uiImage: image).resizable().scaledToFill() }
            else { Image(systemName: "person.fill").resizable().scaledToFit().padding(size * 0.22).foregroundStyle(BiteStyle.green) }
        }.frame(width: size, height: size).background(BiteStyle.sage).clipShape(Circle())
            .accessibilityLabel("\(name)’s profile photo")
            .task(id: path) {
                image = nil
                guard let path else { return }
                if let data = try? await social.postImage(path, bucket: "avatars"), !Task.isCancelled { image = UIImage(data: data) }
            }
    }
}
