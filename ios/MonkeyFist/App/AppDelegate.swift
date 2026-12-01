// App entry. A UIKit scene hosts the SwiftUI views in a UIHostingController
// subclass, because the system-gesture preferences from the touch notes are
// view-controller overrides that SwiftUI's own App lifecycle does not expose:
// - preferredScreenEdgesDeferringSystemGestures: during a puzzle the board's
//   edge swipes take precedence over the system's first swipe (deferral, not a
//   lock: a second swipe still reaches the system).
// - prefersHomeIndicatorAutoHidden: the indicator fades during a puzzle.
// Both are updated when the screen changes.
import MonkeyFistCore
import OSLog
import SwiftUI
import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: "Default", sessionRole: session.role)
        config.delegateClass = SceneDelegate.self
        return config
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var app: AppModel?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let app = AppModel()
        self.app = app
        // `-level N` opens Journey level N directly (screenshots, testing).
        let level = UserDefaults.standard.integer(forKey: "level")
        if level > 0 { app.play(journeyCode, level - 1) }
        let root = RootHostingController(app: app)
        let window = TraceWindow(windowScene: scene)
        window.rootViewController = root
        window.overrideUserInterfaceStyle = .dark
        window.makeKeyAndVisible()
        self.window = window
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        // Let the first frame draw before the audio engine is built.
        DispatchQueue.main.async { self.app?.audio.resume() }
    }
    func sceneWillResignActive(_ scene: UIScene) { app?.audio.suspend() }
}

final class RootHostingController: UIHostingController<AnyView> {
    private let app: AppModel

    init(app: AppModel) {
        self.app = app
        super.init(rootView: AnyView(RootView().environment(app)))
        view.backgroundColor = UIColor(Theme.background)
        app.chromeChanged = { [weak self] in
            self?.setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
            self?.setNeedsUpdateOfHomeIndicatorAutoHidden()
        }
    }

    @MainActor required dynamic init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { app.playing ? .all : [] }
    override var prefersHomeIndicatorAutoHidden: Bool { app.playing }
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
}

/// Logs the time from process start to the first drawn screen, for REPORT.md:
/// `xcrun simctl spawn booted log show --last 1m --predicate 'subsystem == "com.creationix.monkeyfist.native"'`
enum LaunchTimer {
    private static var logged = false
    static func firstFrame() {
        guard !logged else { return }
        logged = true
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return }
        let start = info.kp_proc.p_starttime
        let started = Double(start.tv_sec) + Double(start.tv_usec) / 1e6
        let ms = (Date().timeIntervalSince1970 - started) * 1000
        Logger(subsystem: "com.creationix.monkeyfist.native", category: "launch")
            .notice("first frame \(ms, format: .fixed(precision: 0), privacy: .public) ms after process start")
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        Group {
            switch app.screen {
            case .levels:
                LevelsView()
            case .game(let code, let index):
                GameScreen(app: app, code: code, index: index).id("\(code)/\(index)")
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(app.playing)
        .persistentSystemOverlays(app.playing ? .hidden : .automatic)
        .sheet(isPresented: $app.settingsOpen) { SettingsView() }
    }
}
