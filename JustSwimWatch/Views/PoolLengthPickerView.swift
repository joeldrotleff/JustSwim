import SwiftUI
import SwimCore

struct PoolLengthPickerView: View {
    @Environment(WatchWorkoutStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var length: Int = 25
    @State private var unit: PoolUnit = .yards

    var body: some View {
        NavigationStack {
            List {
                Section("Presets") {
                    ForEach(PoolConfiguration.presets, id: \.self) { preset in
                        Button {
                            store.updatePool(preset)
                            dismiss()
                        } label: {
                            HStack {
                                Text(preset.displayTitle)
                                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                                Spacer()
                                if store.pool == preset {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(SwimPalette.poolCyan)
                                }
                            }
                        }
                    }
                }

                Section("Custom Length") {
                    HStack {
                        Button {
                            length = max(10, length - 5)
                        } label: {
                            Image(systemName: "minus.circle.fill")
                                .font(.title2)
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        Text("\(length) \(unit.shortLabel)")
                            .font(.system(size: 20, weight: .semibold, design: .rounded))
                            .monospacedDigit()

                        Spacer()

                        Button {
                            length = min(100, length + 5)
                        } label: {
                            Image(systemName: "plus.circle.fill")
                                .font(.title2)
                        }
                        .buttonStyle(.plain)
                    }

                    Picker("Units", selection: $unit) {
                        ForEach(PoolUnit.allCases) { item in
                            Text(item.displayName).tag(item)
                        }
                    }

                    Button("Apply") {
                        store.updatePool(PoolConfiguration(length: length, unit: unit))
                        dismiss()
                    }
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(SwimPalette.poolCyan)
                }
            }
            .navigationTitle("Pool Length")
            .onAppear {
                length = store.pool.length
                unit = store.pool.unit
            }
        }
    }
}
