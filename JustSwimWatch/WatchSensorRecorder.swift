import CoreMotion
import Foundation
import SwimCore

nonisolated enum WorkoutRecordFiles {
    static func sensorCSVURL(for workoutID: UUID) -> URL? {
        directory?.appendingPathComponent("\(workoutID.uuidString).csv")
    }

    static func save(_ record: WorkoutDebugRecord) {
        guard let directory, let data = try? JSONEncoder().encode(record) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: directory.appendingPathComponent("\(record.id.uuidString).json"), options: .atomic)
    }

    private static var directory: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("JustSwim", isDirectory: true)
            .appendingPathComponent("Recordings", isDirectory: true)
    }
}

final nonisolated class WatchSensorRecorder: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.joeldrotleff.JustSwim.sensorRecorder", qos: .utility)
    private let motionManager = CMMotionManager()
    private var fileHandle: FileHandle?

    func start(
        workoutID: UUID,
        elapsedProvider: @escaping @Sendable () -> TimeInterval,
        onSample: @escaping @Sendable (AccelerometerSample) -> Void
    ) {
        queue.async { [self] in
            stopInternal()

            if let url = WorkoutRecordFiles.sensorCSVURL(for: workoutID) {
                try? FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                if !FileManager.default.fileExists(atPath: url.path) {
                    try? "\(AccelerometerSample.csvHeader)\n".write(to: url, atomically: true, encoding: .utf8)
                }
                fileHandle = try? FileHandle(forWritingTo: url)
                _ = try? fileHandle?.seekToEnd()
            }

            guard motionManager.isAccelerometerAvailable else { return }
            motionManager.accelerometerUpdateInterval = 1.0 / 50.0
            let operationQueue = OperationQueue()
            operationQueue.name = "com.joeldrotleff.JustSwim.accelerometer"
            operationQueue.maxConcurrentOperationCount = 1
            motionManager.startAccelerometerUpdates(to: operationQueue) { [weak self] data, _ in
                guard let self, let data else { return }
                let sample = AccelerometerSample(
                    elapsed: elapsedProvider(),
                    x: data.acceleration.x,
                    y: data.acceleration.y,
                    z: data.acceleration.z
                )
                self.write(sample)
                onSample(sample)
            }
        }
    }

    func finish() async {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                stopInternal()
                continuation.resume()
            }
        }
    }

    private func write(_ sample: AccelerometerSample) {
        queue.async { [self] in
            guard let fileHandle, let data = "\(sample.csvLine)\n".data(using: .utf8) else { return }
            try? fileHandle.write(contentsOf: data)
        }
    }

    private func stopInternal() {
        if motionManager.isAccelerometerActive {
            motionManager.stopAccelerometerUpdates()
        }
        try? fileHandle?.synchronize()
        try? fileHandle?.close()
        fileHandle = nil
    }
}
