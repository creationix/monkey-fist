// Levels: Journey (twelve chapters of ten, opened ten at a time) or a Custom set
// built from a seed or a pasted set code, with your stars, Play or Continue,
// and the level buttons.
import MonkeyFistCore
import SwiftUI

struct LevelsView: View {
    @Environment(AppModel.self) private var app
    @State private var tab: Tab = .journey
    @State private var codeText = ""
    @State private var codeError = false

    enum Tab: String, CaseIterable { case journey = "Journey", custom = "Custom" }

    private var set: SetOpts { tab == .journey ? journeyOpts : app.progress.custom }
    private var code: String { setCode(set) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                Picker("Level set", selection: $tab) {
                    ForEach(Tab.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.segmented)
                summary
                if tab == .custom { CustomForm(codeText: $codeText, codeError: $codeError) }
                levels
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: 840)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .background(PageBackground(highContrast: app.progress.highContrast))
        .onAppear {
            DispatchQueue.main.async { LaunchTimer.firstFrame() }
            tab = app.progress.code == journeyCode ? .journey : .custom
            codeText = setCode(app.progress.custom)
            app.audio.pauseMusic()
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Monkey Fist").font(.largeTitle.bold()).foregroundStyle(Theme.text)
                    .accessibilityAddTraits(.isHeader)
                Text("Tap a rope to slide it out. Untangle the knot.").font(.subheadline).foregroundStyle(Theme.muted)
            }
            Spacer()
            Button {
                app.click()
                app.settingsOpen = true
            } label: {
                Image(systemName: "gearshape.fill").font(.title3).frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.text)
            .background(Circle().fill(Theme.button))
            .accessibilityLabel("Settings")
        }
    }

    /// The first open level without stars, or the last open one.
    private var nextIndex: Int {
        let scores = app.progress.scores(code)
        let open = app.progress.available(set)
        return (0..<open).first { scores[$0] == nil } ?? max(0, open - 1)
    }

    private var summary: some View {
        let scores = app.progress.scores(code)
        let stars = scores.values.reduce(0) { $0 + $1.stars }
        let continuing = app.continuing(code)
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(stars) / \(set.count * 3)").font(.title3.bold().monospacedDigit()).foregroundStyle(Theme.text)
                Text("stars · \(scores.count) of \(set.count) solved").font(.caption).foregroundStyle(Theme.muted)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            Button(continuing != nil ? "Continue" : (scores.isEmpty ? "Play" : "Play level \(nextIndex + 1)")) {
                app.click()
                app.play(code, continuing ?? nextIndex)
            }
            .buttonStyle(TonalButtonStyle(prominent: true))
        }
    }

    private var levels: some View {
        let scores = app.progress.scores(code)
        let open = app.progress.available(set)
        let chapters = (set.count + 9) / 10
        return VStack(alignment: .leading, spacing: 16) {
            ForEach(0..<chapters, id: \.self) { c in
                let first = c * 10
                let last = min(set.count, first + 10)
                let locked = first >= open
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(set.journey ? "Chapter \(c + 1)" : "Levels \(first + 1)–\(last)")
                            .font(.headline).foregroundStyle(locked ? Theme.muted : Theme.text)
                        if locked {
                            Image(systemName: "lock.fill").font(.caption).foregroundStyle(Theme.muted)
                                .accessibilityLabel("Locked")
                        }
                        Spacer()
                        if locked {
                            Text("Clear level \(first) to open").font(.caption).foregroundStyle(Theme.muted)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 8)], spacing: 8) {
                        ForEach(first..<last, id: \.self) { i in
                            levelButton(i, best: scores[i], locked: locked)
                        }
                    }
                }
            }
        }
    }

    private func levelButton(_ i: Int, best: Best?, locked: Bool) -> some View {
        let hex = levelSpec(set, i).hex
        return Button {
            app.click()
            app.play(code, i)
        } label: {
            VStack(spacing: 3) {
                HStack(spacing: 3) {
                    Image(systemName: hex ? "hexagon" : "square").font(.system(size: 9))
                    Text("\(i + 1)").font(.headline.monospacedDigit())
                }
                Stars(count: best?.stars ?? 0, size: 9).opacity(best == nil ? 0.35 : 1)
            }
            .foregroundStyle(locked ? Theme.muted : Theme.text)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(best != nil ? Theme.solved : Theme.panel))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(app.progress.highContrast ? 0.4 : 0.06)))
        }
        .buttonStyle(.plain)
        .disabled(locked)
        .opacity(locked ? 0.5 : 1)
        .accessibilityLabel("Level \(i + 1), \(hex ? "hex" : "square") grid"
            + (locked ? ", locked" : best.map { ", \($0.stars) stars, \($0.taps) taps" } ?? ", not solved"))
    }
}

