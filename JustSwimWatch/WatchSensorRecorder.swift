import CoreMotion
import Foundation
import SwimCore

final nonisolated class WatchSensorRecorder: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.joeldrotleff.JustSwim.sensorRecorder", qos: .utility)
    private let motionManager = CMMotionManager()
    private var fileHandle: FileHandle?
    private var activeFileURL: URL?
    private var activeWorkoutID: UUID?
    private var sampleCounter: Int = 0
    private var isRecording = false

    func start(
        workoutID: UUID,
        useHardwareAccelerometer: Bool,
        elapsedProvider: @escaping @Sendable () -> TimeInterval,
        onHardwareSample: @escaping @Sendable (AccelerometerSample) -> Void
    ) {
        queue.async { [self] in
            _ = self.stopInternal()
            self.activeWorkoutID = workoutID
            self.sampleCounter = 0
            self.isRecording = true

            if let url = Self.fileURL(for: workoutID) {
                try? FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                let header = "\(AccelerometerSample.csvHeader)\n"
                try? header.write(to: url, atomically: true, encoding: .utf8)
                self.fileHandle = try? FileHandle(forWritingTo: url)
                _ = try? self.fileHandle?.seekToEnd()
                self.activeFileURL = url
            }

            if useHardwareAccelerometer, self.motionManager.isAccelerometerAvailable {
                self.motionManager.accelerometerUpdateInterval = 1.0 / 50.0
                let opQueue = OperationQueue()
                opQueue.name = "com.joeldrotleff.JustSwim.accelerometer"
                opQueue.maxConcurrentOperationCount = 1
                self.motionManager.startAccelerometerUpdates(to: opQueue) { [weak self] data, _ in
                    guard let self, let data else { return }
                    let sample = AccelerometerSample(
                        elapsed: elapsedProvider(),
                        x: data.acceleration.x,
                        y: data.acceleration.y,
                        z: data.acceleration.z
                    )
                    self.record(samples: [sample])
                    onHardwareSample(sample)
                }
            }
        }
    }

    func record(samples: [AccelerometerSample]) {
        guard !samples.isEmpty else { return }
        queue.async { [self] in
            guard self.isRecording else { return }
            self.sampleCounter += samples.count
            guard let handle = self.fileHandle else { return }
            var chunk = ""
            chunk.reserveCapacity(samples.count * 34)
            for sample in samples {
                chunk.append(sample.csvLine)
                chunk.append("\n")
            }
            if let data = chunk.data(using: .utf8) {
                try? handle.write(contentsOf: data)
            }
        }
    }

    func finish() async -> (url: URL?, sampleCount: Int) {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                let result = self.stopInternal()
                continuation.resume(returning: result)
            }
        }
    }

    private func stopInternal() -> (url: URL?, sampleCount: Int) {
        isRecording = false
        if motionManager.isAccelerometerActive {
            motionManager.stopAccelerometerUpdates()
        }
        try? fileHandle?.synchronize()
        try? fileHandle?.close()
        fileHandle = nil

        let url = activeFileURL
        let count = sampleCounter
        activeFileURL = nil
        activeWorkoutID = nil
        return (url, count)
    }

    private static func fileURL(for workoutID: UUID) -> URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("JustSwim", isDirectory: true)
            .appendingPathComponent("Recordings", isDirectory: true)
            .appendingPathComponent("\(workoutID.uuidString).csv")
    }
}
