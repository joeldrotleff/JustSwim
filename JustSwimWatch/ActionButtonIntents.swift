import AppIntents

enum SwimWorkoutStyle: String, AppEnum {
    case poolSwim

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Workout"
    static let caseDisplayRepresentations: [SwimWorkoutStyle: DisplayRepresentation] = [
        .poolSwim: "Pool Swim",
    ]
}

struct StartPoolSwimIntent: StartWorkoutIntent {
    static let title: LocalizedStringResource = "Start Pool Swim"
    static let openAppWhenRun = true

    static var suggestedWorkouts: [StartPoolSwimIntent] {
        [StartPoolSwimIntent()]
    }

    @Parameter(title: "Workout")
    var workoutStyle: SwimWorkoutStyle

    @Dependency private var store: WorkoutStore

    init() {
        workoutStyle = .poolSwim
    }

    var displayRepresentation: DisplayRepresentation {
        "Pool Swim"
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        store.startWorkout()
        return .result()
    }
}
