import SwiftData
import SwiftUI

struct DashboardView: View {
    @Environment(\.modelContext) private var modelContext
    @AppStorage("preferredWeightUnit") private var preferredUnit = WeightUnit.defaultUnit
    @Query(sort: \CachedMeasurement.recordedOn) private var measurements: [CachedMeasurement]
    @State private var selectedDate = Date.now
    @State private var destination: DashboardDestination?

    private var selectedRecord: CachedMeasurement? { MeasurementSelection.record(on: selectedDate, in: measurements) }
    private var selectedHistory: [CachedMeasurement] { MeasurementSelection.records(through: selectedDate, in: measurements) }
    private var isToday: Bool { Calendar.current.isDateInToday(selectedDate) }
    private var previousDate: Date? { MeasurementSelection.adjacentDate(to: selectedDate, in: measurements, forward: false) }
    private var nextDate: Date? {
        MeasurementSelection.adjacentDate(to: selectedDate, in: measurements, forward: true).flatMap { $0 <= .now ? $0 : nil }
    }
    private var monthStart: Date { Calendar.current.date(byAdding: .day, value: -29, to: Calendar.current.startOfDay(for: selectedDate)) ?? selectedDate }
    private var monthFirst: CachedMeasurement? { selectedHistory.first { $0.recordedOn >= monthStart } }
    private var actionTitle: String {
        if isToday { return selectedRecord == nil ? "记录今天" : "更新今天" }
        return selectedRecord == nil ? "补记这天" : "修改这天的记录"
    }

    var body: some View {
        NavigationStack {
            List {
                if let record = selectedRecord {
                    Section { recordSummary(record) }
                    Section {
                        LabeledContent("较上次", value: change(from: selectedHistory.dropLast().last, to: record))
                        LabeledContent("近 30 天", value: change(from: monthFirst, to: record))
                    }
                    DashboardSummary(measurements: selectedHistory, referenceDate: selectedDate)
                } else {
                    Section {
                        ContentUnavailableView {
                            Label(isToday ? "今天还没有记录" : "这一天还没有记录", systemImage: "calendar.badge.plus")
                        } description: {
                            Text("轻点右上角添加记录，或轻点顶部日期查看其他记录。")
                        } actions: {
                            if let latest = measurements.last(where: { !$0.isDeleted && $0.recordedOn <= .now }) {
                                Button("查看最近一条记录") { selectedDate = latest.recordedOn }
                            }
                        }
                        .listRowBackground(Color.clear)
                    }
                }
                Section {
                    SyncStatusView()
                } footer: {
                    Text(DashboardCopy.recordCount(selectedHistory.count))
                }
            }
            .listStyle(.insetGrouped)
            .measureTrailNavigationTitle("概览")
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Button { destination = .dates } label: {
                        HStack(spacing: 4) {
                            Text(isToday ? "今天" : selectedDate.formatted(.dateTime.month().day()))
                                .font(.headline)
                            Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(.primary)
                        .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("查看日期")
                    .accessibilityValue(selectedDate.formatted(date: .complete, time: .omitted))
                    .accessibilityIdentifier("dashboard-date")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        destination = .record(RecordingDestination(date: selectedDate, measurement: selectedRecord))
                    } label: {
                        Label(actionTitle, systemImage: selectedRecord == nil ? "plus" : "square.and.pencil")
                    }
                    .labelStyle(.iconOnly)
                    .accessibilityIdentifier("dashboard-record")
                }
            }
            .refreshable {
                await SyncCoordinator.shared.synchronize(context: modelContext)
                await ProfileStore.shared.refresh()
            }
            .sheet(item: $destination) { destination in
                switch destination {
                case .record(let recording):
                    RecordSheet(measurement: recording.measurement, initialDate: recording.date)
                case .dates:
                    RecordDatePicker(selectedDate: $selectedDate, previousDate: previousDate, nextDate: nextDate)
                }
            }
        }
    }

    private func recordSummary(_ record: CachedMeasurement) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("体重").font(.subheadline).foregroundStyle(.secondary)
            Text(WeightUnit.display(record.weightG))
                .font(.largeTitle.weight(.semibold)).monospacedDigit()
                .accessibilityIdentifier("dashboard-weight")
            Text(record.recordedOn, format: .dateTime.year().month().day())
                .font(.subheadline).foregroundStyle(.secondary)
            if !record.note.isEmpty {
                Text(record.note)
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
                    .accessibilityIdentifier("dashboard-note")
            }
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func change(from first: CachedMeasurement?, to last: CachedMeasurement) -> String {
        guard let first, first.id != last.id else { return "—" }
        let delta = WeightUnit.value(fromGrams: last.weightG - first.weightG)
        return "\(delta >= 0 ? "+" : "")\(delta.formatted(.number.precision(.fractionLength(1)))) \(WeightUnit.label)"
    }
}

private enum DashboardDestination: Identifiable {
    case record(RecordingDestination)
    case dates

    var id: String {
        switch self {
        case .record(let recording): recording.id.uuidString
        case .dates: "dates"
        }
    }
}
