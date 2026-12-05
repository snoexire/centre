import SwiftUI

// Pick which month Spending shows: a list with a checkmark.
struct MonthPickerView: View {
    @Binding var selection: Date
    let months: [Date]

    @Environment(\.dismiss)
    private var dismiss

    var body: some View {
        List(months, id: \.self) { month in
            Button {
                selection = month
                dismiss()
            } label: {
                HStack {
                    Text(month.formatted(.dateTime.month(.wide).year()))
                        .foregroundStyle(.primary)
                    Spacer()
                    if Calendar.current.isDate(month, equalTo: selection, toGranularity: .month) {
                        Image(systemName: "checkmark")
                            .fontWeight(.semibold)
                    }
                }
            }
            .accessibilityAddTraits(
                Calendar.current.isDate(month, equalTo: selection, toGranularity: .month) ? .isSelected : []
            )
        }
        .navigationTitle("Month")
        .navigationBarTitleDisplayMode(.inline)
    }
}
