import SwiftUI

extension ProgressEntry: Identifiable {}

struct NoteEditor: View {
    @EnvironmentObject private var store: GardenStore
    @Environment(\.dismiss) private var dismiss
    @State private var entry: ProgressEntry
    @State private var text: String
    @State private var issue: String?
    @FocusState private var focused: Bool

    init(entry: ProgressEntry) {
        _entry = State(initialValue: entry)
        _text = State(initialValue: entry.original?.note ?? "")
    }

    private var habit: Habit? { store.habits.first { $0.id == entry.id } }

    private var length: Int { text.trimmingCharacters(in: .whitespacesAndNewlines).count }
    private var tooLong: Bool { length > DayLog.noteLimit }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(verbatim: habit?.name ?? "").font(.title3.bold())
                    TextField(L("写一句（最多 200 字）"), text: $text, axis: .vertical)
                        .lineLimit(3...8)
                        .focused($focused)
                        .padding(14)
                        .gardenSurface(radius: 14)
                        .accessibilityIdentifier("note.text")
                    Text(verbatim: "\(length)/\(DayLog.noteLimit)")
                        .font(.caption.monospacedDigit()).foregroundStyle(tooLong ? .red : Palette.muted)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    if let habit, habit.logs[entry.key]?.note != entry.original?.note {
                        Button(L("重新加载")) {
                            entry = ProgressEntry(habit, key: entry.key)
                            text = entry.original?.note ?? ""
                        }
                    }
                }
                .padding(22)
            }
            .gardenBackground()
            .navigationTitle(L("备注"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("取消")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("保存")) { if store.setNote(text, for: entry, issue: $issue) { dismiss() } }
                        .disabled(tooLong)
                }
            }
        }
        .onAppear { focused = true }
        .writeAlert($issue)
        .tint(habit?.color ?? store.accent)
        .presentationDetents([.medium, .large])
    }
}
