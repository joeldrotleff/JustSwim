import SwiftUI
import SwimCore

struct SettingsView: View {
    @Environment(PhoneAppStore.self) private var store
    @State private var draft: SwimSettings = .default

    var body: some View {
        NavigationStack {
            Form {
                Section("Default Pool") {
                    Stepper("Length: \(draft.pool.length) \(draft.pool.unit.shortLabel)", value: $draft.pool.length, in: 10 ... 100, step: 5)

                    Picker("Units", selection: $draft.pool.unit) {
                        ForEach(PoolUnit.allCases) { unit in
                            Text(unit.displayName).tag(unit)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section("Accelerometer Detection") {
                    VStack(alignment: .leading) {
                        HStack {
                            Text("Wall-Tap Threshold")
                            Spacer()
                            Text(String(format: "%.1f g", draft.tapAccelerationThreshold))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $draft.tapAccelerationThreshold, in: 1.5 ... 6.0, step: 0.1)
                    }

                    VStack(alignment: .leading) {
                        HStack {
                            Text("Push-Off Start Threshold")
                            Spacer()
                            Text(String(format: "%.1f g", draft.pushOffAccelerationThreshold))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $draft.pushOffAccelerationThreshold, in: 1.3 ... 4.0, step: 0.1)
                    }

                    VStack(alignment: .leading) {
                        HStack {
                            Text("Tap Cooldown Window")
                            Spacer()
                            Text(String(format: "%.1f s", draft.tapCooldownSeconds))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $draft.tapCooldownSeconds, in: 0.5 ... 4.0, step: 0.1)
                    }
                }
            }
            .navigationTitle("Settings")
            .onAppear {
                draft = store.settings
            }
            .onChange(of: draft) { _, newValue in
                store.updateSettings(newValue)
            }
        }
    }
}
