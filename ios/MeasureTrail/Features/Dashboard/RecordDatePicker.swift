import SwiftUI

struct RecordDatePicker: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var selectedDate: Date
    let previousDate: Date?
    let nextDate: Date?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("查看日期", selection: Binding(get: { selectedDate }, set: select), in: ...Date.now, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .labelsHidden()
                }
                Section {
                    Button("回到今天", systemImage: "calendar") { select(.now) }
                        .disabled(Calendar.current.isDateInToday(selectedDate))
                    Button("上一条记录", systemImage: "chevron.backward") { if let previousDate { select(previousDate) } }
                        .disabled(previousDate == nil)
                    Button("下一条记录", systemImage: "chevron.forward") { if let nextDate { select(nextDate) } }
                        .disabled(nextDate == nil)
                }
            }
            .measureTrailNavigationTitle("查看记录")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
        }
        .presentationDetents([.large])
    }

    private func select(_ date: Date) {
        selectedDate = date
        dismiss()
    }
}
