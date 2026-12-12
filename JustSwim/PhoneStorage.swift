import Foundation
import SwimCore

struct PhoneStorage {
    private let defaults: UserDefaults
    private let settingsKey = "com.joeldrotleff.JustSwim.phoneSettings"
    private let fileManager = FileManager.default

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func loadSettings() -> SwimSettings {
        guard let data = defaults.data(forKey: settingsKey),
              let decoded = try? JSONDecoder().decode(SwimSettings.self, from: data)
        else {
            return .default
        }
        return decoded
    }

    func saveSettings(_ settings: SwimSettings) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: settingsKey)
    }

    func loadWorkouts() -> [WorkoutDebugRecord] {
        guard let url = workoutsFileURL(),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([WorkoutDebugRecord].self, from: data)
        else {
            return []
        }
        return decoded.sorted { $0.startedAt > $1.startedAt }
    }

    func saveWorkouts(_ workouts: [WorkoutDebugRecord]) {
        guard let url = workoutsFileURL(),
              let data = try? JSONEncoder().encode(workouts) else { return }
        try? fileManager.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? data.write(to: url, options: .atomic)
    }

    func saveReceivedSensorCSV(from sourceURL: URL, workoutID: UUID) -> URL? {
        guard let destination = sensorCSVURL(for: workoutID) else { return nil }
        try? fileManager.createDirectory(
            at: destination.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if fileManager.fileExists(atPath: destination.path) {
            try? fileManager.removeItem(at: destination)
        }
        do {
            try fileManager.copyItem(at: sourceURL, to: destination)
            return destination
        } catch {
            return nil
        }
    }

    func sensorCSVURLIfPresent(for workoutID: UUID) -> URL? {
        guard let url = sensorCSVURL(for: workoutID),
              fileManager.fileExists(atPath: url.path)
        else {
            return nil
        }
        return url
    }

    func deleteSensorCSV(for workoutID: UUID) {
        guard let url = sensorCSVURL(for: workoutID),
              fileManager.fileExists(atPath: url.path)
        else {
            return
        }
        try? fileManager.removeItem(at: url)
    }

    func writeExportFile(for workout: WorkoutDebugRecord) -> URL? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(workout) else { return nil }

        let filename = "JustSwim-\(workout.id.uuidString.prefix(8)).json"
        let url = fileManager.temporaryDirectory.appendingPathComponent(filename)
        try? data.write(to: url, options: .atomic)
        return url
    }

    func writeSensorCSVExportFile(for workout: WorkoutDebugRecord) -> URL? {
        let filename = "JustSwim-\(workout.id.uuidString.prefix(8))-accel.csv"
        let tempURL = fileManager.temporaryDirectory.appendingPathComponent(filename)

        if let savedURL = sensorCSVURLIfPresent(for: workout.id) {
            if fileManager.fileExists(atPath: tempURL.path) {
                try? fileManager.removeItem(at: tempURL)
            }
            if (try? fileManager.copyItem(at: savedURL, to: tempURL)) != nil {
                return tempURL
            }
        }

        guard !workout.accelerometerSamples.isEmpty else { return nil }
        var lines = [AccelerometerSample.csvHeader]
        lines.reserveCapacity(workout.accelerometerSamples.count + 1)
        for sample in workout.accelerometerSamples {
            lines.append(sample.csvLine)
        }
        let body = lines.joined(separator: "\n") + "\n"
        try? body.write(to: tempURL, atomically: true, encoding: .utf8)
        return tempURL
    }

    private func workoutsFileURL() -> URL? {
        fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("JustSwim", isDirectory: true)
            .appendingPathComponent("workouts.json")
    }

    private func sensorCSVURL(for workoutID: UUID) -> URL? {
        fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("JustSwim", isDirectory: true)
            .appendingPathComponent("Sensors", isDirectory: true)
            .appendingPathComponent("\(workoutID.uuidString).csv")
    }
}
