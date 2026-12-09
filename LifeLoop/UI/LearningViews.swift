import SwiftUI

struct LearningPage: View {
    @Environment(LifeLoopStore.self) private var store
    @State private var editing: LearningSubject?
    @State private var logging = false

    var body: some View {
        PageHeader(title: "Learning", subtitle: "See how time spent practising adds up.") {
            Button { editing = LearningSubject(name: "", category: "") } label: {
                Label("New subject", systemImage: "plus")
            }
            .buttonStyle(ActionStyle())
            Button { logging = true } label: { Label("Log study", systemImage: "book") }
                .buttonStyle(ActionStyle(filled: true)).disabled(store.state.subjects.isEmpty)
        }
        HStack(spacing: 12) {
            goal(.day, label: "Today", minutes: store.preferences.learningDailyMinutes)
            goal(.week, label: "This week", minutes: store.preferences.learningWeeklyMinutes)
            goal(.month, label: "This month", minutes: store.preferences.learningMonthlyMinutes)
        }
        let analytics = store.analytics
        let activeDays = analytics.activeDays(where: LearningTracker.includes)
        let streaks = analytics.streaks(from: activeDays, now: .now)
        Surface {
            HStack(spacing: 15) {
                IconTile(icon: "flame", tint: Palette.gold, background: Palette.goldSoft)
                SectionTitle(title: "\(streaks.current) day streak", detail: "Best streak: \(streaks.longest) days")
                Spacer()
                let month = StatisticsPeriod.month.interval(containing: .now)
                let days = activeDays.keys.count { $0 >= month.start && $0 < month.end }
                Text("\(days) active days this month").font(.callout).foregroundStyle(Palette.muted)
            }
        }
        SectionTitle(title: "Subjects")
        if store.state.subjects.isEmpty {
            Surface {
                EmptyMessage(icon: "book.closed", title: "No subjects yet",
                             detail: "Create a subject to connect focus sessions and manual study entries.")
            }
        } else {
            let categories = Dictionary(grouping: store.state.subjects, by: \.category)
            ForEach(categories.keys.sorted(), id: \.self) { category in
                Surface {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(category.isEmpty ? "Uncategorized" : category).font(.callout.weight(.semibold)).foregroundStyle(Palette.muted)
                        ForEach(categories[category] ?? []) { subject in
                            HStack {
                                IconTile(icon: "book", tint: Palette.learning, background: Palette.learningSoft, size: 28)
                                Text(subject.name).font(.callout.weight(.medium)).foregroundStyle(Palette.ink)
                                Spacer()
                                let time = analytics.entries.lazy.filter {
                                    LearningTracker.includes($0) && $0.subjectID == subject.id
                                }.reduce(0) { $0 + $1.amount }
                                Text(Display.duration(time) + " total").font(.callout.monospacedDigit()).foregroundStyle(Palette.muted)
                                Button("Edit") { editing = subject }.buttonStyle(ActionStyle(compact: true))
                            }
                        }
                    }
                }
            }
        }
        HistoryPanel(title: "Learning history", entries: store.history.filter(LearningTracker.includes))
            .sheet(item: $editing) { SubjectEditor(subject: $0) }
            .sheet(isPresented: $logging) { StudyEditor() }
    }

    private func goal(_ period: StatisticsPeriod, label: String, minutes: Int) -> some View {
        let total = store.analytics.learning(in: period.interval(containing: .now))
        let target = Double(minutes * 60)
        return Metric(title: label, value: Display.duration(total), detail: "of \(Display.duration(target)) goal",
                      icon: "book", tint: Palette.learning, soft: Palette.learningSoft, progress: total / target)
    }
}

private struct SubjectEditor: View {
    @Environment(LifeLoopStore.self) private var store
    @State var subject: LearningSubject

    var body: some View {
        let title = subject.name.trimmingCharacters(in: .whitespacesAndNewlines)
        EditorFrame(title: store.subject(subject.id) == nil ? "New subject" : "Edit subject", disabled: title.isEmpty) {
            subject.name = title
            subject.category = subject.category.trimmingCharacters(in: .whitespacesAndNewlines)
            store.saveSubject(subject)
        } content: {
            Form {
                TextField("Subject name", text: $subject.name)
                TextField("Category", text: $subject.category, prompt: Text("e.g. Languages"))
            }
            .padding(18)
        }
    }
}

private struct StudyEditor: View {
    @Environment(LifeLoopStore.self) private var store
    @State private var subjectID: UUID?
    @State private var minutes = 25.0
    @State private var date = Date()
    @State private var note = ""

    var body: some View {
        EditorFrame(title: "Log study time", saveTitle: "Log", disabled: subjectID == nil || !minutes.isFinite || minutes <= 0) {
            if let subject = store.subject(subjectID), var entry = LearningTracker.entry(subject, minutes: minutes, date: date) {
                entry.note = note
                store.saveEntry(entry)
            }
        } content: {
            Form {
                Picker("Subject", selection: $subjectID) {
                    ForEach(store.state.subjects) { Text($0.name).tag(Optional($0.id)) }
                }
                TextField("Duration (minutes)", value: $minutes, format: .number)
                DatePicker("Date", selection: $date, in: ...Date.now)
                TextField("Note", text: $note, axis: .vertical).lineLimit(2...4)
            }
            .padding(18)
            .onAppear { subjectID = store.state.subjects.first?.id }
        }
    }
}
