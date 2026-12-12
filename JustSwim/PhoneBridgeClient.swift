import Foundation
import SwimCore
import WatchConnectivity

@MainActor
final class PhoneBridgeClient: NSObject {
    var onReceiveMessage: ((WatchBridgeMessage) -> Void)?
    var onReceiveSensorFile: ((URL, UUID, Int?) -> Void)?
    var onStatusChange: ((Bool, Bool, Bool) -> Void)?
    var onDeliveryFeedback: ((String) -> Void)?

    private(set) var isPaired = false
    private(set) var isWatchAppInstalled = false
    private(set) var isReachable = false

    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func syncSettings(_ settings: SwimSettings) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, let settingsData = try? JSONEncoder().encode(settings) else { return }
        try? session.updateApplicationContext([WatchBridgeCodec.settingsContextKey: settingsData])
        send(.updateSettings(settings), label: "Sync Settings")
    }

    func send(_ message: WatchBridgeMessage, label: String? = nil) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else {
            onDeliveryFeedback?("Watch session is still activating...")
            return
        }
        guard let data = try? WatchBridgeCodec.encode(message) else { return }

        let payload: [String: Any] = [WatchBridgeCodec.messagePayloadKey: data]

        if session.isReachable {
            Self.sendRawMessage(data: data, label: label, client: self)
        } else {
            session.transferUserInfo(payload)
            if let label {
                onDeliveryFeedback?("Queued for Watch: \(label)")
            }
        }
    }

    private nonisolated static func sendRawMessage(
        data: Data,
        label: String?,
        client: PhoneBridgeClient
    ) {
        let session = WCSession.default
        let payload: [String: Any] = [WatchBridgeCodec.messagePayloadKey: data]
        session.sendMessage(
            payload,
            replyHandler: { [weak client] reply in
                let replyData = reply[WatchBridgeCodec.messagePayloadKey] as? Data
                Task { @MainActor [weak client] in
                    guard let client else { return }
                    if let replyData,
                       let decoded = try? WatchBridgeCodec.decode(replyData)
                    {
                        client.onReceiveMessage?(decoded)
                    }
                    if let label {
                        client.onDeliveryFeedback?("Synced: \(label)")
                    }
                }
            },
            errorHandler: { [weak client] error in
                session.transferUserInfo(payload)
                let description = error.localizedDescription
                Task { @MainActor [weak client] in
                    client?.onDeliveryFeedback?("Queued (\(description))")
                }
            }
        )
    }

    private func handleIncomingPayload(_ userInfo: [String: Any]) {
        if let settingsData = userInfo[WatchBridgeCodec.settingsContextKey] as? Data,
           let settings = try? JSONDecoder().decode(SwimSettings.self, from: settingsData)
        {
            onReceiveMessage?(.updateSettings(settings))
        }

        if let data = userInfo[WatchBridgeCodec.messagePayloadKey] as? Data,
           let message = try? WatchBridgeCodec.decode(data)
        {
            onReceiveMessage?(message)
        }
    }
}

private nonisolated struct PhoneReplyBox: @unchecked Sendable {
    let reply: ([String: Any]) -> Void
}

extension PhoneBridgeClient: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith _: WCSessionActivationState,
        error _: Error?
    ) {
        let paired = session.isPaired
        let installed = session.isWatchAppInstalled
        let reachable = session.isReachable
        let contextPayload = session.receivedApplicationContext[WatchBridgeCodec.messagePayloadKey] as? Data
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isPaired = paired
            self.isWatchAppInstalled = installed
            self.isReachable = reachable
            if let contextPayload,
               let decoded = try? WatchBridgeCodec.decode(contextPayload)
            {
                self.onReceiveMessage?(decoded)
            }
            self.onStatusChange?(paired, installed, reachable)
            if reachable {
                self.send(.requestState)
            }
        }
    }

    nonisolated func sessionDidBecomeInactive(_: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        let paired = session.isPaired
        let installed = session.isWatchAppInstalled
        let reachable = session.isReachable
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isPaired = paired
            self.isWatchAppInstalled = installed
            self.isReachable = reachable
            self.onStatusChange?(paired, installed, reachable)
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let paired = session.isPaired
        let installed = session.isWatchAppInstalled
        let reachable = session.isReachable
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isPaired = paired
            self.isWatchAppInstalled = installed
            self.isReachable = reachable
            self.onStatusChange?(paired, installed, reachable)
            if reachable {
                self.send(.requestState)
            }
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
            self?.handleIncomingPayload(dict)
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
            self?.handleIncomingPayload(dict)
        }
    }

    nonisolated func session(
        _: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        let settingsData = message[WatchBridgeCodec.settingsContextKey] as? Data
        let payloadData = message[WatchBridgeCodec.messagePayloadKey] as? Data
        let replyBox = PhoneReplyBox(reply: replyHandler)
        Task { @MainActor [weak self] in
            var dict: [String: Any] = [:]
            if let settingsData {
                dict[WatchBridgeCodec.settingsContextKey] = settingsData
            }
            if let payloadData {
                dict[WatchBridgeCodec.messagePayloadKey] = payloadData
            }
            self?.handleIncomingPayload(dict)
            replyBox.reply([:])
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
            self?.handleIncomingPayload(dict)
        }
    }

    nonisolated func session(_: WCSession, didReceive file: WCSessionFile) {
        let kind = file.metadata?[WatchBridgeCodec.fileKindKey] as? String
        let workoutIDString = file.metadata?[WatchBridgeCodec.sensorFileWorkoutIDKey] as? String
        let sampleCount = file.metadata?[WatchBridgeCodec.sensorFileSampleCountKey] as? Int

        if kind == WatchBridgeCodec.fileKindWorkoutJSON {
            guard let data = try? Data(contentsOf: file.fileURL),
                  let record = try? JSONDecoder().decode(WorkoutDebugRecord.self, from: data)
            else {
                return
            }
            Task { @MainActor [weak self] in
                self?.onReceiveMessage?(.completedWorkout(record))
            }
            return
        }

        guard let workoutIDString, let workoutID = UUID(uuidString: workoutIDString) else { return }
        let tempCopy = FileManager.default.temporaryDirectory
            .appendingPathComponent("received-\(workoutID.uuidString).csv")
        try? FileManager.default.removeItem(at: tempCopy)
        guard (try? FileManager.default.copyItem(at: file.fileURL, to: tempCopy)) != nil else { return }

        Task { @MainActor [weak self] in
            self?.onReceiveSensorFile?(tempCopy, workoutID, sampleCount)
        }
    }
}
