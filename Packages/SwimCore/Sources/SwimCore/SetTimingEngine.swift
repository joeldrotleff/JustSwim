import Foundation

public enum SwimSetPhase: Equatable, Sendable {
    case ready
    case swimming(lapsInCurrentSet: Int, setStartElapsed: TimeInterval?)
    case waitingForLastLap(estimatedSet: CompletedSwimSet)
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
        let buttonPressElapsed: TimeInterval
        let wallTouch: WallTapCandidate?
        let elapsed: TimeInterval
    }

    private struct BuiltSet {
        let set: CompletedSwimSet
        let laps: [RawSwimEvent]
        let lapsForNextSet: [RawSwimEvent]
        let countdownGo: TimeInterval?
    }

    public var pool: PoolConfiguration
    public var lateSetEndWindow: TimeInterval
    public var countdownMatchWindowBeforeAppleStart: TimeInterval
    public var lastLapMatchWindow: TimeInterval
    public var lastLapWaitSeconds: TimeInterval
    public var setEndBeforePressWithoutTouch: TimeInterval

    public private(set) var phase: SwimSetPhase = .ready
    public private(set) var completedSets: [CompletedSwimSet] = []
    public private(set) var rawEvents: [RawSwimEvent] = []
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
        countdownMatchWindowBeforeAppleStart: TimeInterval = 30.0,
        lastLapMatchWindow: TimeInterval = 8.0,
        lastLapWaitSeconds: TimeInterval = 20.0,
        setEndBeforePressWithoutTouch: TimeInterval = 1.0
    ) {
        self.pool = pool
        self.lateSetEndWindow = lateSetEndWindow
        self.countdownMatchWindowBeforeAppleStart = countdownMatchWindowBeforeAppleStart
        self.lastLapMatchWindow = lastLapMatchWindow
        self.lastLapWaitSeconds = lastLapWaitSeconds
        self.setEndBeforePressWithoutTouch = setEndBeforePressWithoutTouch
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

    @discardableResult
    public mutating func recordSetEndPress(
        at pressElapsed: TimeInterval,
        wallTouch: WallTapCandidate?
    ) -> SetFinalizationResult? {
        var metadata = ["intent": "setEndPress"]
        if let wallTouch {
            metadata["wallTouchElapsed"] = String(format: "%.3f", wallTouch.elapsed)
            metadata["wallTouchPeakAcceleration"] = String(format: "%.2f", wallTouch.peakAcceleration)
        }
        rawEvents.append(
            RawSwimEvent(
                kind: .pauseOrResumeRequest,
                startElapsed: pressElapsed,
                endElapsed: pressElapsed,
                recordedAtElapsed: pressElapsed,
                metadataSummary: metadata
            )
        )
        let setEnd = SetEnd(
            buttonPressElapsed: pressElapsed,
            wallTouch: wallTouch,
            elapsed: wallTouch?.elapsed ?? pressElapsed - setEndBeforePressWithoutTouch
        )

        switch phase {
        case .swimming:
            pendingSetEnd = setEnd
            if pendingLapsInCurrentSet.contains(where: { $0.endElapsed >= setEnd.elapsed - lastLapMatchWindow }) {
                return finalizeSet(appleSegment: nil)
            }
            phase = .waitingForLastLap(estimatedSet: buildSet(appleSegment: nil, countsUnreportedLastLap: true).set)
            return nil

        case let .resting(lastSet):
            guard lastSet.endResolution == .appleFallback,
                  pressElapsed - lastSet.appleEndElapsed <= lateSetEndWindow
            else {
                return nil
            }
            return moveLastSetEnd(lastSet, to: setEnd)

        case .ready, .waitingForLastLap:
            return nil
        }
    }

    @discardableResult
    public mutating func advanceClock(to elapsed: TimeInterval) -> SetFinalizationResult? {
        guard case .waitingForLastLap = phase,
              let setEnd = pendingSetEnd,
              elapsed - setEnd.elapsed >= lastLapWaitSeconds
        else {
            return nil
        }
        return finalizeSet(appleSegment: nil, countsUnreportedLastLap: true)
    }

    @discardableResult
    public mutating func handleRawEvent(_ event: RawSwimEvent) -> SetFinalizationResult? {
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
            return finalizeSet(appleSegment: nil, countsUnreportedLastLap: true)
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
        if case .waitingForLastLap = phase, let setEnd = pendingSetEnd {
            if lap.endElapsed <= setEnd.elapsed + lastLapMatchWindow {
                addLap(lap)
                if lap.endElapsed >= setEnd.elapsed - lastLapMatchWindow {
                    return finalizeSet(appleSegment: nil)
                }
                phase = .waitingForLastLap(estimatedSet: buildSet(appleSegment: nil, countsUnreportedLastLap: true).set)
                return nil
            }
            result = finalizeSet(appleSegment: nil, countsUnreportedLastLap: true)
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

    private mutating func moveLastSetEnd(_ lastSet: CompletedSwimSet, to setEnd: SetEnd) -> SetFinalizationResult? {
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
            adjustedEndElapsed: setEnd.elapsed > lastSet.adjustedStartElapsed ? setEnd.elapsed : lastSet.adjustedEndElapsed,
            startResolution: lastSet.startResolution,
            explicitEndSignalElapsed: setEnd.buttonPressElapsed,
            wallTapElapsed: setEnd.wallTouch?.elapsed,
            wallTouchPeakAcceleration: setEnd.wallTouch?.peakAcceleration,
            endResolution: setEnd.wallTouch != nil ? .sideButtonMatchedTap : .sideButtonFallback,
            usedFallbackEndTime: setEnd.wallTouch == nil,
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

    private func buildSet(appleSegment: RawSwimEvent?, countsUnreportedLastLap: Bool) -> BuiltSet {
        let setEnd = pendingSetEnd
        let lapCutoff = setEnd.map { $0.elapsed + lastLapMatchWindow } ?? (appleSegment?.endElapsed ?? .infinity) + 1.0
        let laps = pendingLapsInCurrentSet.filter { $0.endElapsed <= lapCutoff }
        let lapsForNextSet = pendingLapsInCurrentSet.filter { $0.endElapsed > lapCutoff }

        let lapCount = max(countsUnreportedLastLap ? laps.count + 1 : laps.count, 1)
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

        let endResolution: SetEndResolution
        if let setEnd {
            endResolution = setEnd.wallTouch != nil ? .sideButtonMatchedTap : .sideButtonFallback
        } else {
            endResolution = .appleFallback
        }

        let set = CompletedSwimSet(
            setNumber: completedSets.count + 1,
            lapCount: lapCount,
            distance: distance,
            poolUnit: pool.unit,
            appleStartElapsed: appleStart,
            appleEndElapsed: appleEnd,
            adjustedStartElapsed: adjustedStart,
            adjustedEndElapsed: adjustedEnd,
            startResolution: startResolution,
            explicitEndSignalElapsed: setEnd?.buttonPressElapsed,
            wallTapElapsed: setEnd?.wallTouch?.elapsed,
            wallTouchPeakAcceleration: setEnd?.wallTouch?.peakAcceleration,
            endResolution: endResolution,
            usedFallbackEndTime: setEnd?.wallTouch == nil,
            strokeStyle: dominantStroke(laps: laps, fallback: appleSegment?.strokeStyle ?? .freestyle)
        )
        return BuiltSet(set: set, laps: laps, lapsForNextSet: lapsForNextSet, countdownGo: countdownGo)
    }

    private mutating func finalizeSet(
        appleSegment: RawSwimEvent?,
        countsUnreportedLastLap: Bool = false
    ) -> SetFinalizationResult? {
        let built = buildSet(appleSegment: appleSegment, countsUnreportedLastLap: countsUnreportedLastLap)
        let completedSet = built.set
        let adjustedIntervals = buildAdjustedIntervals(completedSet: completedSet, rawLaps: built.laps)

        completedSets.append(completedSet)
        recomputeBestPace()

        lastSetRawLaps = built.laps
        pendingLapsInCurrentSet = built.lapsForNextSet
        countdownSetStartElapsed = nil
        pendingSetEnd = nil
        if let countdownGo = built.countdownGo, countdownGo == pendingCountdownGoElapsed {
            pendingCountdownGoElapsed = nil
        }

        if let nextSetGo = pendingCountdownGoElapsed, nextSetGo > completedSet.appleStartElapsed + 2.0 {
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
