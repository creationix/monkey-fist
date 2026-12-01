// Settings: sound effects and music (Off / Soft / Full, independently), movement
// speed and high contrast. Changes are saved automatically. Opening Settings
// pauses the puzzle's music; closing it applies the changes without resetting
// the board.
import MonkeyFistAudio
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var p = app.progress
        NavigationStack {
            Form {
                Section {
                    Picker("Sound effects", selection: $p.sound) { levels }
                    Picker("Music", selection: $p.music) { levels }
                } header: {
                    Text("Audio")
                } footer: {
                    Text("Sound follows the silent switch and mixes with other audio.")
                }
                Section("Play") {
                    Picker("Movement speed", selection: $p.speed) {
                        ForEach(MoveSpeed.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    Toggle(isOn: $p.highContrast) {
                        VStack(alignment: .leading) {
                            Text("High contrast")
                            Text("Black backgrounds and clearer grid lines.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    Text("Changes are saved automatically.").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .pickerStyle(.segmented)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .onChange(of: p.sound) { _, _ in
                app.applyAudioSettings()
                app.audio.play(.click)
            }
            .onChange(of: p.music) { _, _ in app.applyAudioSettings() }
        }
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
    }

    @ViewBuilder private var levels: some View {
        ForEach(AudioLevel.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
    }
}
