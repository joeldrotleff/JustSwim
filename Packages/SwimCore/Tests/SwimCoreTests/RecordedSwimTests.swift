import Foundation
@testable import SwimCore
import Testing

@Suite("Recorded swims")
struct RecordedSwimTests {
    @Test("Dec 16 pool swim: finds every wall finish and no turns")
    func december16PoolSwim() throws {
        let engine = try replay(recording: "2026-12-16-pool-swim")

        #expect(engine.completedSets.map(\.lapCount) == [2, 4, 4, 4, 1, 4, 2])
        #expect(engine.completedSets.map(\.endResolution) == [
            .wallTap, .wallTap, .wallTap, .wallTap, .appleFallback, .wallTap, .wallTap,
        ])
        #expect(engine.completedSets.compactMap(\.wallTapElapsed).map { ($0 * 10).rounded() / 10 } == [
            87.3, 227.4, 397.1, 564.0, 752.5, 853.7,
        ])
    }

    private func replay(recording name: String) throws -> SetTimingEngine {
        let samples = try loadSamples(name: name)
        let appleEvents = try loadAppleEvents(name: name)

        enum Input {
            case sample(AccelerometerSample)
            case appleEvent(RawSwimEvent)
        }
        let inputs = (samples.map { ($0.elapsed, Input.sample($0)) } + appleEvents.map { ($0.recordedAtElapsed, Input.appleEvent($0)) })
            .sorted { $0.0 < $1.0 }

        var engine = SetTimingEngine(pool: PoolConfiguration(length: 25, unit: .yards))
        var detector = SetFinishDetector()
        for (_, input) in inputs {
            switch input {
            case let .sample(sample):
                let output = detector.process(sample)
                if let spike = output.spike {
                    engine.recordSpike(spike)
                }
                if let finish = output.finish {
                    engine.recordSetFinish(finish)
                }
                engine.advanceClock(to: sample.elapsed)
            case let .appleEvent(event):
                if event.metadataSummary["intent"] == "actionButtonCountdownGo" {
                    engine.recordCountdownGo(at: event.startElapsed)
                } else {
                    engine.handleRawEvent(event)
                }
            }
        }
        engine.finalizeOpenSetIfNeeded(at: inputs.last?.0 ?? 0)
        return engine
    }

    private func loadSamples(name: String) throws -> [AccelerometerSample] {
        let url = try #require(Bundle.module.url(forResource: "Recordings/\(name)-accelerometer.csv", withExtension: "gz"))
        let csv = try gunzip(url)
        return csv.split(separator: "\n").dropFirst().compactMap { line in
            let values = line.split(separator: ",").compactMap { Double($0) }
            guard values.count == 4 else { return nil }
            return AccelerometerSample(elapsed: values[0], x: values[1], y: values[2], z: values[3])
        }
    }

    private func loadAppleEvents(name: String) throws -> [RawSwimEvent] {
        let url = try #require(Bundle.module.url(forResource: "Recordings/\(name)-apple-events", withExtension: "json"))
        return try JSONDecoder().decode([RawSwimEvent].self, from: Data(contentsOf: url))
    }

    private func gunzip(_ url: URL) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/gzip")
        process.arguments = ["-dc", url.path]
        let output = Pipe()
        process.standardOutput = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}
