import Foundation

public enum SwimSetPhase: Equatable, Sendable {
    case ready
    case swimming(lapsInCurrentSet: Int, setStartElapsed: TimeInterval?)
    case waitingForLastLap(setEndElapsed: TimeInterval, lapsInCurrentSet: Int)
    case resting(lastSet: CompletedSwimSet)
}

public struct AdjustedWorkoutInterval: Codable, Equatable, Sendable {
    public let kind: SwimEventKind
    public let startElapsed: TimeInterval
    public let endElapsed: TimeInterval
    public let strokeStyle: SwimStrokeStyle

    public init(
        kind: SwimEventKind,
        startElapsed: TimeInterval,
        endElapsed: TimeInterval,
        strokeStyle: SwimStrokeStyle
    ) {
        self.kind = kind
        self.startElapsed = startElapsed
        self.endElapsed = endElapsed
        self.strokeStyle = strokeStyle
    }
}

public struct SetFinalizationResult: Equatable, Sendable {
    public let completedSet: CompletedSwimSet
    public let adjustedIntervals: [AdjustedWorkoutInterval]

    public init(
        completedSet: CompletedSwimSet,
        adjustedIntervals: [AdjustedWorkoutInterval]
    ) {
        self.completedSet = completedSet
        self.adjustedIntervals = adjustedIntervals
    }
}

public struct SetTimingEngine: Sendable {
    private struct SetEnd: Sendable {
        var elapsed: TimeInterval
        var explicitEndSignalElapsed: TimeInterval?
        var wallTapElapsed: TimeInterval?
        var resolution: SetEndResolution
    }

    public var pool: PoolConfiguration
    public var lateSetEndWindow: TimeInterval
    public var sideButtonFinishMatchRadius: TimeInterval
    public var countdownMatchWindowBeforeAppleStart: TimeInterval
    public var lastLapMatchWindow: TimeInterval
    public var lastLapWaitSeconds: TimeInterval
    public var minimumSetSeconds: TimeInterval

    public private(set) var phase: SwimSetPhase = .ready
    public private(set) var completedSets: [CompletedSwimSet] = []
    public private(set) var rawEvents: [RawSwimEvent] = []
    public private(set) var wallTapCandidates: [WallTapCandidate] = []
    public private(set) var setFinishDetections: [SetFinishDetection] = []
    public private(set) var totalLaps: Int = 0
    public private(set) var totalDistance: Int = 0
    public private(set) var bestPacePer100: TimeInterval?

    private var pendingLapsInCurrentSet: [RawSwimEvent] = []
    private var countdownSetStartElapsed: TimeInterval?
    private var pendingCountdownGoElapsed: TimeInterval?
    private var pendingSetEnd: SetEnd?
    private var lastSetRawLaps: [RawSwimEvent] = []

    public init(
        pool: PoolConfiguration = .defaultPool,
        lateSetEndWindow: TimeInterval = 6.0,
        sideButtonFinishMatchRadius: TimeInterval = 8.0,
        countdownMatchWindowBeforeAppleStart: TimeInterval = 30.0,
        lastLapMatchWindow: TimeInterval = 8.0,
        lastLapWaitSeconds: TimeInterval = 20.0,
        minimumSetSeconds: TimeInterval = 10.0
    ) {
        self.pool = pool
        self.lateSetEndWindow = lateSetEndWindow
        self.sideButtonFinishMatchRadius = sideButtonFinishMatchRadius
        self.countdownMatchWindowBeforeAppleStart = countdownMatchWindowBeforeAppleStart
        self.lastLapMatchWindow = lastLapMatchWindow
        self.lastLapWaitSeconds = lastLapWaitSeconds
        self.minimumSetSeconds = minimumSetSeconds
    }

    public init(settings: SwimSettings) {
        self.init(pool: settings.pool)
    }

    public var lastCompletedSet: CompletedSwimSet? {
        completedSets.last
    }

    public var lapsInCurrentSet: Int {
        pendingLapsInCurrentSet.count
    }

    public static func snapToNearest15Seconds(_ elapsed: TimeInterval) -> TimeInterval {
        let snapped = (elapsed / 15.0).rounded() * 15.0
        return max(0, snapped)
    }

    public mutating func recordCountdownGo(at elapsed: TimeInterval) {
        rawEvents.append(
            RawSwimEvent(
                kind: .marker,
                startElapsed: elapsed,
                endElapsed: elapsed,
                recordedAtElapsed: elapsed,
                metadataSummary: ["intent": "actionButtonCountdownGo"]
            )
        )
        pendingCountdownGoElapsed = elapsed

        switch phase {
        case .ready, .resting:
            countdownSetStartElapsed = elapsed
            phase = .swimming(lapsInCurrentSet: pendingLapsInCurrentSet.count, setStartElapsed: elapsed)
        case .swimming, .waitingForLastLap:
            break
        }
    }

