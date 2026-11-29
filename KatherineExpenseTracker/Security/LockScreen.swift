import SwiftUI
#if os(iOS)
import UIKit
#endif

/// What shows over the app while it's locked, and in the app switcher while the lock is on.
struct LockScreen: View {
    @Environment(\.colorScheme) private var scheme
    private let lock = AppLock.shared

    var body: some View {
        let p = Palette.of(scheme)
        VStack(spacing: 0) {
            Spacer()
            Image(systemName: "lock.fill")
                .font(.system(size: 26, weight: .semibold))
                .frame(width: 72, height: 72)
                .background(p.card, in: .circle)
            Text("Kuarta")
                .font(.outfit(28, .bold))
                .padding(.top, 18)
            Text("Locked")
                .font(.outfit(15))
                .foregroundStyle(p.muted)
                .padding(.top, 2)
                .opacity(lock.isLocked ? 1 : 0)
            Spacer()
            Button {
                Task { await lock.unlock() }
            } label: {
                Label("Unlock with \(AppLock.methodName)", systemImage: AppLock.methodIcon)
                    .font(.outfit(13, .semibold)).tracking(2).textCase(.uppercase)
                    .foregroundStyle(p.bg)
                    .padding(.horizontal, 26).frame(height: 60)
                    .background(p.fg, in: .capsule)
                    .shadow(color: .black.opacity(scheme == .dark ? 0.5 : 0.28), radius: 14, y: 12)
            }
            .buttonStyle(.plain)
            .disabled(lock.isAuthenticating)
            .opacity(lock.isLocked ? 1 : 0)
            .padding(.bottom, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(p.fg)
        .background(p.bg.ignoresSafeArea())
        .font(.outfit(17))
    }
}

/// Puts the lock screen over the app when it's locked, hides the content in the app switcher while
/// the lock is on, and asks to unlock whenever the app comes back.
struct AppLockCover: ViewModifier {
    @Environment(\.scenePhase) private var phase
    @AppStorage(AppLock.key) private var enabled = false
    private let lock = AppLock.shared

    private var show: Bool {
        #if os(iOS)
        // Inactive is when iOS takes the app switcher picture. Skip it while turning the lock off,
        // when the Face ID prompt itself makes the app inactive.
        lock.isLocked || (enabled && phase != .active && !lock.isAuthenticating)
        #else
        lock.isLocked
        #endif
    }

    func body(content: Content) -> some View {
        content
            #if os(iOS)
            // A window of its own, so it also covers open sheets and alerts.
            .background(LockWindowHost(show: show, locked: lock.isLocked))
            #else
            .overlay {
                if show { LockScreen().transition(.opacity) }
            }
            .animation(.easeOut(duration: 0.2), value: show)
            #endif
            .onChange(of: phase, initial: true) { _, now in
                if now == .active { Task { await lock.unlock() } }
            }
    }
}

extension View {
    func appLockCover() -> some View { modifier(AppLockCover()) }
}

#if os(iOS)
/// Finds the window scene this view lives in and shows the lock screen in a window above it.
private struct LockWindowHost: UIViewRepresentable {
    let show: Bool
    let locked: Bool

    func makeUIView(context: Context) -> LockWindowAnchor { LockWindowAnchor() }

    func updateUIView(_ view: LockWindowAnchor, context: Context) {
        view.update(show: show, locked: locked)
    }
}

private final class LockWindowAnchor: UIView {
    private var show = false
    private var locked = false
    private var cover: UIWindow?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        apply()
    }

    func update(show: Bool, locked: Bool) {
        self.show = show
        self.locked = locked
        apply()
    }

    private func apply() {
        guard let scene = window?.windowScene else { return }
        if show {
            let cover = self.cover ?? makeCover(in: scene)
            self.cover = cover
            cover.layer.removeAllAnimations()
            cover.alpha = 1
            cover.isHidden = false
            // Put the keyboard away so nothing can be typed into the hidden screen.
            if locked { window?.endEditing(true) }
        } else if let cover, !cover.isHidden {
            UIView.animate(withDuration: 0.2, animations: { cover.alpha = 0 }) { [weak self] _ in
                guard self?.show == false else { return }
                cover.isHidden = true
                cover.alpha = 1
            }
        }
    }

    private func makeCover(in scene: UIWindowScene) -> UIWindow {
        let cover = UIWindow(windowScene: scene)
        cover.windowLevel = .alert + 1
        let host = UIHostingController(rootView: LockScreen())
        host.view.backgroundColor = .clear
        cover.rootViewController = host
        cover.isHidden = true
        return cover
    }
}
#endif
