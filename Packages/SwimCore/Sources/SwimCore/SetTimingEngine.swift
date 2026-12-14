import Foundation

public enum SwimSetPhase: Equatable, Sendable {
    case ready
    case swimming(lapsInCurrentSet: Int, setStartElapsed: TimeInterval?)
    case calculating(cueElapsed: TimeInterval, lapsInCurrentSet: Int)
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
    public var pool: PoolConfiguration
    public var tapAccelerationThreshold: Double
    public var tapMatchWindowBeforeAppleEnd: TimeInterval
    public var lateSetEndWindow: TimeInterval
    public var sideButtonTapMatchRadius: TimeInterval
    public var countdownMatchWindowBeforeAppleStart: TimeInterval
    public var calculatingTimeoutSeconds: TimeInterval

    public private(set) var phase: SwimSetPhase = .ready
    public private(set) var completedSets: [CompletedSwimSet] = []
    public private(set) var rawEvents: [RawSwimEvent] = []
    public private(set) var wallTapCandidates: [WallTapCandidate] = []
    public private(set) var totalLaps: Int = 0
    public private(set) var totalDistance: Int = 0
    public private(set) var bestPacePer100: TimeInterval?

    private var pendingLapsInCurrentSet: [RawSwimEvent] = []
    private var countdownSetStartElapsed: TimeInterval?
    private var pendingExplicitSetEndElapsed: TimeInterval?
    private var pendingCountdownGoElapsed: TimeInterval?
    private var recentAcceptedWallTaps: [WallTapCandidate] = []
    private var lastUsedTapID: UUID?
    private var lastSetRawLaps: [RawSwimEvent] = []

    public init(
        pool: PoolConfiguration = .defaultPool,
        tapAccelerationThreshold: Double = 3.2,
        tapMatchWindowBeforeAppleEnd: TimeInterval = 20.0,
        lateSetEndWindow: TimeInterval = 6.0,
        sideButtonTapMatchRadius: TimeInterval = 8.0,
        countdownMatchWindowBeforeAppleStart: TimeInterval = 30.0,
        calculatingTimeoutSeconds: TimeInterval = 15.0
    ) {
        self.pool = pool
        self.tapAccelerationThreshold = tapAccelerationThreshold
        self.tapMatchWindowBeforeAppleEnd = tapMatchWindowBeforeAppleEnd
        self.lateSetEndWindow = lateSetEndWindow
        self.sideButtonTapMatchRadius = sideButtonTapMatchRadius
        self.countdownMatchWindowBeforeAppleStart = countdownMatchWindowBeforeAppleStart
        self.calculatingTimeoutSeconds = calculatingTimeoutSeconds
    }