    public mutating func recordSpike(_ spike: WallTapCandidate) {
        wallTapCandidates.append(spike)
    }

    @discardableResult
    public mutating func recordSetFinish(_ finish: SetFinishDetection) -> SetFinalizationResult? {
        setFinishDetections.append(finish)

        switch phase {
        case let .swimming(_, setStart):
            if let setStart, finish.spikeElapsed - setStart < minimumSetSeconds {
                return nil
            }
            return beginWaitingForLastLap(
                SetEnd(elapsed: finish.spikeElapsed, wallTapElapsed: finish.spikeElapsed, resolution: .wallTap)
            )

        case .waitingForLastLap:
            guard var setEnd = pendingSetEnd,
                  setEnd.wallTapElapsed == nil,
                  let buttonElapsed = setEnd.explicitEndSignalElapsed,
                  abs(finish.spikeElapsed - buttonElapsed) <= sideButtonFinishMatchRadius
            else {
                return nil
            }
            setEnd.elapsed = finish.spikeElapsed
            setEnd.wallTapElapsed = finish.spikeElapsed
            setEnd.resolution = .sideButtonMatchedTap
            pendingSetEnd = setEnd
            phase = .waitingForLastLap(setEndElapsed: setEnd.elapsed, lapsInCurrentSet: pendingLapsInCurrentSet.count)
            return nil

        case let .resting(lastSet):
            guard lastSet.endResolution == .appleFallback,
                  finish.spikeElapsed > lastSet.adjustedStartElapsed,
                  finish.spikeElapsed - lastSet.appleEndElapsed <= lateSetEndWindow
            else {
                return nil
            }
            return replaceLastSetEnd(
                lastSet,
                end: finish.spikeElapsed,
                explicitEndSignal: nil,
                wallTapElapsed: finish.spikeElapsed,
                resolution: .wallTap
            )

        case .ready:
            return nil
        }
    }

    @discardableResult
    public mutating func recordExplicitSetEnd(at elapsed: TimeInterval) -> SetFinalizationResult? {
        rawEvents.append(
            RawSwimEvent(
                kind: .pauseOrResumeRequest,
                startElapsed: elapsed,
                endElapsed: elapsed,
                recordedAtElapsed: elapsed,
                metadataSummary: ["intent": "explicitSetEnd"]
            )
        )

        switch phase {
        case .swimming:
            let finish = finishDetection(near: elapsed)
            return beginWaitingForLastLap(
                SetEnd(
                    elapsed: finish?.spikeElapsed ?? elapsed,
                    explicitEndSignalElapsed: elapsed,
                    wallTapElapsed: finish?.spikeElapsed,
                    resolution: finish != nil ? .sideButtonMatchedTap : .sideButtonFallback
                )
            )

        case .waitingForLastLap:
            guard var setEnd = pendingSetEnd, setEnd.explicitEndSignalElapsed == nil else { return nil }
            setEnd.explicitEndSignalElapsed = elapsed
            if setEnd.wallTapElapsed != nil {
                setEnd.resolution = .sideButtonMatchedTap
            }
            pendingSetEnd = setEnd
            return nil

        case let .resting(lastSet):
            guard lastSet.explicitEndSignalElapsed == nil,
                  elapsed - lastSet.appleEndElapsed <= lateSetEndWindow
            else {
                return nil
            }
            let finish = finishDetection(near: elapsed)
            let wallTapElapsed = finish?.spikeElapsed ?? lastSet.wallTapElapsed
            return replaceLastSetEnd(
                lastSet,
                end: wallTapElapsed ?? elapsed,
                explicitEndSignal: elapsed,
                wallTapElapsed: wallTapElapsed,
                resolution: wallTapElapsed != nil ? .sideButtonMatchedTap : .sideButtonFallback
            )

        case .ready:
            return nil
        }
    }

    @discardableResult
    public mutating func advanceClock(to elapsed: TimeInterval) -> SetFinalizationResult? {
        guard case let .waitingForLastLap(setEnd, _) = phase,
              elapsed - setEnd >= lastLapWaitSeconds
        else {
            return nil
        }
        return finalizeSet(appleSegment: nil)
    }

