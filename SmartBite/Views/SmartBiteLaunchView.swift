import SwiftUI

struct SmartBiteBrand: View {
    var body: some View {
        VStack(spacing: 0) {
            Image("SmartBiteMark")
                .resizable().scaledToFit().frame(width: 190, height: 190)
                .accessibilityHidden(true)
            Text("smartbite")
                .font(.system(size: 38, weight: .bold, design: .rounded))
                .tracking(-1.5)
                .foregroundStyle(BiteStyle.green)
        }
    }
}

struct SmartBiteLaunchView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showingIntro = true
    @State private var appeared = false

    var body: some View {
        ZStack {
            ContentView()
                .allowsHitTesting(!showingIntro)
                .accessibilityHidden(showingIntro)
            if showingIntro {
                ZStack {
                    Color.white.ignoresSafeArea()
                    SmartBiteBrand()
                        .scaleEffect(reduceMotion ? 1 : (appeared ? 1 : 0.84))
                        .offset(y: reduceMotion ? 0 : (appeared ? 0 : 14))
                        .opacity(appeared ? 1 : 0)
                }
                .transition(.opacity)
                .zIndex(1)
            }
        }
        .task {
            guard showingIntro else { return }
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.65, dampingFraction: 0.7)) {
                appeared = true
            }
            do { try await Task.sleep(for: .milliseconds(reduceMotion ? 650 : 1400)) }
            catch { return }
            withAnimation(.easeOut(duration: 0.3)) { showingIntro = false }
        }
    }
}
