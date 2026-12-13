import Foundation
import Observation
import SwimCore

@MainActor
@Observable
final class PhoneAppStore {
    var settings: SwimSettings
    var workouts: [WorkoutDebugRecord]
    var watchSnapshot: WatchLiveSnapshot?
    var isWatchPaired = false
    var isWatchAppInstalled = false
    var isWatchReachable = false
    var lastCommandFeedback: String?
    var sensorFileVersion: Int = 0

    private let storage = PhoneStorage()
    private let bridge = PhoneBridgeClient()

    init() {
        settings = storage.loadSettings()
        workouts = storage.loadWorkouts()

        bridge.onStatusChange = { [weak self] paired, installed, reachable in
            guard let self else { return }
            self.isWatchPaired = paired
            self.isWatchAppInstalled = installed
            self.isWatchReachable = reachable
            if reachable {
                self.bridge.syncSettings(self.settings)
                self.bridge.send(.requestState)
            }
        }

        bridge.onReceiveMessage = { [weak self] message in
            self?.handleIncomingMessage(message)
        }

        bridge.onReceiveSensorFile = { [weak self] tempURL, workoutID, _ in
            guard let self else { return }
            _ = self.storage.saveReceivedSensorCSV(from: tempURL, workoutID: workoutID)
            try? FileManager.default.removeItem(at: tempURL)
            self.sensorFileVersion += 1
        }

        bridge.onDeliveryFeedback = { [weak self] feedback in
            self?.lastCommandFeedback = feedback
        }

        bridge.activate()
    }

    var isWatchWorkoutActive: Bool {
        watchSnapshot?.isWorkoutActive ?? false
    }

    func setDebugMode(_ enabled: Bool) {
        guard !isWatchWorkoutActive else { return }
        settings.isDebugModeEnabled = enabled
        persistAndSyncSettings()
    }

    func updateSettings(_ updated: SwimSettings) {
        settings = updated
        persistAndSyncSettings()
    }

    func sendCommand(_ command: VirtualSwimmerCommand, label: String) {
        guard settings.isDebugModeEnabled else {
            lastCommandFeedback = "Turn on Debug Mode first."
            return
        }
        lastCommandFeedback = "Sending: \(label)..."
        bridge.send(.virtualSwimmerCommand(command), label: label)
    }

    func requestWatchState() {
        bridge.syncSettings(settings)
        bridge.send(.requestState)
    }

    func exportURL(for workout: WorkoutDebugRecord) -> URL? {
        storage.writeExportFile(for: workout)
    }

    func sensorCSVExportURL(for workout: WorkoutDebugRecord) -> URL? {
        _ = sensorFileVersion
        return storage.writeSensorCSVExportFile(for: workout)
    }

    func hasSavedSensorCSV(for workout: WorkoutDebugRecord) -> Bool {
        _ = sensorFileVersion
        return storage.sensorCSVURLIfPresent(for: workout.id) != nil
    }

    func deleteWorkouts(at offsets: IndexSet) {
        for index in offsets.sorted(by: >) {
            let removed = workouts.remove(at: index)
            storage.deleteSensorCSV(for: removed.id)
        }
        storage.saveWorkouts(workouts)
    }

    func handleURL(_ url: URL) {
        guard url.scheme == "justswim" else { return }
        let host = url.host() ?? ""
        let parts = url.pathComponents.filter { $0 != "/" }

        switch host {
        case "debug":
            if parts.first == "on" {
                setDebugMode(true)
            } else if parts.first == "off" {
                setDebugMode(false)
            }
        case "sim":
            guard let action = parts.first else { return }
            switch action {
            case "start":
                sendCommand(.startWorkout, label: "Start Workout")
            case "pause":
                sendCommand(.pauseWorkout, label: "Pause")
            case "resume":
                sendCommand(.resumeWorkout, label: "Resume")
            case "end":
                sendCommand(.endWorkout, label: "End Workout")
            case "pushoff":
                sendCommand(.pushOff, label: "Push Off")
            case "lap":
                sendCommand(.completeLap(stroke: .freestyle), label: "Complete Lap")
            case "tap":
                let peak = parts.dropFirst().first.flatMap(Double.init) ?? 4.8
                sendCommand(.tapWall(peakAcceleration: peak), label: "Tap Wall")
            case "sidebuttons":
                sendCommand(.pressSideButtonsEndSet, label: "Side Buttons (End Set)")
            case "actionbutton":
                sendCommand(.pressActionButton, label: "Action Button (Start Set)")
            case "endset":
                sendCommand(.appleEndSet, label: "Apple Ends Set")
            case "advance":
                let seconds = parts.dropFirst().first.flatMap(Double.init) ?? 15.0
                sendCommand(.advanceClock(seconds: seconds), label: "+\(Int(seconds))s")
            case "hr":
                let bpm = parts.dropFirst().first.flatMap(Double.init) ?? 150.0
                sendCommand(.setHeartRate(bpm), label: "HR \(Int(bpm))")
            case "scenario":
                if let raw = parts.dropFirst().first,
                   let scenario = VirtualSwimmerScenario(rawValue: raw)
                {
                    sendCommand(.runScenario(scenario), label: scenario.title)
                }
            default:
                break
            }
        default:
            break
        }
    }

    private func persistAndSyncSettings() {
        storage.saveSettings(settings)
        bridge.syncSettings(settings)
    }

    private func handleIncomingMessage(_ message: WatchBridgeMessage) {
        switch message {
        case let .watchStateSnapshot(snapshot):
            watchSnapshot = snapshot

        case let .updateSettings(incoming):
            settings = incoming
            storage.saveSettings(incoming)

        case let .completedWorkout(record):
            if !workouts.contains(where: { $0.id == record.id }) {
                workouts.insert(record, at: 0)
                storage.saveWorkouts(workouts)
            }

        case .virtualSwimmerCommand, .requestState:
            break
        }
    }
}
