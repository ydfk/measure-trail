import SwiftData
import SwiftUI

struct HistoryView: View {
    @Environment(AppModel.self) private var appModel
    @AppStorage("preferredWeightUnit") private var preferredUnit = WeightUnit.defaultUnit
    @Environment(\.modelContext) private var modelContext
    @State private var pager = HistoryPager()
    @State private var dateFilter = HistoryDateFilter.all
    @State private var revision = 0
    @State private var destination: HistoryDestination?
    @State private var selectedFilter = HistoryFilter.all
    @State private var searchText = ""
    @State private var isSearching = false
    @State private var errorMessage: String?

    private var criteria: HistoryCriteria {
        HistoryCriteria(dates: dateFilter, content: selectedFilter, search: searchText, unit: preferredUnit)
    }

    var body: some View {
        NavigationStack {
            Group {
                if pager.isLoading && pager.measurements.isEmpty {
                    ProgressView("正在读取历史记录…")
                } else if let message = pager.errorMessage {
                    ContentUnavailableView {
                        Label("历史记录读取失败", systemImage: "exclamationmark.triangle")
                    } description: { Text(message) } actions: {
                        Button("重试") { revision += 1 }
                    }
                } else if pager.totalCount == 0 {
                    ContentUnavailableView("还没有历史记录", systemImage: "list.bullet.rectangle", description: Text("每次记录都会在这里沉淀为清晰的时间线。"))
                } else if pager.measurements.isEmpty {
                    ContentUnavailableView {
                        Label("没有符合条件的记录", systemImage: "line.3.horizontal.decrease.circle")
                    } description: {
                        Text("可以更换筛选条件或清除搜索内容。")
                    } actions: {
                        Button("清除筛选") {
                            selectedFilter = .all
                            dateFilter = .all
                            searchText = ""
                        }
                    }
                } else {
                    List {
                        if dateFilter != .all {
                            Button { destination = .dates } label: {
                                Label(dateFilter.title, systemImage: "calendar")
                                    .font(.subheadline)
                            }
                            .accessibilityIdentifier("history-active-dates")
                        }
                        ForEach(pager.measurements) { measurement in
                            Button { open(measurement) } label: {
                                MeasurementRow(measurement: measurement)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("history-record-\(MeasurementDate.string(measurement.recordedOn))")
                            .accessibilityHint(measurement.syncState == "conflict" ? "处理这条记录的同步冲突" : "直接编辑这条记录")
                            .deleteDisabled(SyncCoordinator.shared.isSynchronizing)
                            .onAppear { loadNextPageIfNeeded(appearing: measurement) }
                        }
                        .onDelete(perform: delete)
                        if pager.hasMore {
                            HStack(spacing: 10) {
                                ProgressView()
                                Text("正在加载更多记录…")
                            }
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .listRowSeparator(.hidden)
                            .accessibilityLabel("继续滑动可加载更多历史记录")
                            .task { await pager.loadMore(context: modelContext) }
                        } else if pager.measurements.count > HistoryPagination.pageSize {
                            Text("已显示全部 \(pager.measurements.count) 条记录")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .listRowSeparator(.hidden)
                        }
                    }
                    .id(criteria)
                }
            }
            .listStyle(.insetGrouped)
            .measureTrailNavigationTitle("历史")
            .modifier(HistorySearch(text: $searchText, isPresented: $isSearching))
            .onChange(of: isSearching) { _, active in if !active { searchText = "" } }
            .task(id: HistoryRequest(criteria: criteria, revision: revision)) {
                await pager.reload(context: modelContext, criteria: criteria)
            }
            .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave, object: modelContext)) { _ in
                revision += 1
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button("搜索记录", systemImage: "magnifyingglass") { isSearching = true }
                        Button("日期范围", systemImage: "calendar") { destination = .dates }
                        if dateFilter != .all {
                            Button("清除日期筛选", systemImage: "xmark.circle") { dateFilter = .all }
                        }
                        Picker("筛选记录", selection: $selectedFilter) {
                            ForEach(HistoryFilter.allCases) { filter in
                                Label(filter.title, systemImage: filter.symbol).tag(filter)
                            }
                        }
                    } label: {
                        Image(systemName: selectedFilter == .all && dateFilter == .all ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
                    }
                    .accessibilityLabel("筛选与搜索")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { destination = .record(RecordingDestination(date: .now)) } label: { Label("补记", systemImage: "plus") }
                        .labelStyle(.iconOnly)
                }
            }
            .sheet(item: $destination) { destination in
                switch destination {
                case .dates:
                    HistoryDateFilterSheet(selection: dateFilter, oldestDate: pager.oldestDate, newestDate: pager.newestDate) { dateFilter = $0 }
                case .record(let recording):
                    RecordSheet(measurement: recording.measurement, initialDate: recording.date)
                case .conflict(let measurement, let conflict):
                    ConflictResolutionSheet(measurement: measurement, conflict: conflict)
                }
            }
            .refreshable {
                await SyncCoordinator.shared.synchronize(context: modelContext)
                revision += 1
            }
            .alert("操作未完成", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("好") { errorMessage = nil }
            } message: { Text(errorMessage ?? "") }
        }
    }

    private func open(_ measurement: CachedMeasurement) {
        do {
            let measurementID = measurement.id
            let descriptor = FetchDescriptor<SyncConflict>(predicate: #Predicate { $0.measurementID == measurementID })
            if let conflict = try modelContext.fetch(descriptor).first {
                destination = .conflict(measurement, conflict)
            } else {
                destination = .record(RecordingDestination(date: measurement.recordedOn, measurement: measurement))
            }
        } catch { errorMessage = error.localizedDescription }
    }

    private func delete(at offsets: IndexSet) {
        guard !SyncCoordinator.shared.isSynchronizing else { return }
        guard TokenStore().hasSession else { appModel.expireSession(); return }
        guard !offsets.contains(where: { pager.measurements[$0].syncState == "conflict" }) else {
            errorMessage = "请先处理记录的同步冲突，再删除。"
            return
        }
        do {
            for index in offsets {
                let measurement = pager.measurements[index]
                let measurementID = measurement.id
                let descriptor = FetchDescriptor<PendingMutation>(predicate: #Predicate { $0.measurementID == measurementID })
                for mutation in try modelContext.fetch(descriptor) { modelContext.delete(mutation) }
                if measurement.serverID == nil {
                    modelContext.delete(measurement)
                } else {
                    measurement.isDeleted = true
                    measurement.syncState = "pendingDelete"
                    modelContext.insert(PendingMutation(operation: "deleteMeasurement", measurementID: measurement.id, recordedOn: measurement.recordedOn, expectedVersion: measurement.version))
                }
            }
            try modelContext.save()
            Task { await SyncCoordinator.shared.synchronize(context: modelContext) }
        } catch {
            modelContext.rollback()
            errorMessage = error.localizedDescription
        }
    }

    private func loadNextPageIfNeeded(appearing measurement: CachedMeasurement) {
        guard pager.measurements.suffix(3).contains(where: { $0.id == measurement.id }) else { return }
        Task { await pager.loadMore(context: modelContext) }
    }
}

private struct HistoryRequest: Equatable {
    let criteria: HistoryCriteria
    let revision: Int
}

private struct HistorySearch: ViewModifier {
    @Binding var text: String
    @Binding var isPresented: Bool

    func body(content: Content) -> some View {
        if isPresented {
            content.searchable(text: $text, isPresented: $isPresented, prompt: "搜索备注、日期或数值")
        } else {
            content
        }
    }
}

private struct MeasurementRow: View {
    let measurement: CachedMeasurement
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(measurement.recordedOn, format: .dateTime.year().month().day()).font(.body)
                Spacer()
                Text(WeightUnit.display(measurement.weightG)).monospacedDigit().font(.body.weight(.semibold))
            }
            if !metadata.isEmpty {
                Text(metadata).font(.subheadline).foregroundStyle(.secondary)
            }
            if !measurement.note.isEmpty {
                Text(measurement.note).font(.subheadline).foregroundStyle(.primary).lineLimit(1)
            }
            if let syncDescription {
                Text(syncDescription)
                    .font(.caption)
                    .foregroundStyle(measurement.syncState == "conflict" ? .orange : .secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var metadata: String {
        var values: [String] = []
        if let waist = measurement.waistMM {
            values.append("腰围 \((Double(waist) / 10).formatted(.number.precision(.fractionLength(1)))) cm")
        }
        if let bmi = BodyMetrics.bmi(weightG: measurement.weightG, heightMM: ProfileStore.shared.profile?.heightMM) {
            values.append("BMI \(bmi.formatted(.number.precision(.fractionLength(1))))")
        }
        return values.joined(separator: " · ")
    }

    private var syncDescription: String? {
        switch measurement.syncState {
        case "synced": nil
        case "conflict": "需要处理同步冲突"
        default: "等待上传到量迹账户"
        }
    }
}

private enum HistoryDestination: Identifiable {
    case record(RecordingDestination)
    case dates
    case conflict(CachedMeasurement, SyncConflict)

    var id: String {
        switch self {
        case .dates: "dates"
        case .record(let recording): recording.id.uuidString
        case .conflict(let measurement, _): measurement.id.uuidString
        }
    }
}

private struct ConflictResolutionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    let measurement: CachedMeasurement
    let conflict: SyncConflict
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                Section("本机修改") { measurementSummary(weightG: measurement.weightG, waistMM: measurement.waistMM, note: measurement.note, deleted: measurement.isDeleted) }
                Section("云端版本") { measurementSummary(weightG: conflict.remoteWeightG, waistMM: conflict.remoteWaistMM, note: conflict.remoteNote, deleted: conflict.remoteDeletedAt != nil) }
                Section {
                    Button("采用云端版本") { acceptRemote() }
                    Button("保留本机修改", role: .destructive) { keepLocal() }
                } footer: {
                    Text("保留本机修改会以云端的最新版本为基准重新同步，不会无提示覆盖其他设备的数据。")
                }
            }
            .measureTrailNavigationTitle("处理同步冲突")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("稍后处理") { dismiss() } } }
        }
        .alert("冲突处理未完成", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("好") { errorMessage = nil }
        } message: { Text(errorMessage ?? "") }
    }

    @ViewBuilder
    private func measurementSummary(weightG: Int, waistMM: Int?, note: String, deleted: Bool) -> some View {
        if deleted {
            Text("此版本已删除")
        } else {
            Text(WeightUnit.display(weightG))
            if let waistMM { Text("腰围 \(Double(waistMM) / 10, format: .number.precision(.fractionLength(1))) cm") }
            if !note.isEmpty { Text(note) }
        }
    }

    private func acceptRemote() {
        do {
            try removePendingMutations()
            switch SyncConflictResolution.actionForAcceptingRemote(remoteWasDeleted: conflict.remoteDeletedAt != nil) {
            case .removeLocalMeasurement:
                modelContext.delete(measurement)
            case .applyRemoteMeasurement:
                measurement.weightG = conflict.remoteWeightG
                measurement.waistMM = conflict.remoteWaistMM
                measurement.note = conflict.remoteNote
                measurement.version = conflict.remoteVersion
                measurement.isDeleted = false
                measurement.syncState = "synced"
            default:
                assertionFailure("采用云端版本的冲突决策无效。")
                return
            }
            modelContext.delete(conflict)
            try modelContext.save()
            dismiss()
        } catch {
            modelContext.rollback()
            errorMessage = error.localizedDescription
        }
    }

    private func keepLocal() {
        do {
            try removePendingMutations()
            switch SyncConflictResolution.actionForKeepingLocal(operation: conflict.operation, remoteWasDeleted: conflict.remoteDeletedAt != nil, remoteVersion: conflict.remoteVersion) {
            case .removeLocalMeasurement:
                modelContext.delete(measurement)
            case let .queueDelete(expectedVersion):
                measurement.version = expectedVersion
                measurement.isDeleted = true
                measurement.syncState = "pendingDelete"
                modelContext.insert(PendingMutation(operation: "deleteMeasurement", measurementID: measurement.id, recordedOn: measurement.recordedOn, expectedVersion: expectedVersion))
            case let .queueUpsert(expectedVersion):
                if let expectedVersion {
                    measurement.version = expectedVersion
                } else {
                    measurement.serverID = nil
                    measurement.version = 0
                }
                measurement.isDeleted = false
                measurement.syncState = "pending"
                modelContext.insert(PendingMutation(operation: "upsertMeasurement", measurementID: measurement.id, recordedOn: measurement.recordedOn, expectedVersion: expectedVersion ?? 0))
            default:
                assertionFailure("保留本机修改的冲突决策无效。")
                return
            }
            modelContext.delete(conflict)
            try modelContext.save()
            Task { await SyncCoordinator.shared.synchronize(context: modelContext) }
            dismiss()
        } catch {
            modelContext.rollback()
            errorMessage = error.localizedDescription
        }
    }

    private func removePendingMutations() throws {
        let measurementID = measurement.id
        let descriptor = FetchDescriptor<PendingMutation>(predicate: #Predicate { $0.measurementID == measurementID })
        for item in try modelContext.fetch(descriptor) { modelContext.delete(item) }
    }
}