    @discardableResult
    public mutating func handleRawEvent(_ event: RawSwimEvent) -> SetFinalizationResult? {
        if event.kind == .pauseOrResumeRequest {
            return recordExplicitSetEnd(at: event.recordedAtElapsed)
        }

        rawEvents.append(event)

        switch event.kind {
        case .lap:
            return handleLap(event)
        case .segment:
            return handleAppleSetEnd(event)
        case .pause, .resume, .motionPaused, .motionResumed, .pauseOrResumeRequest, .marker:
            return nil
        }
    }

    @discardableResult
    public mutating func finalizeOpenSetIfNeeded(at elapsed: TimeInterval) -> SetFinalizationResult? {
        if case .waitingForLastLap = phase {
            return finalizeSet(appleSegment: nil)
        }
        guard !pendingLapsInCurrentSet.isEmpty else { return nil }
        let startGuess = countdownSetStartElapsed ?? pendingLapsInCurrentSet.first?.startElapsed ?? max(0, elapsed - 30.0)
        let syntheticSegment = RawSwimEvent(
            kind: .segment,
            startElapsed: min(startGuess, elapsed),
            endElapsed: elapsed,
            recordedAtElapsed: elapsed,
            strokeStyle: pendingLapsInCurrentSet.last?.strokeStyle ?? .freestyle,
            metadataSummary: ["source": "workoutEndFlush"]
        )
        return finalizeSet(appleSegment: syntheticSegment)
    }

    private mutating func handleLap(_ lap: RawSwimEvent) -> SetFinalizationResult? {
        var result: SetFinalizationResult?
        if case let .waitingForLastLap(setEnd, _) = phase {
            if lap.endElapsed <= setEnd + lastLapMatchWindow {
                addLap(lap)
                if lap.endElapsed >= setEnd - lastLapMatchWindow {
                    return finalizeSet(appleSegment: nil)
                }
                phase = .waitingForLastLap(setEndElapsed: setEnd, lapsInCurrentSet: pendingLapsInCurrentSet.count)
                return nil
            }
            result = finalizeSet(appleSegment: nil)
        }

        addLap(lap)
        let start = countdownSetStartElapsed ?? pendingLapsInCurrentSet.first?.startElapsed
        phase = .swimming(lapsInCurrentSet: pendingLapsInCurrentSet.count, setStartElapsed: start)
        return result
    }

    private mutating func addLap(_ lap: RawSwimEvent) {
        pendingLapsInCurrentSet.append(lap)
        totalLaps += 1
        totalDistance += pool.length
    }

    private mutating func handleAppleSetEnd(_ segment: RawSwimEvent) -> SetFinalizationResult? {
        if case .waitingForLastLap = phase {
            return finalizeSet(appleSegment: segment)
        }
        if let lastSet = lastCompletedSet,
           segment.endElapsed >= lastSet.adjustedStartElapsed,
           segment.endElapsed <= lastSet.adjustedEndElapsed + lastLapMatchWindow
        {
            return nil
        }
        return finalizeSet(appleSegment: segment)
    }

    private mutating func beginWaitingForLastLap(_ setEnd: SetEnd) -> SetFinalizationResult? {
        pendingSetEnd = setEnd
        if pendingLapsInCurrentSet.contains(where: { $0.endElapsed >= setEnd.elapsed - lastLapMatchWindow }) {
            return finalizeSet(appleSegment: nil)
        }
        phase = .waitingForLastLap(setEndElapsed: setEnd.elapsed, lapsInCurrentSet: pendingLapsInCurrentSet.count)
        return nil
    }

    private func finishDetection(near elapsed: TimeInterval) -> SetFinishDetection? {
        let lowerBound = lastCompletedSet?.adjustedEndElapsed ?? 0
        return setFinishDetections
            .filter { $0.spikeElapsed > lowerBound && abs($0.spikeElapsed - elapsed) <= sideButtonFinishMatchRadius }
            .min { abs($0.spikeElapsed - elapsed) < abs($1.spikeElapsed - elapsed) }
    }