/// Custom set options: every level of a Custom set is open, and each set keeps
/// its own scores.
struct CustomForm: View {
    @Environment(AppModel.self) private var app
    @Binding var codeText: String
    @Binding var codeError: Bool

    private func update(_ change: (inout SetOpts) -> Void) {
        var o = app.progress.custom
        change(&o)
        app.progress.custom = o.normalized()
        app.progress.save()
        codeText = setCode(app.progress.custom)
        codeError = false
    }

    var body: some View {
        let o = app.progress.custom
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TextField("Seed", text: Binding(get: { o.seed }, set: { s in update { $0.seed = s } }))
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Seed")
                Button("Shuffle") {
                    let letters = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
                    update { $0.seed = String((0..<8).map { _ in letters.randomElement()! }) }
                }
                .buttonStyle(TonalButtonStyle())
            }
            Picker("Grid", selection: Binding(get: { o.grid }, set: { g in update { $0.grid = g } })) {
                Text("Square").tag("S")
                Text("Hex").tag("H")
                Text("Mixed").tag("M")
            }
            .pickerStyle(.segmented)
            Stepper("Levels: \(o.count)", value: Binding(get: { o.count }, set: { v in update { $0.count = v } }),
                    in: 1...200, step: o.count >= 20 ? 10 : 1)
            Stepper("Easiest: \(o.min)", value: Binding(get: { o.min }, set: { v in update { $0.min = v } }),
                    in: 1...100, step: 5)
            Stepper("Hardest: \(o.max)", value: Binding(get: { o.max }, set: { v in update { $0.max = v } }),
                    in: 1...100, step: 5)
            Stepper("Width: \(o.w)", value: Binding(get: { o.w }, set: { v in update { $0.w = v } }),
                    in: 4...(o.colossal ? 48 : 24))
            Stepper("Height: \(o.h)", value: Binding(get: { o.h }, set: { v in update { $0.h = v } }),
                    in: 4...(o.colossal ? 48 : 24))
            Toggle("Mirrors", isOn: Binding(get: { o.mirrors }, set: { v in update { $0.mirrors = v } }))
            Toggle("Springs", isOn: Binding(get: { o.springs }, set: { v in update { $0.springs = v } }))
            Toggle("Colossal maps", isOn: Binding(get: { o.colossal }, set: { v in update { $0.colossal = v } }))
            VStack(alignment: .leading, spacing: 6) {
                Text("Set code").font(.caption).foregroundStyle(Theme.muted)
                HStack {
                    TextField("U3-…", text: $codeText)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .font(.footnote.monospaced())
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(load)
                        .accessibilityLabel("Set code")
                    Button("Load", action: load).buttonStyle(TonalButtonStyle())
                    ShareLink(item: URL(string: "https://monkey-fist.revision.site/web/?set=\(setCode(o))")!) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .buttonStyle(TonalButtonStyle())
                    .accessibilityLabel("Share set link")
                }
                if codeError { Text("That is not a set code.").font(.caption).foregroundStyle(.red) }
            }
        }
        .tint(Theme.accent)
        .foregroundStyle(Theme.text)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.panel.opacity(0.8)))
    }

    private func load() {
        guard let o = parseCode(codeText), !o.journey else {
            codeError = true
            return
        }
        app.progress.custom = o
        app.progress.save()
        codeError = false
    }
}
