import SwiftUI
import SwimCore

struct SetListView: View {
    @Environment(WorkoutStore.self) private var store
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            WorkoutPageHeader(duckSize: 34)

            if sets.isEmpty {
                Text("No sets yet")
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                columns(
                    Text("SET"),
                    Text(store.pool.unit.shortLabel.uppercased()),
                    Text("TIME"),
                    Text("/\(store.pool.unit.paceUnitLabel.uppercased())")
                )
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(.secondary)

                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(sets) { set in
                            row(for: set)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .defaultScrollAnchor(.top, for: .alignment)
                .defaultScrollAnchor(.bottom, for: .initialOffset)
                .defaultScrollAnchor(.bottom, for: .sizeChanges)
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.black)
        .opacity(isLuminanceReduced ? 0.65 : 1.0)
    }

    private var sets: [CompletedSwimSet] {
        store.engine.completedSets + [store.engine.estimatedSet].compactMap { $0 }
    }

    private func row(for set: CompletedSwimSet) -> some View {
        let isEstimate = set.id == store.engine.estimatedSet?.id
        let isBest = !isEstimate && set.pacePer100 != nil && set.pacePer100 == store.engine.bestPacePer100
        return columns(
            Text("\(set.setNumber)")
                .foregroundStyle(.secondary),
            Text("\(set.distance)"),
            Text(SwimFormatting.formatPreciseDuration(set.adjustedDuration))
                .foregroundStyle(set.endResolution == .sideButtonMatchedTap ? .white : SwimPalette.warningAmber),
            Text(SwimFormatting.formatPace(set.pacePer100))
                .foregroundStyle(isBest ? SwimPalette.workoutGreen : .white)
        )
        .font(.system(size: 17, weight: .semibold, design: .rounded))
        .monospacedDigit()
        .opacity(isEstimate ? 0.5 : 1)
    }

    private func columns(
        _ setNumber: some View,
        _ distance: some View,
        _ time: some View,
        _ pace: some View
    ) -> some View {
        HStack(spacing: 4) {
            setNumber.frame(width: 22, alignment: .leading)
            distance.frame(width: 38, alignment: .trailing)
            time.frame(maxWidth: .infinity, alignment: .trailing)
            pace.frame(width: 44, alignment: .trailing)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}
