import SwiftData
import SwiftUI

struct RecordSheet: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var editingMeasurement: CachedMeasurement?
    private let allowsDateSelection: Bool
    private let entryUnit: String
    @State private var recordedOn: Date
    @State private var weight: String
    @State private var waist: String
    @State private var note: String
    @State private var errorMessage: String?
    @State private var isSaving = false
    @State private var hasLoadedDate: Bool

    init(measurement: CachedMeasurement? = nil, initialDate: Date = .now) {
        _editingMeasurement = State(initialValue: measurement)
        allowsDateSelection = measurement == nil
        _hasLoadedDate = State(initialValue: measurement != nil)
        entryUnit = WeightUnit.current
        let day = Calendar.current.startOfDay(for: measurement?.recordedOn ?? initialDate)
        _recordedOn = State(initialValue: day)
        _weight = State(initialValue: measurement.map { WeightUnit.inputText($0.weightG) } ?? "")
        _waist = State(initialValue: measurement?.waistMM.map { (Double($0) / 10).formatted(.number.precision(.fractionLength(1))) } ?? "")
        _note = State(initialValue: measurement?.note ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if allowsDateSelection {
                        DatePicker("日期", selection: $recordedOn, in: ...Date(), displayedComponents: .date)
                    } else {
                        LabeledContent("日期") {
                            Text(recordedOn, format: .dateTime.year().month().day())
                        }
                    }
                }
                Section {
                    LabeledContent("体重（\(entryUnit == "jin" ? "斤" : "kg")）") {
                        TextField("体重", text: $weight)
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                            .accessibilityIdentifier("record-weight")
                    }
                    LabeledContent("腰围（cm）") {
                        TextField("可选", text: $waist)
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                            .accessibilityIdentifier("record-waist")
                    }
                } header: { Text("测量数据") } footer: { Text("同一天再次保存会更新当天记录。") }
                Section("备注") {
                    TextField("添加备注（可选）", text: $note, axis: .vertical)
                        .lineLimit(2...5).accessibilityIdentifier("record-note")
                }
                if let grams = WeightUnit.grams(from: weight, unit: entryUnit), (10_000...500_000).contains(grams) {
                    Section {
                        BodyMetricsView(weightG: grams, waistMM: previewWaist)
                    } header: { Text("身体指标") } footer: { Text("按当前身高计算，仅供记录参考。") }
                }
                if let errorMessage {
                    Section { Label(errorMessage, systemImage: "exclamationmark.circle").foregroundStyle(.red) }
                }
                if !hasLoadedDate {
                    Section { Button("重新读取当天记录") { loadSelectedDate() } }
                }
            }
            .disabled(isSaving)
            .measureTrailNavigationTitle(editingMeasurement == nil ? "记录" : "编辑记录")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(isSaving ? "保存中" : "保存") { Task { await save() } }.disabled(weight.isEmpty || !hasLoadedDate || isSaving || SyncCoordinator.shared.isSynchronizing) }
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.disabled(isSaving) }
            }
            .onAppear { if allowsDateSelection && !hasLoadedDate { loadSelectedDate() } }
            .onChange(of: recordedOn) { _, _ in if allowsDateSelection { loadSelectedDate() } }
        }
        .interactiveDismissDisabled(isSaving)
    }

    private func loadSelectedDate() {
        hasLoadedDate = false
        do {
            let measurement = try cachedRecord(on: recordedOn)
            editingMeasurement = measurement
            weight = measurement.map { ProfileInput.displayWeight($0.weightG, unit: entryUnit) } ?? ""
            waist = measurement?.waistMM.map { (Double($0) / 10).formatted(.number.precision(.fractionLength(1))) } ?? ""
            note = measurement?.note ?? ""
            errorMessage = nil
            hasLoadedDate = true
        } catch { errorMessage = error.localizedDescription }
    }

    private func cachedRecord(on date: Date) throws -> CachedMeasurement? {
        let day = Calendar.current.startOfDay(for: date)
        let nextDay = Calendar.current.date(byAdding: .day, value: 1, to: day)!
        let descriptor = FetchDescriptor<CachedMeasurement>(predicate: #Predicate { $0.recordedOn >= day && $0.recordedOn < nextDay })
        return MeasurementSelection.record(on: date, in: try modelContext.fetch(descriptor))
    }

    private var previewWaist: Int? {
        guard let value = DecimalInput.parse(waist), value > 0, value <= 300 else { return nil }
        return NSDecimalNumber(decimal: value * 10).intValue
    }

    private func save() async {
        guard !isSaving, hasLoadedDate, !SyncCoordinator.shared.isSynchronizing else { return }
        guard TokenStore().hasSession else { appModel.expireSession(); return }
        isSaving = true
        defer { isSaving = false }
        do {
            let input = try MeasurementInput.make(weightText: weight, waistText: waist, note: note, unit: entryUnit)
            if let session = TokenStore().session() {
                do { _ = try await APIClient().profile(accessToken: session.accessToken) }
                catch is URLError {
                    // 网络不可用时保留离线记录；认证失败由 API 层切回登录页。
                    guard !Task.isCancelled else { return }
                }
            }
            guard TokenStore().hasSession, !Task.isCancelled else { return }
            guard !SyncCoordinator.shared.isSynchronizing else {
                errorMessage = "正在同步记录，请稍后再次保存。"
                return
            }
            let day = Calendar.current.startOfDay(for: recordedOn)
            let existing = try cachedRecord(on: day)
            let measurement = editingMeasurement ?? existing ?? CachedMeasurement(recordedOn: day, weightG: input.weightG, waistMM: input.waistMM, note: input.note)
            guard measurement.syncState != "conflict" else {
                errorMessage = "请先在历史记录中处理当天的同步冲突，再编辑记录。"
                return
            }
            measurement.weightG = input.weightG
            measurement.waistMM = input.waistMM
            measurement.note = input.note
            measurement.source = "manual"
            measurement.healthKitUUID = nil
            measurement.updatedAt = .now
            measurement.syncState = "pending"
            measurement.isDeleted = false
            if editingMeasurement == nil && existing == nil { modelContext.insert(measurement) }
            let measurementID = measurement.id
            let pending = FetchDescriptor<PendingMutation>(predicate: #Predicate { $0.measurementID == measurementID })
            for mutation in try modelContext.fetch(pending) { modelContext.delete(mutation) }
            modelContext.insert(PendingMutation(operation: "upsertMeasurement", measurementID: measurement.id, recordedOn: day, expectedVersion: measurement.version))
            try modelContext.save()
            Task { await HealthKitService.shared.writeManualMeasurement(measurement) }
            Task { await SyncCoordinator.shared.synchronize(context: modelContext) }
            dismiss()
        } catch {
            modelContext.rollback()
            errorMessage = error.localizedDescription
        }
    }
}
