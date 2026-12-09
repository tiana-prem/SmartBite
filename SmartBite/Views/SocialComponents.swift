import SwiftUI

enum SocialSurface {
    static let background = Color.white
}

struct SocialActionStyle: ButtonStyle {
    var secondary = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.subheadline.weight(.semibold))
            .padding(.horizontal, 18).frame(minHeight: 44)
            .foregroundStyle(secondary ? BiteStyle.green : .white)
            .background(secondary ? BiteStyle.green.opacity(0.08) : BiteStyle.green, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(secondary ? BiteStyle.green.opacity(0.2) : .clear, lineWidth: 1))
            .opacity(enabled ? (configuration.isPressed ? 0.72 : 1) : 0.45)
    }
}

struct SocialSegments: View {
    let labels: [String]
    @Binding var selection: Int
    var body: some View {
        HStack(spacing: 4) {
            ForEach(labels.indices, id: \.self) { index in
                Button { selection = index } label: {
                    Text(labels[index]).font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(selection == index ? .white : BiteStyle.green)
                        .background(selection == index ? BiteStyle.green : .clear, in: RoundedRectangle(cornerRadius: 12))
                }.buttonStyle(.plain).accessibilityAddTraits(selection == index ? .isSelected : [])
            }
        }.padding(5).background(BiteStyle.green.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
    }
}

struct SocialPostTimestamp: View {
    let date: Date
    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            Text(label(at: context.date))
        }
    }
    private func label(at now: Date) -> String {
        let minutes = max(0, Int(now.timeIntervalSince(date) / 60))
        if minutes < 1 { return "Just now" }
        if minutes < 60 { return "\(minutes)m ago" }
        if minutes < 1440 { return "\(minutes / 60)h ago" }
        if minutes < 10080 { return "\(minutes / 1440)d ago" }
        return date.formatted(.dateTime.month(.abbreviated).day().year())
    }
}
