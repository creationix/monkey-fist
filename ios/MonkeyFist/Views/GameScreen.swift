// The puzzle screen, laid out as on the web: the title and score above the board
// and the toolbar below it in portrait; on wide screens (wider than 6:5) the
// title and toolbar move to the left and the score to the right, so the board
// keeps the full height. The board fills the screen behind the controls.
import MonkeyFistGame
import SwiftUI

/// Lets SwiftUI buttons reach the UIKit board (Fit, input reset).
@MainActor final class BoardHandle {
    weak var view: BoardView?
}

struct BoardSurface: UIViewRepresentable {
    let controller: GameController
    let handle: BoardHandle
    var insets: UIEdgeInsets
    var highContrast: Bool
    var reduceMotion: Bool

    func makeUIView(context: Context) -> BoardView {
        let v = BoardView()
        handle.view = v
        v.onFrame = { [weak controller] in controller?.refresh() }
        v.onTap = { [weak controller] in controller?.tapped() }
        return v
    }

    func updateUIView(_ v: BoardView, context: Context) {
        handle.view = v
        if v.insets != insets { v.insets = insets }
        if v.renderer.highContrast != highContrast {
            v.renderer.highContrast = highContrast
            v.setNeedsDisplay()
        }
        v.reduceMotion = reduceMotion
        if v.game !== controller.game { v.game = controller.game }
    }
}

