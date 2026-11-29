import SwiftUI

/// Where each spotlit view is, collected from `.tourSpot(_:)` up to the screen's `.tourOverlay(_:)`.
struct TourSpotKey: PreferenceKey {
    static let defaultValue: [TourSpot: Anchor<CGRect>] = [:]
    static func reduce(value: inout [TourSpot: Anchor<CGRect>], nextValue: () -> [TourSpot: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    /// Marks this view as one the tour can spotlight.
    func tourSpot(_ spot: TourSpot) -> some View {
        anchorPreference(key: TourSpotKey.self, value: .bounds) { [spot: $0] }
    }

    /// Draws the tour's spotlight and card over this screen while one of its steps is showing.
    /// `ready` holds Next back on steps that need something done first, like typing an amount.
    func tourOverlay(_ screen: Tour.Screen, ready: [Tour.Step: Bool] = [:]) -> some View {
        modifier(TourOverlay(screen: screen, ready: ready))
    }
}

private struct TourOverlay: ViewModifier {
    let screen: Tour.Screen
    let ready: [Tour.Step: Bool]
    private let tour = Tour.shared

    func body(content: Content) -> some View {
        content.overlayPreferenceValue(TourSpotKey.self) { anchors in
            if let step = tour.step, step.screen == screen {
                GeometryReader { geo in
                    // A spot that isn't laid out (an empty budget row) has no size: show the card on its own.
                    let rect = anchors[step.spot].map { geo[$0] }.flatMap { $0.width > 1 && $0.height > 1 ? $0 : nil }
                    TourLayer(step: step, spot: rect, size: geo.size, safeTop: geo.safeAreaInsets.top,
                              safeBottom: geo.safeAreaInsets.bottom, ready: ready[step] ?? true)
                }
                .transition(.opacity)
            }
        }
    }
}

/// The dimmed screen with a hole over the spotlit view, and the step's card above or below it.
/// Taps inside the hole reach the real button; taps on the dimmed part do nothing.
private struct TourLayer: View {
    let step: Tour.Step
    /// The spotlit view's frame, or nil when it isn't on screen (the card then sits in the middle).
    let spot: CGRect?
    let size: CGSize
    let safeTop: CGFloat
    let safeBottom: CGFloat
    let ready: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    private var hole: CGRect? { spot?.insetBy(dx: -8, dy: -8) }
    private var radius: CGFloat { min((hole?.height ?? 0) / 2, 24) }

    var body: some View {
        let full = CGRect(origin: .zero, size: size).insetBy(dx: -60, dy: -max(safeTop, safeBottom) - 60)
        let dim = Path { path in
            path.addRect(full)
            if let hole { path.addRoundedRect(in: hole, cornerSize: CGSize(width: radius, height: radius), style: .continuous) }
        }
        ZStack(alignment: .topLeading) {
            dim
                .fill(Color.black.opacity(scheme == .dark ? 0.66 : 0.52), style: FillStyle(eoFill: true))
                .contentShape(dim, eoFill: true)
                // Swallow taps and drags outside the spotlight.
                .onTapGesture {}
                .accessibilityHidden(true)

            if let hole {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(.white.opacity(0.9), lineWidth: 2)
                    .shadow(color: .white.opacity(0.45), radius: 10)
                    .frame(width: hole.width, height: hole.height)
                    // Doing-steps pulse gently, to say "tap here".
                    .scaleEffect(pulse ? 1.04 : 1)
                    .offset(x: hole.minX, y: hole.minY)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }

            placedCard
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .onAppear(perform: startPulse)
        .onChange(of: step) { startPulse() }
    }

    private func startPulse() {
        pulse = false
        guard case .tap = step.advance, !reduceMotion else { return }
        withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true }
    }

    /// Below the spotlight when it's in the top half, above it otherwise.
    @ViewBuilder
    private var placedCard: some View {
        let card = TourCard(step: step, ready: ready)
            .frame(maxWidth: 380)
            .padding(.horizontal, 16)
            .frame(width: size.width)
        if let hole {
            if hole.midY < size.height * 0.5 {
                VStack(spacing: 0) {
                    Color.clear.frame(height: min(hole.maxY + 14, size.height - 200))
                    card
                    Spacer(minLength: 0)
                }
            } else {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    card
                    Color.clear.frame(height: max(size.height - hole.minY + 14, safeBottom + 12))
                }
            }
        } else {
            VStack { Spacer(); card; Spacer() }
        }
    }
}

/// The step's card: step count and Skip, title and message, then Next (or what to tap).
private struct TourCard: View {
    let step: Tour.Step
    let ready: Bool
    private let tour = Tour.shared
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let p = Palette.of(scheme)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if let pos = tour.position {
                    Text("\(pos.index) OF \(pos.count)")
                        .font(.outfit(11, .semibold)).tracking(1.8)
                        .foregroundStyle(p.muted)
                        .accessibilityLabel("Step \(pos.index) of \(pos.count)")
                }
                Spacer()
                Button("Skip tour") { tour.skip() }
                    .buttonStyle(.plain)
                    .font(.outfit(13, .medium))
                    .foregroundStyle(p.muted)
                    .frame(minHeight: 32)
                    .contentShape(.rect)
            }
            Text(step.title)
                .font(.outfit(19, .bold))
                .accessibilityAddTraits(.isHeader)
            Text(step.message)
                .font(.outfit(14))
                .foregroundStyle(p.muted)
                .fixedSize(horizontal: false, vertical: true)
            footer(p).padding(.top, 6)
        }
        .padding(.horizontal, 18)
        .padding(.top, 10)
        .padding(.bottom, 16)
        .foregroundStyle(p.fg)
        .background(p.card, in: .rect(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 20, y: 10)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func footer(_ p: Palette) -> some View {
        switch step.advance {
        case .tap(let hint):
            Label(hint, systemImage: "hand.tap")
                .font(.outfit(13, .semibold))
                .foregroundStyle(p.fg)
        case .next:
            let last = tour.position.map { $0.index == $0.count } ?? false
            HStack {
                if !ready {
                    Text(step.waitingHint)
                        .font(.outfit(13))
                        .foregroundStyle(p.muted)
                        .transition(.opacity)
                }
                Spacer()
                Button { last ? tour.finish() : tour.next() } label: {
                    Text(last ? "Done" : "Next")
                        .font(.outfit(13, .semibold)).tracking(1.6).textCase(.uppercase)
                        .foregroundStyle(p.bg)
                        .padding(.horizontal, 22).frame(height: 40)
                        .background(p.fg, in: .capsule)
                }
                .buttonStyle(.plain)
                .disabled(!ready)
                .opacity(ready ? 1 : 0.35)
            }
            .animation(.easeOut(duration: 0.15), value: ready)
        }
    }
}
