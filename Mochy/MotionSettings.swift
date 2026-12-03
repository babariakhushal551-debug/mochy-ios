import SwiftUI

// Android references: AppMotion.kt, CustomisationEffects.kt, and CustomisationLivePreviews.kt.
struct MochyMotion: Equatable {
    static let rates = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2]
    static let enabledKey = "mochyAnimationsEnabled"
    static let rateKey = "mochyAnimationRate"

    let enabled: Bool
    let rate: Double

    init(enabled: Bool, rate: Double) {
        self.enabled = enabled
        let validRate = rate.isFinite ? min(2, max(0.5, rate)) : 1
        self.rate = Self.rates.min { abs($0 - validRate) < abs($1 - validRate) } ?? 1
    }

    func animate(_ animation: Animation) -> Animation? {
        enabled ? animation.speed(rate) : nil
    }

    func seconds(_ duration: Double) -> Double {
        duration / rate
    }

    var label: String {
        rate.formatted(.number.precision(.fractionLength(0...2))) + "x"
    }
}

private struct MochyMotionKey: EnvironmentKey {
    static let defaultValue = MochyMotion(enabled: true, rate: 1)
}

extension EnvironmentValues {
    var mochyMotion: MochyMotion {
        get { self[MochyMotionKey.self] }
        set { self[MochyMotionKey.self] = newValue }
    }
}

struct MochyMotionScope: ViewModifier {
    @AppStorage(MochyMotion.enabledKey) private var enabled = true
    @AppStorage(MochyMotion.rateKey) private var rate = 1.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.environment(\.mochyMotion, MochyMotion(enabled: enabled && !reduceMotion, rate: rate))
    }
}

struct AnimationSettingsSection: View {
    @AppStorage(MochyMotion.enabledKey) private var enabled = true
    @AppStorage(MochyMotion.rateKey) private var storedRate = 1.0
    @Environment(\.mochyMotion) private var motion

    private let card = Color(red: 28 / 255, green: 28 / 255, blue: 30 / 255)

    var body: some View {
        VStack(spacing: 11) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Animation").font(MochyUI.font(15, .semibold))
                        .accessibilityHidden(true)
                    Spacer()
                    Toggle("Animation", isOn: $enabled)
                        .labelsHidden()
                        .tint(.gray)
                        .accessibilityIdentifier("app-animation-toggle")
                }

                Text(motion.rate == 1 ? "Follows your phone’s animation speed" : "On top of your phone’s animation speed")
                    .font(MochyUI.font(10, .medium))
                    .foregroundStyle(.white.opacity(0.5))
                    .padding(.trailing, 141)

                if enabled && !motion.enabled {
                    Text("Reduce Motion is on")
                        .font(MochyUI.font(13))
                        .foregroundStyle(.white.opacity(0.6))
                }

                Spacer(minLength: 0)
                Text(motion.enabled ? motion.label : "Off")
                    .font(MochyUI.font(32, .bold))
                    .accessibilityIdentifier("app-animation-value")
            }
            .padding(.leading, 22)
            .padding(.trailing, 18)
            .padding(.top, 16)
            .padding(.bottom, 24)
            .frame(minHeight: 187)
            .overlay(alignment: .bottomTrailing) {
                AnimationSettingsPreview()
                    .frame(width: 133, height: 129)
                    .background(Color(red: 43 / 255, green: 43 / 255, blue: 45 / 255))
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 15, topTrailingRadius: 15))
                    .overlay {
                        LinearGradient(stops: [.init(color: .clear, location: 0.72), .init(color: card, location: 1)],
                                       startPoint: .top, endPoint: .bottom)
                    }
                    .padding(.trailing, 18)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .background(card, in: RoundedRectangle(cornerRadius: 22))

            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("Animation speed").font(MochyUI.font(13, .bold))
                    Spacer(minLength: 8)
                    Text(motion.label)
                        .font(MochyUI.font(13, .bold))
                        .foregroundStyle(.white.opacity(0.7))
                        .monospacedDigit()
                        .accessibilityIdentifier("app-animation-rate-value")
                }
                let index = MochyMotion.rates.firstIndex(of: motion.rate) ?? 2
                let last = MochyMotion.rates.count - 1
                CustomisationSlider(title: "Animation speed", value: motion.label, fraction: CGFloat(index) / CGFloat(last),
                                    enabled: enabled, change: { fraction in
                    storedRate = MochyMotion.rates[Int((CGFloat(last) * fraction).rounded())]
                }, adjust: { direction in
                    let offset = direction == .increment ? 1 : -1
                    storedRate = MochyMotion.rates[max(0, min(last, index + offset))]
                })
                .accessibilityIdentifier("app-animation-speed")
                .sensoryFeedback(.selection, trigger: motion.rate)
                HStack {
                    Text("slower")
                    Spacer()
                    Text("faster")
                }
                .font(MochyUI.font(9, .medium))
                .foregroundStyle(.white.opacity(0.5))
                .accessibilityHidden(true)
            }
            .padding(.horizontal, 22)
            .padding(.top, 16)
            .padding(.bottom, 12)
            .disabled(!enabled)
            .background(card, in: RoundedRectangle(cornerRadius: 20))
            .opacity(enabled ? 1 : 0.45)
        }
    }
}

struct CustomisationSlider: View {
    let title: String
    let value: String
    let fraction: CGFloat
    let enabled: Bool
    let change: (CGFloat) -> Void
    let adjust: (AccessibilityAdjustmentDirection) -> Void

    var body: some View {
        GeometryReader { track in
            let width = track.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.2)).frame(height: 3)
                Capsule().fill(.white).frame(width: max(3, width * fraction), height: 3)
            }
            .frame(height: track.size.height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let fraction = min(1, max(0, drag.location.x / max(1, width)))
                change(fraction)
            }, including: enabled ? .gesture : .none)
        }
        .frame(height: 28)
        .accessibilityElement()
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .accessibilityAdjustableAction { direction in
            if enabled { adjust(direction) }
        }
    }
}

private struct AnimationSettingsPreview: View {
    @Environment(\.mochyMotion) private var motion
    @Environment(\.scenePhase) private var scenePhase
    @State private var atEnd = false

    var body: some View {
        GeometryReader { frame in
            Capsule()
                .fill(.white.opacity(0.10))
                .frame(width: max(0, frame.size.width - 32), height: 2)
                .position(x: frame.size.width / 2, y: frame.size.height / 2 - 14)
            Circle()
                .fill(.white)
                .frame(width: 26, height: 26)
                .position(x: atEnd ? frame.size.width - 23 : 23, y: frame.size.height / 2 - 14)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: scenePhase == .active ? motion : nil) {
            guard motion.enabled, scenePhase == .active else { return }
            do {
                try await Task.sleep(for: .milliseconds(650))
                while !Task.isCancelled {
                    withAnimation(motion.animate(.interpolatingSpring(stiffness: 200, damping: 17.5))) {
                        atEnd.toggle()
                    }
                    try await Task.sleep(for: .seconds(motion.seconds(0.55) + 0.65))
                }
            } catch {
                // Switching the setting or leaving this screen cancels the preview.
            }
        }
    }
}
