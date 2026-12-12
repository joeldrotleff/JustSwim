import Foundation
import SwimCore
import WatchConnectivity

@MainActor
final class WatchBridgeClient: NSObject {
    var onReceiveMessage: ((WatchBridgeMessage) -> WatchLiveSnapshot?)?
    var onReachabilityChange: ((Bool) -> Void)?

    private(set) var isReachable = false
    private(set) var isActivated = false

    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func send(_ message: WatchBridgeMessage) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, let data = try? WatchBridgeCodec.encode(message) else { return }

        if session.isReachable {
            Self.sendRawMessage(
                data: data,
                fallbackToUserInfo: {
                    if case .completedWorkout = message {
                        return true
                    }
                    return false
                }()
            )
        } else if case .completedWorkout = message {
            session.transferUserInfo([WatchBridgeCodec.messagePayloadKey: data])
        }

        if case .watchStateSnapshot = message {
            try? session.updateApplicationContext([WatchBridgeCodec.messagePayloadKey: data])
        }
    }

    private nonisolated static func sendRawMessage(data: Data, fallbackToUserInfo: Bool) {
        let session = WCSession.default
        let payload: [String: Any] = [WatchBridgeCodec.messagePayloadKey: data]
        session.sendMessage(
            payload,
            replyHandler: nil,
            errorHandler: { _ in
                if fallbackToUserInfo {
                    session.transferUserInfo(payload)
                }
            }
        )
    }

    func publishSettingsContext(_ settings: SwimSettings) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, let data = try? JSONEncoder().encode(settings) else { return }
        try? session.updateApplicationContext([WatchBridgeCodec.settingsContextKey: data])
    }

    func transferSensorFile(_ fileURL: URL, workoutID: UUID, sampleCount: Int) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        session.transferFile(
            fileURL,
            metadata: [
                WatchBridgeCodec.fileKindKey: WatchBridgeCodec.fileKindSensorCSV,
                WatchBridgeCodec.sensorFileWorkoutIDKey: workoutID.uuidString,
                WatchBridgeCodec.sensorFileSampleCountKey: sampleCount,
            ]
        )
    }

    func transferWorkoutRecordFile(_ record: WorkoutDebugRecord) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated,
              let data = try? JSONEncoder().encode(record),
              let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
                  .appendingPathComponent("JustSwim", isDirectory: true)
                  .appendingPathComponent("Workouts", isDirectory: true)
        else {
            return
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fileURL = dir.appendingPathComponent("\(record.id.uuidString).json")
        do {
            try data.write(to: fileURL, options: .atomic)
            session.transferFile(
                fileURL,
                metadata: [
                    WatchBridgeCodec.fileKindKey: WatchBridgeCodec.fileKindWorkoutJSON,
                    WatchBridgeCodec.sensorFileWorkoutIDKey: record.id.uuidString,
                ]
            )
        } catch {}
    }

    private func handleIncomingPayload(_ userInfo: [String: Any]) -> Data? {
        var latestSnapshot: WatchLiveSnapshot?

        if let settingsData = userInfo[WatchBridgeCodec.settingsContextKey] as? Data,
           let settings = try? JSONDecoder().decode(SwimSettings.self, from: settingsData)
        {
            latestSnapshot = onReceiveMessage?(.updateSettings(settings))
        }

        if let data = userInfo[WatchBridgeCodec.messagePayloadKey] as? Data,
           let message = try? WatchBridgeCodec.decode(data)
        {
            latestSnapshot = onReceiveMessage?(message) ?? latestSnapshot
        }

        guard let latestSnapshot,
              let encoded = try? WatchBridgeCodec.encode(.watchStateSnapshot(latestSnapshot))
        else {
            return nil
        }
        return encoded
    }
}

private nonisolated struct WatchReplyBox: @unchecked Sendable {
    let reply: ([String: Any]) -> Void
}

extension WatchBridgeClient: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error _: Error?
    ) {
        let activated = activationState == .activated
        let reachable = session.isReachable
        let contextData = session.receivedApplicationContext[WatchBridgeCodec.settingsContextKey] as? Data
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isActivated = activated
            self.isReachable = reachable
            if let contextData,
               let settings = try? JSONDecoder().decode(SwimSettings.self, from: contextData)
            {
                _ = self.onReceiveMessage?(.updateSettings(settings))
            }
            self.onReachabilityChange?(reachable)
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isReachable = reachable
            self.onReachabilityChange?(reachable)
        }
    }

    nonisolated func session(_: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let settingsData = applicationContext[WatchBridgeCodec.settingsContextKey] as? Data
        let payloadData = applicationContext[WatchBridgeCodec.messagePayloadKey] as? Data
        Task { @MainActor [weak self] in
            var dict: [String: Any] = [:]
            if let settingsData {
                dict[WatchBridgeCodec.settingsContextKey] = settingsData
            }
            if let payloadData {
                dict[WatchBridgeCodec.messagePayloadKey] = payloadData
            }
            _ = self?.handleIncomingPayload(dict)
        }
    }

    nonisolated func session(_: WCSession, didReceiveMessage message: [String: Any]) {
        let settingsData = message[WatchBridgeCodec.settingsContextKey] as? Data
        let payloadData = message[WatchBridgeCodec.messagePayloadKey] as? Data
        Task { @MainActor [weak self] in
            var dict: [String: Any] = [:]
            if let settingsData {
                dict[WatchBridgeCodec.settingsContextKey] = settingsData
            }
            if let payloadData {
                dict[WatchBridgeCodec.messagePayloadKey] = payloadData
            }
            _ = self?.handleIncomingPayload(dict)
        }
    }

    nonisolated func session(
        _: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        let settingsData = message[WatchBridgeCodec.settingsContextKey] as? Data
        let payloadData = message[WatchBridgeCodec.messagePayloadKey] as? Data
        let replyBox = WatchReplyBox(reply: replyHandler)
        Task { @MainActor [weak self] in
            var dict: [String: Any] = [:]
            if let settingsData {
                dict[WatchBridgeCodec.settingsContextKey] = settingsData
            }
            if let payloadData {
                dict[WatchBridgeCodec.messagePayloadKey] = payloadData
            }
            if let replyData = self?.handleIncomingPayload(dict) {
                replyBox.reply([WatchBridgeCodec.messagePayloadKey: replyData])
            } else {
                replyBox.reply([:])
            }
        }
    }

    nonisolated func session(_: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        let settingsData = userInfo[WatchBridgeCodec.settingsContextKey] as? Data
        let payloadData = userInfo[WatchBridgeCodec.messagePayloadKey] as? Data
        Task { @MainActor [weak self] in
            var dict: [String: Any] = [:]
            if let settingsData {
                dict[WatchBridgeCodec.settingsContextKey] = settingsData
            }
            if let payloadData {
                dict[WatchBridgeCodec.messagePayloadKey] = payloadData
            }
            _ = self?.handleIncomingPayload(dict)
        }
    }
}