    public init(settings: SwimSettings) {
        self.init(
            pool: settings.pool,
            tapAccelerationThreshold: settings.tapAccelerationThreshold,
            tapMatchWindowBeforeAppleEnd: settings.tapMatchWindowBeforeAppleEnd,
            sideButtonTapMatchRadius: settings.sideButtonTapMatchRadius
        )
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
        case .swimming, .calculating:
            break
        }
    }

    @discardableResult
    public mutating func recordWallTapCandidate(_ candidate: WallTapCandidate) -> SetFinalizationResult? {
        wallTapCandidates.append(candidate)
        guard candidate.accepted else { return nil }

        recentAcceptedWallTaps.append(candidate)
        if recentAcceptedWallTaps.count > 30 {
            recentAcceptedWallTaps.removeFirst(recentAcceptedWallTaps.count - 30)
        }

        switch phase {
        case let .swimming(laps, _), let .calculating(_, laps):
            let cue = pendingExplicitSetEndElapsed ?? candidate.elapsed
            phase = .calculating(cueElapsed: cue, lapsInCurrentSet: laps)
            return nil
        case let .resting(lastSet):
            guard isWaitingForLateWallTap(at: candidate.elapsed),
                  candidate.elapsed > lastSet.adjustedStartElapsed
            else {
                return nil
            }
            lastUsedTapID = candidate.id
            return replaceLastSetEnd(
                lastSet,
                end: candidate.elapsed,
                explicitEndSignal: nil,
                wallTap: candidate,
                resolution: .wallTap
            )
        case .ready:
            return nil
        }
    }

    public func isWaitingForLateWallTap(at elapsed: TimeInterval) -> Bool {
        guard case let .resting(lastSet) = phase else { return false }
        return lastSet.endResolution == .appleFallback && elapsed - lastSet.appleEndElapsed <= lateSetEndWindow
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
        case let .swimming(laps, _), let .calculating(_, laps):
            pendingExplicitSetEndElapsed = elapsed
            phase = .calculating(cueElapsed: elapsed, lapsInCurrentSet: laps)
            return nil

        case let .resting(lastSet):
            guard lastSet.explicitEndSignalElapsed == nil,
                  elapsed - lastSet.appleEndElapsed <= lateSetEndWindow
            else {
                return nil
            }
            let matchedTap = findNearestWallTap(
                around: elapsed,
                after: lastSet.adjustedStartElapsed,
                allowCurrentTapID: lastSet.wallTapElapsed != nil ? lastUsedTapID : nil
            )
            if let matchedTap {
                lastUsedTapID = matchedTap.id
            }
            return replaceLastSetEnd(
                lastSet,
                end: matchedTap?.elapsed ?? elapsed,
                explicitEndSignal: elapsed,
                wallTap: matchedTap,
                resolution: matchedTap != nil ? .sideButtonMatchedTap : .sideButtonFallback
            )

        case .ready:
            return nil
        }
    }

    private mutating func replaceLastSetEnd(
        _ lastSet: CompletedSwimSet,
        end: TimeInterval,
        explicitEndSignal: TimeInterval?,
        wallTap: WallTapCandidate?,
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
            wallTapElapsed: wallTap?.elapsed,
            endResolution: resolution,
            usedFallbackEndTime: wallTap == nil,
            tapThresholdUsed: wallTap?.thresholdUsed ?? lastSet.tapThresholdUsed,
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

    public mutating func advanceClock(to elapsed: TimeInterval) {
        guard case let .calculating(cueElapsed, laps) = phase else { return }
        if elapsed - cueElapsed >= calculatingTimeoutSeconds {
            phase = .swimming(lapsInCurrentSet: laps, setStartElapsed: countdownSetStartElapsed)
        }
    }

    @discardableResult
    public mutating func handleRawEvent(_ event: RawSwimEvent) -> SetFinalizationResult? {
        if event.kind == .pauseOrResumeRequest {
            _ = recordExplicitSetEnd(at: event.recordedAtElapsed)
            return nil
        }

        rawEvents.append(event)

        switch event.kind {
        case .lap:
            pendingLapsInCurrentSet.append(event)
            totalLaps += 1
            totalDistance += pool.length
            let start = countdownSetStartElapsed ?? pendingLapsInCurrentSet.first?.startElapsed
            phase = .swimming(lapsInCurrentSet: pendingLapsInCurrentSet.count, setStartElapsed: start)
            return nil

        case .segment:
            return finalizeSet(from: event)

        case .pause, .resume, .motionPaused, .motionResumed, .pauseOrResumeRequest, .marker:
            return nil
        }
    }

    @discardableResult
    public mutating func finalizeOpenSetIfNeeded(at elapsed: TimeInterval) -> SetFinalizationResult? {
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
        return finalizeSet(from: syntheticSegment)
    }

    private mutating func finalizeSet(from segmentEvent: RawSwimEvent) -> SetFinalizationResult? {
        let lapCount = max(pendingLapsInCurrentSet.count, 1)
        let distance = lapCount * pool.length

        let appleStart: TimeInterval
        if segmentEvent.duration > 0 {
            appleStart = segmentEvent.startElapsed
        } else {
            appleStart = pendingLapsInCurrentSet.first?.startElapsed ?? segmentEvent.startElapsed
        }
        let appleEnd = max(segmentEvent.endElapsed, appleStart)
        let previousSetEnd = completedSets.last?.adjustedEndElapsed ?? 0

        let countdownGo = matchingCountdownGo(appleStart: appleStart, lowerBound: previousSetEnd)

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

        let explicitEnd = pendingExplicitSetEndElapsed
        let matchedTap: WallTapCandidate?
        let rawAdjustedEnd: TimeInterval
        let endResolution: SetEndResolution
        let usedFallbackEndTime: Bool

        if let explicitEnd {
            matchedTap = findNearestWallTap(around: explicitEnd, after: adjustedStart, allowCurrentTapID: nil)
            if let matchedTap {
                rawAdjustedEnd = matchedTap.elapsed
                endResolution = .sideButtonMatchedTap
                usedFallbackEndTime = false
            } else {
                rawAdjustedEnd = explicitEnd
                endResolution = .sideButtonFallback
                usedFallbackEndTime = true
            }
        } else {
            matchedTap = findMatchingWallTap(
                appleStart: appleStart,
                appleEnd: appleEnd,
                lowerBound: max(previousSetEnd, adjustedStart)
            )
            if let matchedTap {
                rawAdjustedEnd = matchedTap.elapsed
                endResolution = .wallTap
                usedFallbackEndTime = false
            } else {
                rawAdjustedEnd = appleEnd
                endResolution = .appleFallback
                usedFallbackEndTime = true
            }
        }

        let adjustedEnd: TimeInterval
        if rawAdjustedEnd > adjustedStart {
            adjustedEnd = rawAdjustedEnd
        } else {
            adjustedStart = min(appleStart, rawAdjustedEnd)
            adjustedEnd = max(appleEnd, adjustedStart)
        }

        if let matchedTap {
            lastUsedTapID = matchedTap.id
        }

        let stroke = dominantStroke(
            laps: pendingLapsInCurrentSet,
            fallback: segmentEvent.strokeStyle ?? .freestyle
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
            explicitEndSignalElapsed: explicitEnd,
            wallTapElapsed: matchedTap?.elapsed,
            endResolution: endResolution,
            usedFallbackEndTime: usedFallbackEndTime,
            tapThresholdUsed: matchedTap?.thresholdUsed ?? tapAccelerationThreshold,
            strokeStyle: stroke
        )

        let adjustedIntervals = buildAdjustedIntervals(
            completedSet: completedSet,
            rawLaps: pendingLapsInCurrentSet
        )

        completedSets.append(completedSet)
        recomputeBestPace()

        lastSetRawLaps = pendingLapsInCurrentSet
        pendingLapsInCurrentSet.removeAll()
        countdownSetStartElapsed = nil
        pendingExplicitSetEndElapsed = nil
        if countdownGo != nil {
            pendingCountdownGoElapsed = nil
        }

        if let nextSetGo = pendingCountdownGoElapsed, nextSetGo > appleStart + 2.0 {
            countdownSetStartElapsed = nextSetGo
            phase = .swimming(lapsInCurrentSet: 0, setStartElapsed: nextSetGo)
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

    private func matchingCountdownGo(appleStart: TimeInterval, lowerBound: TimeInterval) -> TimeInterval? {
        guard let go = pendingCountdownGoElapsed,
              go >= lowerBound,
              go <= appleStart + 2.0,
              appleStart - go <= countdownMatchWindowBeforeAppleStart
        else {
            return nil
        }
        return go
    }

    private func findNearestWallTap(
        around referenceElapsed: TimeInterval,
        after lowerBound: TimeInterval,
        allowCurrentTapID: UUID?
    ) -> WallTapCandidate? {
        let candidates = recentAcceptedWallTaps.filter { tap in
            let notReused = tap.id != lastUsedTapID || tap.id == allowCurrentTapID
            return notReused
                && tap.elapsed > lowerBound
                && abs(tap.elapsed - referenceElapsed) <= sideButtonTapMatchRadius
        }
        return candidates.min { lhs, rhs in
            abs(lhs.elapsed - referenceElapsed) < abs(rhs.elapsed - referenceElapsed)
        }
    }

    private func findMatchingWallTap(
        appleStart: TimeInterval,
        appleEnd: TimeInterval,
        lowerBound: TimeInterval
    ) -> WallTapCandidate? {
        let earliestAllowed = max(lowerBound, appleStart, appleEnd - tapMatchWindowBeforeAppleEnd)
        let latestAllowed = appleEnd + lateSetEndWindow

        return recentAcceptedWallTaps.last { tap in
            tap.id != lastUsedTapID
                && tap.elapsed > earliestAllowed
                && tap.elapsed <= latestAllowed
        }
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