struct GameScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var controller: GameController
    @State private var handle = BoardHandle()

    init(app: AppModel, code: String, index: Int) {
        _controller = State(initialValue: app.controller(code, index))
    }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height * 1.2
            let safe = geo.safeAreaInsets
            let insets = wide
                ? UIEdgeInsets(top: safe.top + 14, left: safe.leading + 132, bottom: safe.bottom + 14,
                               right: safe.trailing + 110)
                : UIEdgeInsets(top: safe.top + 96, left: safe.leading + 12, bottom: safe.bottom + 92,
                               right: safe.trailing + 12)
            ZStack {
                PageBackground(highContrast: app.progress.highContrast)
                BoardSurface(controller: controller, handle: handle, insets: insets,
                             highContrast: app.progress.highContrast, reduceMotion: reduceMotion)
                    .ignoresSafeArea()
                    .accessibilityHidden(controller.finished != nil)
                if wide { wideHUD } else { tallHUD }
                if controller.game == nil { loading }
                if let stars = controller.finished { result(stars) }
            }
        }
        .task {
            await controller.load()
            handle.view?.game = controller.game
        }
        .onChange(of: app.settingsOpen) { _, open in
            handle.view?.resetInput()
            if open { app.audio.pauseMusic() } else {
                controller.applySettings()
                if controller.finished == nil { app.audio.resumeMusic() }
            }
        }
        .onChange(of: phase) { _, p in if p != .active { handle.view?.resetInput() } }
    }

    // MARK: - Pieces

    private var heading: some View {
        HStack(spacing: 10) {
            Button {
                app.click()
                app.screen = .levels
            } label: {
                Image(systemName: "chevron.left").font(.title3.weight(.semibold)).frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.text)
            .background(Circle().fill(Theme.button.opacity(0.8)))
            .accessibilityLabel("Levels")
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(controller.title).font(.title2.bold()).foregroundStyle(Theme.text)
                    Text("/ \(controller.set.count)").font(.subheadline).foregroundStyle(Theme.muted)
                }
                Label(controller.set.journey ? "Journey" : "Custom",
                      systemImage: controller.hex ? "hexagon" : "square")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
        }
    }

    private var gear: some View {
        Button {
            app.click()
            app.settingsOpen = true
        } label: {
            Image(systemName: "gearshape.fill").font(.title3).frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.text)
        .background(Circle().fill(Theme.button.opacity(0.8)))
        .accessibilityLabel("Settings")
    }

    private var score: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text("\(controller.taps) taps").font(.headline.monospacedDigit()).foregroundStyle(Theme.text)
            Text("par \(controller.par) · \(controller.ropesLeft) left").font(.caption.monospacedDigit())
                .foregroundStyle(Theme.muted)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var tools: some View {
        tool("Undo", "arrow.uturn.backward", badge: "\(controller.undos)", enabled: controller.canUndo,
             hint: "Costs one tap") { controller.undo() }
        tool("Hint", "lightbulb", badge: "+2", enabled: controller.canHint, hint: "Costs two taps") { controller.hint() }
        tool("Solve", "wand.and.stars", badge: "0★", enabled: controller.canSolve,
             hint: "Auto-solve this level for zero stars") { controller.solve() }
        tool("Restart", "arrow.counterclockwise", enabled: controller.game != nil, hint: "Restart this level") {
            controller.restart()
        }
        if controller.zoomed {
            tool("Fit", "arrow.down.right.and.arrow.up.left", enabled: true, hint: "Fit the board to the screen") {
                handle.view?.fit()
            }
        }
    }

    private func tool(_ title: String, _ icon: String, badge: String? = nil, enabled: Bool, hint: String,
                      action: @escaping () -> Void) -> some View {
        Button {
            action()
            handle.view?.wake()
        } label: {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.title3)
                HStack(spacing: 3) {
                    Text(title)
                    if let badge { Text(badge).bold() }
                }
                .font(.caption2)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            }
            .frame(minWidth: 58, minHeight: 50)
        }
        .buttonStyle(TonalButtonStyle(highContrast: app.progress.highContrast))
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .accessibilityLabel(badge.map { "\(title), \($0)" } ?? title)
        .accessibilityHint(hint)
    }

    private var notice: some View {
        Text(controller.notice)
            .font(.callout.weight(.semibold))
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Capsule().fill(Theme.dialog.opacity(0.92)))
            .opacity(controller.notice.isEmpty ? 0 : 1)
            .animation(.easeOut(duration: 0.2), value: controller.notice)
            .accessibilityHidden(controller.notice.isEmpty)
            .allowsHitTesting(false)
    }

    private var tallHUD: some View {
        VStack {
            HStack(alignment: .top) {
                heading
                Spacer()
                gear
            }
            HStack {
                Spacer()
                score
            }
            Spacer()
            notice
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { tools }
                ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 8) { tools } }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
    }

    private var wideHUD: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 12) {
                heading
                Spacer()
                VStack(spacing: 8) { tools }.frame(width: 104)
            }
            Spacer()
            VStack(alignment: .trailing) {
                gear
                score
                Spacer()
                notice
            }
        }
        .padding(14)
    }

    private var loading: some View {
        VStack(spacing: 12) {
            if controller.failed {
                Text("This level could not be woven.").foregroundStyle(Theme.text)
            } else {
                ProgressView().tint(Theme.accent)
                Text("Weaving your tangle…").foregroundStyle(Theme.muted)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func result(_ stars: Int) -> some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea()
            VStack(spacing: 12) {
                Text("KNOT CLEARED").font(.caption.weight(.bold)).tracking(2).foregroundStyle(Theme.accent)
                Text(stars > 0 ? "Untangled!" : "Solved").font(.largeTitle.bold()).foregroundStyle(Theme.text)
                    .accessibilityAddTraits(.isHeader)
                Stars(count: stars, size: 30)
                Text(stars == 0 ? "Auto-solved · 0 stars"
                     : "\(controller.taps) \(controller.taps == 1 ? "tap" : "taps") · par \(controller.par)")
                    .foregroundStyle(Theme.muted)
                if controller.unlocked > 0 {
                    Text("Levels \(controller.index + 2)–\(controller.index + 11) are open.")
                        .foregroundStyle(Theme.accent)
                }
                VStack(spacing: 8) {
                    if controller.hasNext {
                        Button("Next level →") {
                            app.click()
                            app.play(controller.code, controller.index + 1)
                        }
                        .buttonStyle(TonalButtonStyle(prominent: true))
                    }
                    Button("Play again") {
                        app.click()
                        controller.restart()
                        handle.view?.game = controller.game
                    }
                    .buttonStyle(TonalButtonStyle(highContrast: app.progress.highContrast))
                    Button("Levels") {
                        app.click()
                        app.screen = .levels
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.muted)
                    .frame(minHeight: 44)
                }
                .padding(.top, 6)
            }
            .padding(24)
            .frame(maxWidth: 360)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.dialog))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Color.white.opacity(app.progress.highContrast ? 0.5 : 0.1)))
            .padding(24)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
        }
        .transition(.opacity)
    }
}
