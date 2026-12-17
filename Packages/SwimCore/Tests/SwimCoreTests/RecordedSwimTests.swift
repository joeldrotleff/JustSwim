import Foundation
@testable import SwimCore
import Testing

@Suite("Recorded swims")
struct RecordedSwimTests {
    @Test("Dec 16 pool swim: a button press 1.5 s after each wall touch finds that touch")
    func december16PoolSwim() throws {
        let wallTouches: [TimeInterval] = [87.3, 227.4, 397.1, 564.0, 752.5, 853.7]
        let replay = try replay(recording: "2026-12-16-pool-swim", buttonPresses: wallTouches.map { $0 + 1.5 })

        let sets = replay.engine.completedSets
        #expect(sets.map(\.lapCount) == [2, 4, 4, 4, 1, 4, 2])
        #expect(sets.map(\.endResolution) == [
            .sideButtonMatchedTap, .sideButtonMatchedTap, .sideButtonMatchedTap, .sideButtonMatchedTap,
            .appleFallback, .sideButtonMatchedTap, .sideButtonMatchedTap,
        ])
        #expect(sets.compactMap(\.wallTapElapsed).map { ($0 * 10).rounded() / 10 } == [
            87.3, 227.4, 397.4, 564.0, 752.5, 853.7,
        ])
        #expect(replay.estimatedLapCounts == [2, 4, 4, 4, 4, 2])
    }

    private struct Replay {
        let engine: SetTimingEngine
        let estimatedLapCounts: [Int]
    }

    private func replay(recording name: String, buttonPresses: [TimeInterval]) throws -> Replay {
        enum Input {
            case sample(AccelerometerSample)
            case appleEvent(RawSwimEvent)
            case buttonPress(TimeInterval)
        }
        let inputs = try (loadSamples(name: name).map { ($0.elapsed, Input.sample($0)) }
            + loadAppleEvents(name: name).map { ($0.recordedAtElapsed, Input.appleEvent($0)) }
            + buttonPresses.map { ($0, Input.buttonPress($0)) })
            .sorted { $0.0 < $1.0 }

        var engine = SetTimingEngine(pool: PoolConfiguration(length: 25, unit: .yards))
        let finder = WallTouchFinder()
        var recentSamples: [AccelerometerSample] = []
        var estimatedLapCounts: [Int] = []
        for (_, input) in inputs {
            switch input {
            case let .sample(sample):
                recentSamples.append(sample)
                recentSamples.removeAll { $0.elapsed < sample.elapsed - 5 }
                engine.advanceClock(to: sample.elapsed)
            case let .appleEvent(event):
                if event.metadataSummary["intent"] == "actionButtonCountdownGo" {
                    engine.recordCountdownGo(at: event.startElapsed)
                } else {
                    engine.handleRawEvent(event)
                }
            case let .buttonPress(elapsed):
                engine.recordSetEndPress(at: elapsed, wallTouch: finder.strongestTouch(before: elapsed, in: recentSamples))
                if case let .waitingForLastLap(estimatedSet) = engine.phase {
                    estimatedLapCounts.append(estimatedSet.lapCount)
                }
            }
        }
        engine.finalizeOpenSetIfNeeded(at: inputs.last?.0 ?? 0)
        return Replay(engine: engine, estimatedLapCounts: estimatedLapCounts)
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
