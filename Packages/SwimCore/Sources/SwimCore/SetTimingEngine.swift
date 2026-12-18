import Foundation

public enum SwimMode: Equatable, Sendable {
    case resting
    case swimming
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
    private struct SetEndPress: Sendable {
        let elapsed: TimeInterval
        let wallTouch: WallTapCandidate?
    }

    private struct OpenSet: Sendable {
        var countdownGo: TimeInterval?
        var laps: [RawSwimEvent] = []
    }

    private struct EndedSet: Sendable {
        let id = UUID()
        var swim: OpenSet
        let press: SetEndPress
    }

    public var pool: PoolConfiguration
    public var countdownMatchWindowBeforeAppleStart: TimeInterval
    public var lastLapMatchWindow: TimeInterval
    public var lastLapWaitSeconds: TimeInterval
    public var setEndBeforePressWithoutTouch: TimeInterval

    public private(set) var mode: SwimMode = .resting
    public private(set) var completedSets: [CompletedSwimSet] = []
    public private(set) var estimatedSet: CompletedSwimSet?
    public private(set) var rawEvents: [RawSwimEvent] = []
    public private(set) var bestPacePer100: TimeInterval?

    private var openSet = OpenSet()
    private var endedSet: EndedSet?

    public init(
        pool: PoolConfiguration = .defaultPool,
        countdownMatchWindowBeforeAppleStart: TimeInterval = 30.0,
        lastLapMatchWindow: TimeInterval = 8.0,
        lastLapWaitSeconds: TimeInterval = 20.0,
        setEndBeforePressWithoutTouch: TimeInterval = 1.0
    ) {
        self.pool = pool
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

    public var totalLaps: Int {
        completedSets.reduce(0) { $0 + $1.lapCount } + (endedSet?.swim.laps.count ?? 0) + openSet.laps.count
    }

    public var totalDistance: Int {
        totalLaps * pool.length
    }

    public static func snapToNearest15Seconds(_ elapsed: TimeInterval) -> TimeInterval {
        let snapped = (elapsed / 15.0).rounded() * 15.0
        return max(0, snapped)
    }

    public mutating func startSet(at countdownGo: TimeInterval) {
        rawEvents.append(
            RawSwimEvent(
                kind: .marker,
                startElapsed: countdownGo,
                endElapsed: countdownGo,
                recordedAtElapsed: countdownGo,
                metadataSummary: ["intent": "setStartCountdownGo"]
            )
        )
        guard mode == .resting else { return }
        openSet.countdownGo = countdownGo
        mode = .swimming
    }

    @discardableResult
    public mutating func endSet(
        pressedAt pressElapsed: TimeInterval,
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
        guard mode == .swimming else { return nil }

        let previousSetResult = finishEndedSet()
        endedSet = EndedSet(swim: openSet, press: SetEndPress(elapsed: pressElapsed, wallTouch: wallTouch))
        openSet = OpenSet()
        mode = .resting
        if previousSetResult == nil, endedSetHasLastLap {
            return finishEndedSet()
        }
        updateEstimate()
        return previousSetResult
    }

    @discardableResult
    public mutating func advanceClock(to elapsed: TimeInterval) -> SetFinalizationResult? {
        guard let endedSet else { return nil }
        let waitIsOver = elapsed - provisionalEnd(of: endedSet.press) >= lastLapWaitSeconds
        guard endedSetHasLastLap || waitIsOver else { return nil }
        return finishEndedSet()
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

    public mutating func finishOpenSet(at elapsed: TimeInterval) -> SetFinalizationResult? {
        if endedSet != nil {
            return finishEndedSet()
        }
        guard !openSet.laps.isEmpty else { return nil }
        let startGuess = openSet.countdownGo ?? openSet.laps.first?.startElapsed ?? max(0, elapsed - 30.0)
        let workoutEnd = RawSwimEvent(
            kind: .segment,
            startElapsed: min(startGuess, elapsed),
            endElapsed: elapsed,
            recordedAtElapsed: elapsed,
            strokeStyle: openSet.laps.last?.strokeStyle ?? .freestyle,
            metadataSummary: ["source": "workoutEndFlush"]
        )
        let swim = openSet
        openSet = OpenSet()
        mode = .resting
        return addSet(buildSet(swim, press: nil, appleSegment: workoutEnd, countsUnreportedLastLap: false))
    }

    private mutating func handleLap(_ lap: RawSwimEvent) -> SetFinalizationResult? {
        if var ended = endedSet, lap.endElapsed <= provisionalEnd(of: ended.press) + lastLapMatchWindow {
            ended.swim.laps.append(lap)
            endedSet = ended
            if endedSetHasLastLap {
                return finishEndedSet()
            }
            updateEstimate()
            return nil
        }

        let endedSetResult = finishEndedSet()
        openSet.laps.append(lap)
        mode = .swimming
        return endedSetResult
    }

    private mutating func handleAppleSetEnd(_ segment: RawSwimEvent) -> SetFinalizationResult? {
        let isAlreadyFinished = completedSets.contains {
            segment.endElapsed > $0.adjustedStartElapsed && segment.startElapsed < $0.adjustedEndElapsed
        }
        guard !isAlreadyFinished else { return nil }
        if endedSet != nil {
            return finishEndedSet(appleSegment: segment)
        }
        let lapCutoff = segment.endElapsed + 1.0
        let laps = openSet.laps.filter { $0.endElapsed <= lapCutoff }
        guard !laps.isEmpty else { return nil }

        let swim = OpenSet(countdownGo: openSet.countdownGo, laps: laps)
        openSet = OpenSet(laps: openSet.laps.filter { $0.endElapsed > lapCutoff })
        mode = openSet.laps.isEmpty ? .resting : .swimming
        return addSet(buildSet(swim, press: nil, appleSegment: segment, countsUnreportedLastLap: false))
    }

    private var endedSetHasLastLap: Bool {
        endedSet.map(hasLastLap) ?? false
    }

    private func provisionalEnd(of press: SetEndPress) -> TimeInterval {
        press.wallTouch?.elapsed ?? press.elapsed - setEndBeforePressWithoutTouch
    }

    private mutating func finishEndedSet(appleSegment: RawSwimEvent? = nil) -> SetFinalizationResult? {
        guard let ended = endedSet else { return nil }
        endedSet = nil
        estimatedSet = nil

        let countsUnreportedLastLap = appleSegment == nil && !hasLastLap(ended) && ended.press.wallTouch != nil
        guard countsUnreportedLastLap || !ended.swim.laps.isEmpty else { return nil }
        return addSet(
            buildSet(
                ended.swim,
                id: ended.id,
                press: ended.press,
                appleSegment: appleSegment,
                countsUnreportedLastLap: countsUnreportedLastLap
            )
        )
    }

    private func hasLastLap(_ ended: EndedSet) -> Bool {
        let end = provisionalEnd(of: ended.press)
        return ended.swim.laps.contains { $0.endElapsed >= end - lastLapMatchWindow }
    }

    private mutating func updateEstimate() {
        estimatedSet = endedSet.map {
            buildSet($0.swim, id: $0.id, press: $0.press, appleSegment: nil, countsUnreportedLastLap: true).set
        }
    }

    private mutating func addSet(_ built: (set: CompletedSwimSet, laps: [RawSwimEvent])) -> SetFinalizationResult {
        completedSets.append(built.set)
        bestPacePer100 = completedSets.compactMap(\.pacePer100).min()
        return SetFinalizationResult(
            completedSet: built.set,
            adjustedIntervals: buildAdjustedIntervals(completedSet: built.set, rawLaps: built.laps)
        )
    }

    private func setEnd(
        for press: SetEndPress,
        lastLapEnd: TimeInterval?
    ) -> (elapsed: TimeInterval, resolution: SetEndResolution) {
        if let wallTouch = press.wallTouch {
            return (wallTouch.elapsed, .sideButtonMatchedTap)
        }
        let beforePress = press.elapsed - setEndBeforePressWithoutTouch
        if let lastLapEnd, lastLapEnd < beforePress {
            return (lastLapEnd, .appleLastLap)
        }
        return (beforePress, .sideButtonFallback)
    }

    private func buildSet(
        _ swim: OpenSet,
        id: UUID = UUID(),
        press: SetEndPress?,
        appleSegment: RawSwimEvent?,
        countsUnreportedLastLap: Bool
    ) -> (set: CompletedSwimSet, laps: [RawSwimEvent]) {
        let laps = swim.laps
        let lapCount = countsUnreportedLastLap ? laps.count + 1 : laps.count
        let lastLapEnd = countsUnreportedLastLap ? nil : laps.last?.endElapsed ?? appleSegment?.endElapsed
        let pressEnd = press.map { setEnd(for: $0, lastLapEnd: lastLapEnd) }

        let firstLapStart = laps.first.flatMap { $0.duration > 0 ? $0.startElapsed : nil }
        let appleStart = firstLapStart ?? appleSegment?.startElapsed ?? laps.first?.startElapsed ?? pressEnd?.elapsed ?? 0
        let appleEnd = max(appleSegment?.endElapsed ?? laps.last?.endElapsed ?? pressEnd?.elapsed ?? appleStart, appleStart)
        let previousSetEnd = completedSets.last?.adjustedEndElapsed ?? 0

        var adjustedStart: TimeInterval
        let startResolution: SetStartResolution
        if let countdownGo = swim.countdownGo,
           isCountdownGo(countdownGo, forAppleStart: appleStart, after: previousSetEnd)
        {
            adjustedStart = countdownGo
            startResolution = .countdown
        } else {
            startResolution = .appleSnapped15s
            adjustedStart = Self.snapToNearest15Seconds(appleStart)
            if adjustedStart < previousSetEnd {
                adjustedStart = max(previousSetEnd, appleStart)
            }
        }

        let rawAdjustedEnd = pressEnd?.elapsed ?? appleEnd
        let adjustedEnd: TimeInterval
        if rawAdjustedEnd > adjustedStart {
            adjustedEnd = rawAdjustedEnd
        } else {
            adjustedStart = min(appleStart, rawAdjustedEnd)
            adjustedEnd = max(appleEnd, adjustedStart)
        }

        let set = CompletedSwimSet(
            id: id,
            setNumber: completedSets.count + 1,
            lapCount: lapCount,
            distance: lapCount * pool.length,
            poolUnit: pool.unit,
            appleStartElapsed: appleStart,
            appleEndElapsed: appleEnd,
            adjustedStartElapsed: adjustedStart,
            adjustedEndElapsed: adjustedEnd,
            startResolution: startResolution,
            explicitEndSignalElapsed: press?.elapsed,
            wallTapElapsed: press?.wallTouch?.elapsed,
            wallTouchPeakAcceleration: press?.wallTouch?.peakAcceleration,
            endResolution: pressEnd?.resolution ?? .appleFallback,
            usedFallbackEndTime: press?.wallTouch == nil,
            strokeStyle: dominantStroke(laps: laps, fallback: appleSegment?.strokeStyle ?? .freestyle)
        )
        return (set, laps)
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
