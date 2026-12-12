import SwiftData
import SwiftUI

struct DashboardSummary: View {
    let measurements: [CachedMeasurement]
    let referenceDate: Date
    private var profile: APIClient.ProfileResponse? { ProfileStore.shared.profile }
    private var recent: [CachedMeasurement] {
        let start = Calendar.current.date(byAdding: .day, value: -6, to: Calendar.current.startOfDay(for: referenceDate)) ?? referenceDate
        return measurements.filter { $0.recordedOn >= start }
    }

    var body: some View {
        if let latest = measurements.last {
            Section {
                BodyMetricsView(weightG: latest.weightG, waistMM: latest.waistMM)
                if let waist = measurements.last(where: { $0.waistMM != nil }), let waistMM = waist.waistMM {
                    LabeledContent {
                        Text("\((Double(waistMM) / 10).formatted(.number.precision(.fractionLength(1)))) cm")
                            .monospacedDigit()
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("最近腰围")
                            if !Calendar.current.isDate(waist.recordedOn, inSameDayAs: referenceDate) {
                                Text(waist.recordedOn, format: .dateTime.month().day()).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } header: { Text("身体指标") } footer: { Text("按当前身高计算，仅供记录参考。") }

            Section("目标") {
                if let target = profile?.targetWeightG {
                    LabeledContent("目标体重", value: WeightUnit.display(target))
                    if latest.weightG == target {
                        LabeledContent("目标状态", value: "已达到目标")
                    } else {
                        LabeledContent(latest.weightG > target ? "高于目标" : "低于目标", value: WeightUnit.display(abs(latest.weightG - target)))
                    }
                    if let bmi = BodyMetrics.bmi(weightG: target, heightMM: profile?.heightMM) {
                        LabeledContent("目标 BMI", value: bmi.formatted(.number.precision(.fractionLength(1))))
                    }
                } else {
                    NavigationLink("设置目标体重") { ProfileSettingsView() }
                }
            }
            Section("记录摘要") {
                LabeledContent("近 7 天记录", value: "\(recent.count) 天")
                if !recent.isEmpty {
                    LabeledContent("近 7 天平均体重", value: WeightUnit.display(recent.reduce(0) { $0 + $1.weightG } / recent.count))
                }
                if let first = measurements.first, measurements.count > 1 {
                    let difference = latest.weightG - first.weightG
                    LabeledContent("较首次记录", value: "\(difference > 0 ? "+" : "")\(WeightUnit.display(difference))")
                }
            }
        }
        if let error = ProfileStore.shared.lastError {
            Section {
                Text("资料更新失败：\(error)").font(.footnote).foregroundStyle(.secondary)
                Button("重试读取资料") { Task { await ProfileStore.shared.refresh() } }
            }
        }
    }
}

struct BodyMetricsView: View {
    let weightG: Int
    let waistMM: Int?
    private var heightMM: Int? { ProfileStore.shared.profile?.heightMM }

    var body: some View {
        if let bmi = BodyMetrics.bmi(weightG: weightG, heightMM: heightMM) {
            LabeledContent("BMI", value: bmi.formatted(.number.precision(.fractionLength(1))))
            if let ratio = BodyMetrics.waistHeightRatio(waistMM: waistMM, heightMM: heightMM) {
                LabeledContent("腰高比", value: ratio.formatted(.number.precision(.fractionLength(2))))
            }
        } else {
            NavigationLink("完善身高以查看 BMI") { ProfileSettingsView() }
        }
    }
}

struct SyncStatusView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var pending: [PendingMutation]
    @Query private var conflicts: [SyncConflict]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if SyncCoordinator.shared.isSynchronizing {
                Label("正在同步记录", systemImage: "arrow.triangle.2.circlepath")
            } else if !conflicts.isEmpty {
                Label("\(conflicts.count) 条记录需要在历史中处理冲突", systemImage: "exclamationmark.triangle")
            } else if !pending.isEmpty {
                Label("\(pending.count) 条修改待上传", systemImage: "icloud.and.arrow.up")
            } else {
                Label("记录已同步", systemImage: "checkmark.icloud")
            }
            if let error = SyncCoordinator.shared.lastError {
                Text("同步未完成：\(error)")
                Button("重试同步") { Task { await SyncCoordinator.shared.synchronize(context: modelContext) } }
                    .disabled(SyncCoordinator.shared.isSynchronizing)
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
}