    private mutating func replaceLastSetEnd(
        _ lastSet: CompletedSwimSet,
        end: TimeInterval,
        explicitEndSignal: TimeInterval?,
        wallTapElapsed: TimeInterval?,
        resolution: SetEndResolution
    ) -> SetFinalizationResult? {
        guard let lastIndex = completedSets.indices.last else { return nil }
        let updated = CompletedSwimSet(
            id: lastSet.id,
            setNumber: lastSet.setNumber,
            lapCount: lastSet.lapCount,
            distance: lastSet.distance,
            poolUnit: lastSet.poolUnit,
            appleStartElapsed: lastSet.appleStartElapsed,
            appleEndElapsed: lastSet.appleEndElapsed,
            adjustedStartElapsed: lastSet.adjustedStartElapsed,
            adjustedEndElapsed: end > lastSet.adjustedStartElapsed ? end : lastSet.adjustedEndElapsed,
            startResolution: lastSet.startResolution,
            explicitEndSignalElapsed: explicitEndSignal,
            wallTapElapsed: wallTapElapsed,
            endResolution: resolution,
            usedFallbackEndTime: wallTapElapsed == nil,
            strokeStyle: lastSet.strokeStyle
        )
        completedSets[lastIndex] = updated
        recomputeBestPace()
        phase = .resting(lastSet: updated)
        return SetFinalizationResult(
            completedSet: updated,
            adjustedIntervals: buildAdjustedIntervals(completedSet: updated, rawLaps: lastSetRawLaps)
        )
    }

    private mutating func finalizeSet(appleSegment: RawSwimEvent?) -> SetFinalizationResult? {
        let setEnd = pendingSetEnd
        let lapCutoff = setEnd.map { $0.elapsed + lastLapMatchWindow } ?? (appleSegment?.endElapsed ?? .infinity) + 1.0
        let laps = pendingLapsInCurrentSet.filter { $0.endElapsed <= lapCutoff }
        let lapsForNextSet = pendingLapsInCurrentSet.filter { $0.endElapsed > lapCutoff }

        let lapCount = max(laps.count, 1)
        let distance = lapCount * pool.length

        let appleStart: TimeInterval
        if let appleSegment, appleSegment.duration > 0 {
            appleStart = appleSegment.startElapsed
        } else {
            appleStart = laps.first?.startElapsed ?? appleSegment?.startElapsed ?? setEnd?.elapsed ?? 0
        }
        let appleEnd = max(appleSegment?.endElapsed ?? laps.last?.endElapsed ?? setEnd?.elapsed ?? appleStart, appleStart)
        let previousSetEnd = completedSets.last?.adjustedEndElapsed ?? 0

        let countdownGo = [countdownSetStartElapsed, pendingCountdownGoElapsed]
            .compactMap { $0 }
            .first { isCountdownGo($0, forAppleStart: appleStart, after: previousSetEnd) }

        var adjustedStart: TimeInterval
        let startResolution: SetStartResolution
        if let countdownGo {
            adjustedStart = countdownGo
            startResolution = .actionButtonCountdown
        } else {
            startResolution = .appleSnapped15s
            adjustedStart = Self.snapToNearest15Seconds(appleStart)
            if adjustedStart < previousSetEnd {
                adjustedStart = max(previousSetEnd, appleStart)
            }
        }

        let rawAdjustedEnd = setEnd?.elapsed ?? appleEnd
        let adjustedEnd: TimeInterval
        if rawAdjustedEnd > adjustedStart {
            adjustedEnd = rawAdjustedEnd
        } else {
            adjustedStart = min(appleStart, rawAdjustedEnd)
            adjustedEnd = max(appleEnd, adjustedStart)
        }

        let stroke = dominantStroke(
            laps: laps,
            fallback: appleSegment?.strokeStyle ?? .freestyle
        )

        let completedSet = CompletedSwimSet(
            setNumber: completedSets.count + 1,
            lapCount: lapCount,
            distance: distance,
            poolUnit: pool.unit,
            appleStartElapsed: appleStart,
            appleEndElapsed: appleEnd,
            adjustedStartElapsed: adjustedStart,
            adjustedEndElapsed: adjustedEnd,
            startResolution: startResolution,
            explicitEndSignalElapsed: setEnd?.explicitEndSignalElapsed,
            wallTapElapsed: setEnd?.wallTapElapsed,
            endResolution: setEnd?.resolution ?? .appleFallback,
            usedFallbackEndTime: setEnd?.wallTapElapsed == nil,
            strokeStyle: stroke
        )

        let adjustedIntervals = buildAdjustedIntervals(completedSet: completedSet, rawLaps: laps)

        completedSets.append(completedSet)
        recomputeBestPace()

        lastSetRawLaps = laps
        pendingLapsInCurrentSet = lapsForNextSet
        countdownSetStartElapsed = nil
        pendingSetEnd = nil
        if let countdownGo, countdownGo == pendingCountdownGoElapsed {
            pendingCountdownGoElapsed = nil
        }

        if let nextSetGo = pendingCountdownGoElapsed, nextSetGo > appleStart + 2.0 {
            countdownSetStartElapsed = nextSetGo
            phase = .swimming(lapsInCurrentSet: pendingLapsInCurrentSet.count, setStartElapsed: nextSetGo)
        } else if let firstLapOfNextSet = pendingLapsInCurrentSet.first {
            pendingCountdownGoElapsed = nil
            phase = .swimming(lapsInCurrentSet: pendingLapsInCurrentSet.count, setStartElapsed: firstLapOfNextSet.startElapsed)
        } else {
            pendingCountdownGoElapsed = nil
            phase = .resting(lastSet: completedSet)
        }

        return SetFinalizationResult(
            completedSet: completedSet,
            adjustedIntervals: adjustedIntervals
        )
    }

