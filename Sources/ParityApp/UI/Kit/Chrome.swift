import AppKit
import SwiftUI

/// The parts of a window that the app draws itself. The system keeps only the three window buttons.
enum Chrome { static let barHeight: CGFloat = 58, buttonsWidth: CGFloat = 96 }

/// Puts the window buttons in the middle of the app's own bar and keeps them there.
struct WindowChrome: NSViewRepresentable {
    var barHeight = Chrome.barHeight
    var onFullScreen: (Bool) -> Void = { _ in }
    /// The window came to the front.
    var onFront: () -> Void = {}

    func makeNSView(context: Context) -> ChromeView {
        let view = ChromeView()
        view.barHeight = barHeight
        view.onFullScreen = onFullScreen
        view.onFront = onFront
        return view
    }

    func updateNSView(_ view: ChromeView, context: Context) { view.arrange() }

    final class ChromeView: NSView {
        var barHeight = Chrome.barHeight
        var onFullScreen: (Bool) -> Void = { _ in }
        var onFront: () -> Void = {}
        private var tokens: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            tokens.forEach(NotificationCenter.default.removeObserver)
            tokens = []
            guard let window else { return }
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.titlebarSeparatorStyle = .none
            window.styleMask.insert(.fullSizeContentView)
            window.toolbar = nil
            func watch(_ name: Notification.Name, _ action: @escaping @MainActor (ChromeView) -> Void) {
                tokens.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { if let self { action(self) } }
                })
            }
            for name in [NSWindow.didResizeNotification, NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification, NSWindow.didEndLiveResizeNotification] {
                watch(name) { $0.arrange() }
            }
            // AppKit lays the buttons out again whenever it likes, for example when the appearance changes.
            if let button = window.standardWindowButton(.closeButton), let container = button.superview?.superview {
                for view in [button, container] {
                    view.postsFrameChangedNotifications = true
                    tokens.append(NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: view, queue: .main) { [weak self] _ in
                        MainActor.assumeIsolated { self?.arrangeSoon() }
                    })
                }
            }
            watch(NSWindow.didBecomeKeyNotification) { $0.onFront() }
            if window.isKeyWindow || NSApp.keyWindow == nil { onFront() }
            watch(NSWindow.willEnterFullScreenNotification) { $0.onFullScreen(true) }
            watch(NSWindow.willExitFullScreenNotification) { $0.onFullScreen(false) }
            watch(NSWindow.didExitFullScreenNotification) { $0.arrange() }
            arrange()
            arrangeSoon()
        }

        private func arrangeSoon() { DispatchQueue.main.async { [weak self] in self?.arrange() } }

        func arrange() {
            guard let window, !window.styleMask.contains(.fullScreen) else { return }
            // The Settings window brings its title back with every change of its content.
            if window.titleVisibility != .hidden { window.titleVisibility = .hidden }
            let buttons = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap(window.standardWindowButton)
            guard let first = buttons.first, let container = first.superview?.superview else { return }
            var frame = container.frame
            frame.size.height = barHeight
            frame.origin.y = window.frame.height - barHeight
            if container.frame != frame { container.frame = frame }
            for (index, button) in buttons.enumerated() {
                let origin = CGPoint(x: 21 + CGFloat(index) * 20, y: ((barHeight - button.frame.height) / 2).rounded())
                if button.frame.origin != origin { button.setFrameOrigin(origin) }
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

/// Empty room in the bar moves the window, and a double click does what the system is set to.
struct DragArea: View {
    var body: some View {
        Color.clear.contentShape(.rect)
            .gesture(WindowDragGesture())
            .simultaneousGesture(TapGesture(count: 2).onEnded {
                switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
                case "Minimize": NSApp.keyWindow?.performMiniaturize(nil)
                case "None": break
                default: NSApp.keyWindow?.performZoom(nil)
                }
            })
            .accessibilityHidden(true)
    }
}

/// A sheet over the window, with the rest out of focus. Escape or a click beside it closes it.
struct PaperSheet<Content: View>: View {
    let maxSize: CGSize
    let close: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack {
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                Palette.ground.opacity(0.7)
            }
            .contentShape(.rect)
            .onTapGesture(perform: close)
            .accessibilityHidden(true)
            .transition(.opacity)
            content()
                .foregroundStyle(Palette.ink)
                .frame(maxWidth: maxSize.width, maxHeight: maxSize.height)
                .fixedSize(horizontal: false, vertical: maxSize.height == .infinity)
                .background(Palette.raised)
                .clipShape(.rect(cornerRadius: 14))
                .cardSurface(radius: 14)
                // Below the window's own buttons, whatever the height.
                .padding(EdgeInsets(top: 54, leading: 32, bottom: 32, trailing: 32))
                .accessibilityAddTraits(.isModal)
                .transition(Motion.isReduced ? .opacity : .offset(y: -6).combined(with: .opacity))
        }
    }
}
