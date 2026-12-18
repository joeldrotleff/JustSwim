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

    @Test("Dec 18 pool swim: the swimmer's own countdowns and button presses")
    func december18PoolSwim() throws {
        let replay = try replay(recording: "2026-12-18-pool-swim")

        let sets = replay.engine.completedSets
        #expect(sets.map(\.lapCount) == [4, 4, 2, 2, 4, 4, 4, 4])
        #expect(sets.map(\.endResolution) == [
            .appleFallback, .appleLastLap, .sideButtonMatchedTap, .sideButtonMatchedTap,
            .appleLastLap, .sideButtonMatchedTap, .sideButtonMatchedTap, .sideButtonMatchedTap,
        ])
        #expect(sets.map { ($0.adjustedEndElapsed * 10).rounded() / 10 } == [
            138.4, 335.1, 494.4, 649.5, 848.1, 1079.8, 1244.8, 1498.0,
        ])
        #expect((sets.first?.adjustedStartElapsed).map { ($0 * 10).rounded() / 10 } == 32.8)
    }

    private struct Replay {
        let engine: SetTimingEngine
        let estimatedLapCounts: [Int]
    }

    private func replay(recording name: String, buttonPresses: [TimeInterval] = []) throws -> Replay {
        enum Input {
            case sample(AccelerometerSample)
            case appleEvent(RawSwimEvent)
            case countdownGo(TimeInterval)
            case buttonPress(TimeInterval)
        }
        let recordedInputs = try loadAppleEvents(name: name).map { event -> (TimeInterval, Input) in
            switch event.kind {
            case .marker: (event.startElapsed, .countdownGo(event.startElapsed))
            case .pauseOrResumeRequest: (event.startElapsed, .buttonPress(event.startElapsed))
            default: (event.recordedAtElapsed, .appleEvent(event))
            }
        }
        let inputs = try (loadSamples(name: name).map { ($0.elapsed, Input.sample($0)) }
            + recordedInputs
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
                engine.handleRawEvent(event)
            case let .countdownGo(elapsed):
                engine.startSet(at: elapsed)
            case let .buttonPress(elapsed):
                engine.endSet(pressedAt: elapsed, wallTouch: finder.strongestTouch(before: elapsed, in: recentSamples))
                if let estimatedSet = engine.estimatedSet {
                    estimatedLapCounts.append(estimatedSet.lapCount)
                }
            }
        }
        engine.finishOpenSet(at: inputs.last?.0 ?? 0)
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
