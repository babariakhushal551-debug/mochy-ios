import SwiftUI

// The default mark and stagger from Android LaunchIntro.kt.
private struct LaunchTarget: PreferenceKey {
    static let defaultValue = CGRect.zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if !next.isEmpty { value = next }
    }
}

private struct LaunchPhase: EnvironmentKey {
    static let defaultValue = true
}

private struct LaunchLanded: EnvironmentKey {
    static let defaultValue = true
}

private extension EnvironmentValues {
    var launchRevealed: Bool {
        get { self[LaunchPhase.self] }
        set { self[LaunchPhase.self] = newValue }
    }
    var launchLanded: Bool {
        get { self[LaunchLanded.self] }
        set { self[LaunchLanded.self] = newValue }
    }
}

struct LaunchMotion: ViewModifier {
    @Environment(\.mochyMotion) private var motion
    private var reduceMotion: Bool { !motion.enabled }
    @State private var target = CGRect.zero
    @State private var fly = false
    @State private var shrink = false
    @State private var reveal = false
    @State private var done = false

    func body(content: Content) -> some View {
        content
            .environment(\.launchRevealed, reveal || reduceMotion || done)
            .environment(\.launchLanded, reduceMotion || done)
            .coordinateSpace(name: "mochy-launch")
            .onPreferenceChange(LaunchTarget.self) { target = $0 }
            .overlay {
                if !reduceMotion && !done {
                    GeometryReader { bounds in
                        let start = CGPoint(x: bounds.size.width / 2, y: bounds.size.height / 2)
                        let end = target.isEmpty ? CGPoint(x: 41, y: bounds.safeAreaInsets.top + 26) :
                            CGPoint(x: target.midX, y: target.midY)
                        ZStack {
                            Color.black.opacity(reveal ? 0 : 1).ignoresSafeArea()
                            MochyGlyph(name: "MochyMark", width: 112, height: 116)
                                .foregroundStyle(.white)
                                .scaleEffect(shrink ? 0.241 : 1)
                                .position(fly ? end : start)
                        }
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                    }
                }
            }
            .task(id: motion) {
                guard !done else { return }
                if reduceMotion { done = true; return }
                do { try await Task.sleep(for: .seconds(motion.seconds(0.12))) } catch { return }
                withAnimation(motion.animate(.timingCurve(0.55, 0, 0.1, 1, duration: 0.66))) { fly = true }
                withAnimation(motion.animate(.timingCurve(0.45, 0, 0.1, 1, duration: 0.66))) { shrink = true }
                do { try await Task.sleep(for: .seconds(motion.seconds(0.08))) } catch { return }
                withAnimation(motion.animate(.easeOut(duration: 0.52))) { reveal = true }
                do { try await Task.sleep(for: .seconds(motion.seconds(0.58))) } catch { return }
                done = true
            }
    }
}

private struct LaunchRise: ViewModifier {
    @Environment(\.mochyMotion) private var motion
    @Environment(\.launchRevealed) private var revealed
    let order: Int

    func body(content: Content) -> some View {
        content.opacity(revealed ? 1 : 0)
            .offset(y: revealed ? 0 : 56)
            .animation(motion.animate(.timingCurve(0.2, 0, 0, 1, duration: 0.52).delay(Double(order) * 0.05)), value: revealed)
    }
}

private struct LaunchMark: ViewModifier {
    @Environment(\.launchLanded) private var landed
    func body(content: Content) -> some View {
        content.opacity(landed ? 1 : 0).background {
            GeometryReader { geometry in
                Color.clear.preference(key: LaunchTarget.self, value: geometry.frame(in: .named("mochy-launch")))
            }
        }
    }
}

extension View {
    func mochyLaunchMark() -> some View {
        modifier(LaunchMark())
    }

    func mochyLaunchRise(_ order: Int) -> some View { modifier(LaunchRise(order: order)) }
}
