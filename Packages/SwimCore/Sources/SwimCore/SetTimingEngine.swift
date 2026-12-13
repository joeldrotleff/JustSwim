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
    public var tapMatchWindowAfterAppleEnd: TimeInterval
    public var sideButtonTapMatchRadius: TimeInterval
    public var pushOffMatchWindowBeforeAppleStart: TimeInterval
    public var countdownMatchWindowBeforeAppleStart: TimeInterval
    public var calculatingTimeoutSeconds: TimeInterval

    public private(set) var phase: SwimSetPhase = .ready
    public private(set) var completedSets: [CompletedSwimSet] = []
    public private(set) var rawEvents: [RawSwimEvent] = []
    public private(set) var pushOffCandidates: [PushOffCandidate] = []
    public private(set) var wallTapCandidates: [WallTapCandidate] = []
    public private(set) var totalLaps: Int = 0
    public private(set) var totalDistance: Int = 0
    public private(set) var bestPacePer100: TimeInterval?

    private var pendingLapsInCurrentSet: [RawSwimEvent] = []
    private var activePushOffElapsed: TimeInterval?
    private var pendingExplicitSetEndElapsed: TimeInterval?
    private var pendingCountdownGoElapsed: TimeInterval?
    private var recentAcceptedPushOffs: [PushOffCandidate] = []
    private var recentAcceptedWallTaps: [WallTapCandidate] = []
    private var lastUsedPushOffID: UUID?
    private var lastUsedTapID: UUID?

    public init(
        pool: PoolConfiguration = .defaultPool,
        tapAccelerationThreshold: Double = 3.2,
        tapMatchWindowBeforeAppleEnd: TimeInterval = 20.0,
        tapMatchWindowAfterAppleEnd: TimeInterval = 2.0,
        sideButtonTapMatchRadius: TimeInterval = 8.0,
        pushOffMatchWindowBeforeAppleStart: TimeInterval = 12.0,
        countdownMatchWindowBeforeAppleStart: TimeInterval = 30.0,
        calculatingTimeoutSeconds: TimeInterval = 15.0
    ) {
        self.pool = pool
        self.tapAccelerationThreshold = tapAccelerationThreshold
        self.tapMatchWindowBeforeAppleEnd = tapMatchWindowBeforeAppleEnd
        self.tapMatchWindowAfterAppleEnd = tapMatchWindowAfterAppleEnd
        self.sideButtonTapMatchRadius = sideButtonTapMatchRadius
        self.pushOffMatchWindowBeforeAppleStart = pushOffMatchWindowBeforeAppleStart
        self.countdownMatchWindowBeforeAppleStart = countdownMatchWindowBeforeAppleStart
        self.calculatingTimeoutSeconds = calculatingTimeoutSeconds
    }

    public init(settings: SwimSettings) {
        self.init(
            pool: settings.pool,
            tapAccelerationThreshold: settings.tapAccelerationThreshold,
            tapMatchWindowBeforeAppleEnd: settings.tapMatchWindowBeforeAppleEnd,
            tapMatchWindowAfterAppleEnd: settings.tapMatchWindowAfterAppleEnd,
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

    public mutating func recordPushOff(at elapsed: TimeInterval) {
        activePushOffElapsed = elapsed
        phase = .swimming(lapsInCurrentSet: pendingLapsInCurrentSet.count, setStartElapsed: elapsed)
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
            activePushOffElapsed = elapsed
            phase = .swimming(lapsInCurrentSet: pendingLapsInCurrentSet.count, setStartElapsed: elapsed)
        case .swimming, .calculating:
            break
        }
    }

    public mutating func recordPushOffCandidate(_ candidate: PushOffCandidate) {
        pushOffCandidates.append(candidate)
        guard candidate.accepted else { return }

        recentAcceptedPushOffs.append(candidate)
        if recentAcceptedPushOffs.count > 30 {
            recentAcceptedPushOffs.removeFirst(recentAcceptedPushOffs.count - 30)
        }

        switch phase {
        case .ready, .resting:
            activePushOffElapsed = candidate.elapsed
            phase = .swimming(lapsInCurrentSet: pendingLapsInCurrentSet.count, setStartElapsed: candidate.elapsed)
        case .swimming, .calculating:
            break
        }
    }

    public mutating func recordWallTapCandidate(_ candidate: WallTapCandidate) {
        wallTapCandidates.append(candidate)
        guard candidate.accepted else { return }

        recentAcceptedWallTaps.append(candidate)
        if recentAcceptedWallTaps.count > 30 {
            recentAcceptedWallTaps.removeFirst(recentAcceptedWallTaps.count - 30)
        }

        switch phase {
        case let .swimming(laps, _), let .calculating(_, laps):
            let cue = pendingExplicitSetEndElapsed ?? candidate.elapsed
            phase = .calculating(cueElapsed: cue, lapsInCurrentSet: laps)
        case .ready, .resting:
            break
        }
    }

    @discardableResult
    public mutating func recordExplicitSetEnd(at elapsed: TimeInterval) -> CompletedSwimSet? {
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
                  elapsed - lastSet.appleEndElapsed <= 6.0,
                  let lastIndex = completedSets.indices.last
            else {
                return nil
            }
            let matchedTap = findNearestWallTap(
                around: elapsed,
                after: lastSet.adjustedStartElapsed,
                allowCurrentTapID: lastSet.wallTapElapsed != nil ? lastUsedTapID : nil
            )
            let newEnd = matchedTap?.elapsed ?? elapsed
            let adjustedEnd = newEnd > lastSet.adjustedStartElapsed ? newEnd : lastSet.adjustedEndElapsed
            let endResolution: SetEndResolution = matchedTap != nil ? .sideButtonMatchedTap : .sideButtonFallback

            let updated = CompletedSwimSet(
                id: lastSet.id,
                setNumber: lastSet.setNumber,
                lapCount: lastSet.lapCount,
                distance: lastSet.distance,
                poolUnit: lastSet.poolUnit,
                appleStartElapsed: lastSet.appleStartElapsed,
                appleEndElapsed: lastSet.appleEndElapsed,
                adjustedStartElapsed: lastSet.adjustedStartElapsed,
                adjustedEndElapsed: adjustedEnd,
                pushOffClueElapsed: lastSet.pushOffClueElapsed,
                startResolution: lastSet.startResolution,
                explicitEndSignalElapsed: elapsed,
                wallTapElapsed: matchedTap?.elapsed,
                endResolution: endResolution,
                usedFallbackEndTime: matchedTap == nil,
                tapThresholdUsed: matchedTap?.thresholdUsed ?? lastSet.tapThresholdUsed,
                strokeStyle: lastSet.strokeStyle
            )

            if let matchedTap {
                lastUsedTapID = matchedTap.id
            }
            completedSets[lastIndex] = updated
            recomputeBestPace()
            phase = .resting(lastSet: updated)
            return updated

        case .ready:
            return nil
        }
    }

    public mutating func advanceClock(to elapsed: TimeInterval) {
        guard case let .calculating(cueElapsed, laps) = phase else { return }
        if elapsed - cueElapsed >= calculatingTimeoutSeconds {
            phase = .swimming(lapsInCurrentSet: laps, setStartElapsed: activePushOffElapsed)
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
            let start = activePushOffElapsed ?? pendingLapsInCurrentSet.first?.startElapsed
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
        let startGuess = activePushOffElapsed ?? pendingLapsInCurrentSet.first?.startElapsed ?? max(0, elapsed - 30.0)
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
        let matchedPushOff = countdownGo == nil
            ? findMatchingPushOff(appleStart: appleStart, lowerBound: previousSetEnd)
            : nil

        var adjustedStart: TimeInterval
        let startResolution: SetStartResolution
        if let countdownGo {
            adjustedStart = countdownGo
            startResolution = .actionButtonCountdown
        } else {
            let startAnchor = matchedPushOff?.elapsed ?? appleStart
            startResolution = matchedPushOff != nil ? .accelerometerSnapped15s : .appleSnapped15s
            adjustedStart = Self.snapToNearest15Seconds(startAnchor)
            if adjustedStart < previousSetEnd {
                adjustedStart = max(previousSetEnd, startAnchor)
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

        if let matchedPushOff {
            lastUsedPushOffID = matchedPushOff.id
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
            pushOffClueElapsed: matchedPushOff?.elapsed,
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

        pendingLapsInCurrentSet.removeAll()
        activePushOffElapsed = nil
        pendingExplicitSetEndElapsed = nil
        if countdownGo != nil {
            pendingCountdownGoElapsed = nil
        }

        if let nextSetGo = pendingCountdownGoElapsed, nextSetGo > appleStart + 2.0 {
            activePushOffElapsed = nextSetGo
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

    private func findMatchingPushOff(
        appleStart: TimeInterval,
        lowerBound: TimeInterval
    ) -> PushOffCandidate? {
        let earliestAllowed = max(lowerBound, appleStart - pushOffMatchWindowBeforeAppleStart)
        let latestAllowed = appleStart + 2.0

        return recentAcceptedPushOffs.first { candidate in
            candidate.id != lastUsedPushOffID
                && candidate.elapsed >= earliestAllowed
                && candidate.elapsed <= latestAllowed
        }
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
        let latestAllowed = appleEnd + tapMatchWindowAfterAppleEnd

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