    private mutating func recomputeBestPace() {
        bestPacePer100 = completedSets.compactMap(\.pacePer100).min()
    }

    private func isCountdownGo(
        _ go: TimeInterval,
        forAppleStart appleStart: TimeInterval,
        after lowerBound: TimeInterval
    ) -> Bool {
        go >= lowerBound
            && go <= appleStart + 2.0
            && appleStart - go <= countdownMatchWindowBeforeAppleStart
    }

    private func dominantStroke(
        laps: [RawSwimEvent],
        fallback: SwimStrokeStyle
    ) -> SwimStrokeStyle {
        let strokes = laps.compactMap(\.strokeStyle).filter { $0 != .unknown }
        guard !strokes.isEmpty else { return fallback }
        let unique = Set(strokes)
        if unique.count == 1, let only = unique.first {
            return only
        }
        return .mixed
    }

    private func buildAdjustedIntervals(
        completedSet: CompletedSwimSet,
        rawLaps: [RawSwimEvent]
    ) -> [AdjustedWorkoutInterval] {
        var intervals: [AdjustedWorkoutInterval] = []
        let start = completedSet.adjustedStartElapsed
        let end = completedSet.adjustedEndElapsed
        let duration = max(0, end - start)

        if !rawLaps.isEmpty, duration > 0 {
            let arePointLaps = rawLaps.allSatisfy { $0.duration == 0 }
            let rawStart = completedSet.appleStartElapsed
            let rawEnd = completedSet.appleEndElapsed
            let rawSpan = rawEnd - rawStart

            if arePointLaps {
                if rawSpan > 0 {
                    let scale = duration / rawSpan
                    for (index, lap) in rawLaps.enumerated() {
                        let lapPoint = index == rawLaps.count - 1
                            ? end
                            : max(start, min(end, start + (lap.endElapsed - rawStart) * scale))
                        intervals.append(
                            AdjustedWorkoutInterval(
                                kind: .lap,
                                startElapsed: lapPoint,
                                endElapsed: lapPoint,
                                strokeStyle: lap.strokeStyle ?? completedSet.strokeStyle
                            )
                        )
                    }
                } else {
                    let lapLength = duration / Double(rawLaps.count)
                    for (index, lap) in rawLaps.enumerated() {
                        let lapPoint = index == rawLaps.count - 1 ? end : start + Double(index + 1) * lapLength
                        intervals.append(
                            AdjustedWorkoutInterval(
                                kind: .lap,
                                startElapsed: lapPoint,
                                endElapsed: lapPoint,
                                strokeStyle: lap.strokeStyle ?? completedSet.strokeStyle
                            )
                        )
                    }
                }
            } else if rawSpan > 0 {
                let scale = duration / rawSpan
                for (index, lap) in rawLaps.enumerated() {
                    let lapStart = index == 0 ? start : start + (lap.startElapsed - rawStart) * scale
                    let lapEnd = index == rawLaps.count - 1 ? end : start + (lap.endElapsed - rawStart) * scale
                    intervals.append(
                        AdjustedWorkoutInterval(
                            kind: .lap,
                            startElapsed: lapStart,
                            endElapsed: max(lapStart, lapEnd),
                            strokeStyle: lap.strokeStyle ?? completedSet.strokeStyle
                        )
                    )
                }
            } else {
                let lapLength = duration / Double(rawLaps.count)
                for (index, lap) in rawLaps.enumerated() {
                    let lapStart = start + Double(index) * lapLength
                    let lapEnd = index == rawLaps.count - 1 ? end : lapStart + lapLength
                    intervals.append(
                        AdjustedWorkoutInterval(
                            kind: .lap,
                            startElapsed: lapStart,
                            endElapsed: lapEnd,
                            strokeStyle: lap.strokeStyle ?? completedSet.strokeStyle
                        )
                    )
                }
            }
        }

        intervals.append(
            AdjustedWorkoutInterval(
                kind: .segment,
                startElapsed: start,
                endElapsed: end,
                strokeStyle: completedSet.strokeStyle
            )
        )
        return intervals
    }
}
