import SwiftUI

struct HistoryPanel: View {
    @Environment(LifeLoopStore.self) private var store
    var title: String
    var entries: [LogEntry]
    @State private var visibleCount = 8
    @State private var selected: LogEntry?
    @State private var deleting: LogEntry?

    var body: some View {
        Surface {
            VStack(alignment: .leading, spacing: 11) {
                SectionTitle(title: title)
                if entries.isEmpty {
                    EmptyMessage(icon: "clock", title: "No entries yet", detail: "Entries will appear here as you log them.")
                } else {
                    ForEach(entries.prefix(visibleCount)) { entry in
                        HStack(spacing: 10) {
                            Image(systemName: icon(entry)).foregroundStyle(Palette.accent).frame(width: 17)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(entry.label).font(.callout.weight(.medium)).foregroundStyle(Palette.ink)
                                Text(entry.date.formatted(.dateTime.month(.abbreviated).day().hour().minute()))
                                    .font(.caption).foregroundStyle(Palette.muted)
                                if !entry.note.isEmpty { Text(entry.note).font(.caption).foregroundStyle(Palette.muted) }
                            }
                            Spacer()
                            Text(amount(entry)).font(.callout.monospacedDigit()).foregroundStyle(Palette.ink)
                            Menu {
                                Button("Edit…") { selected = entry }
                                Button("Delete…", role: .destructive) { deleting = entry }
                            } label: {
                                Image(systemName: "ellipsis.circle").font(.system(size: 14))
                                    .foregroundStyle(Palette.muted).frame(width: 22)
                            }
                            .menuStyle(.borderlessButton)
                            .menuIndicator(.hidden)
                            .fixedSize()
                            .accessibilityLabel("Actions for \(entry.label)")
                        }
                        if entry.id != entries.prefix(visibleCount).last?.id { Divider() }
                    }
                    if entries.count > visibleCount {
                        Button("Show more") { visibleCount += 20 }.buttonStyle(ActionStyle(compact: true))
                    }
                }
            }
        }
        .sheet(item: $selected) { HistoryEditor(entry: $0) }
        .confirmationDialog("Delete this entry?", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        )) {
            Button("Delete entry", role: .destructive) {
                if let deleting { store.deleteEntry(deleting.id) }
                deleting = nil
            }
        }
    }

    private func icon(_ entry: LogEntry) -> String {
        switch entry.kind {
        case .activity: store.activity(entry.activityID ?? "")?.icon ?? "figure.walk"
        case .focus: "timer"
        case .learning: "book"
        case .fast: "hourglass"
        case .meal: "fork.knife"
        }
    }

    private func amount(_ entry: LogEntry) -> String {
        switch entry.kind {
        case .activity: Display.amount(entry.amount) + " " + (store.activity(entry.activityID ?? "")?.unit.rawValue ?? "")
        case .focus, .learning, .fast: Display.duration(entry.amount)
        case .meal: ""
        }
    }
}

struct HistoryEditor: View {
    @Environment(LifeLoopStore.self) private var store
    @State var entry: LogEntry

    var body: some View {
        EditorFrame(title: "Edit entry", disabled: entry.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || !entry.amount.isFinite || entry.amount <= 0, save: save) {
            Form {
                TextField("Title", text: $entry.label)
                DatePicker("Date", selection: $entry.date, in: ...Date.now)
                if entry.kind == .activity {
                    TextField("Amount (\(store.activity(entry.activityID ?? "")?.unit.rawValue ?? "units"))",
                              value: $entry.amount, format: .number)
                } else if entry.kind != .meal {
                    TextField("Duration (minutes)", value: Binding(get: { entry.amount / 60 }, set: { entry.amount = $0 * 60 }),
                              format: .number)
                }
                TextField("Note", text: $entry.note, axis: .vertical).lineLimit(2...4)
            }
            .padding(18)
        }
    }

    private func save() {
        if let previous = store.history.first(where: { $0.id == entry.id }), previous.start != nil,
           previous.date != entry.date || previous.amount != entry.amount {
            if previous.amount == entry.amount {
                let shift = entry.date.timeIntervalSince(previous.date)
                entry.start = previous.start?.addingTimeInterval(shift)
                entry.segments = previous.segments?.map { .init(start: $0.start.addingTimeInterval(shift), end: $0.end.addingTimeInterval(shift)) }
            } else if let seconds = entry.duration {
                entry.start = entry.date.addingTimeInterval(-seconds)
                entry.segments = nil
            }
        }
        store.saveEntry(entry)
    }
}

struct ActivityEntryEditor: View {
    @Environment(LifeLoopStore.self) private var store
    @State var activityID = "water"
    @State var amount = 250.0
    @State var date = Date()
    @State var note = ""

    var body: some View {
        EditorFrame(title: "Log activity", saveTitle: "Log", disabled: !amount.isFinite || amount <= 0) {
            if let type = store.activity(activityID), var entry = ActivityTracker.entry(type, amount: amount, date: date) {
                entry.note = note
                store.saveEntry(entry)
            }
        } content: {
            Form {
                Picker("Activity", selection: $activityID) {
                    ForEach(store.state.activities) { Text($0.name).tag($0.id) }
                }
                .onChange(of: activityID) { _, id in amount = store.activity(id)?.defaultAmount ?? 1 }
                TextField("Amount (\(store.activity(activityID)?.unit.rawValue ?? "units"))", value: $amount, format: .number)
                DatePicker("Date", selection: $date, in: ...Date.now)
                TextField("Note", text: $note, axis: .vertical).lineLimit(2...4)
            }
            .padding(18)
        }
    }
}
