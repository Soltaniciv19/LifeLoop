import Foundation
import SwiftData

@Model
final class StateRecord {
    @Attribute(.unique) var key: String
    var data: Data

    init(data: Data) {
        key = "life-loop"
        self.data = data
    }
}

@Model
final class HistoryRecord {
    @Attribute(.unique) var id: UUID
    var date: Date
    var data: Data

    init(id: UUID, date: Date, data: Data) {
        self.id = id
        self.date = date
        self.data = data
    }
}

@MainActor
final class Persistence {
    let container: ModelContainer
    private let context: ModelContext
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private var stateRecord: StateRecord?
    private var records: [UUID: HistoryRecord] = [:]

    init(inMemory: Bool = false, url: URL? = nil) throws {
        let schema = Schema([StateRecord.self, HistoryRecord.self])
        let configuration: ModelConfiguration
        if let url {
            configuration = ModelConfiguration("LifeLoop", schema: schema, url: url, cloudKitDatabase: .none)
        } else {
            configuration = ModelConfiguration("LifeLoop", schema: schema, isStoredInMemoryOnly: inMemory, cloudKitDatabase: .none)
        }
        container = try ModelContainer(for: schema, configurations: [configuration])
        context = ModelContext(container)
        context.autosaveEnabled = false
    }

    func load() throws -> (SavedState, [LogEntry]) {
        var descriptor = FetchDescriptor<StateRecord>()
        descriptor.fetchLimit = 1
        stateRecord = try context.fetch(descriptor).first
        let state = try stateRecord.map { try decoder.decode(SavedState.self, from: $0.data) } ?? SavedState()
        let history = try context.fetch(FetchDescriptor<HistoryRecord>(sortBy: [.init(\.date, order: .reverse)]))
        records = Dictionary(uniqueKeysWithValues: history.map { ($0.id, $0) })
        return (state, try history.map { try decoder.decode(LogEntry.self, from: $0.data) })
    }

    func save(_ state: SavedState, writing entries: [LogEntry], deleting ids: [UUID]) throws {
        let data = try encoder.encode(state)
        let encodedEntries = try entries.map { ($0, try encoder.encode($0)) }
        let record = stateRecord ?? StateRecord(data: data)
        if stateRecord == nil { context.insert(record) }
        record.data = data

        var inserted: [UUID: HistoryRecord] = [:]
        for (entry, data) in encodedEntries {
            if let previous = records[entry.id] {
                previous.date = entry.date
                previous.data = data
            } else {
                let newRecord = HistoryRecord(id: entry.id, date: entry.date, data: data)
                context.insert(newRecord)
                inserted[entry.id] = newRecord
            }
        }
        for id in ids {
            if let previous = records[id] { context.delete(previous) }
        }
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        stateRecord = record
        records.merge(inserted) { _, new in new }
        for id in ids { records.removeValue(forKey: id) }
    }
}

enum DataExport {
    struct Archive: Encodable {
        let version = 1
        var exportedAt = Date()
        var settings: SavedState
        var history: [LogEntry]
    }

    static func json(state: SavedState, history: [LogEntry]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(Archive(settings: state, history: history))
    }

    static func csv(history: [LogEntry]) -> Data {
        let dates = ISO8601DateFormatter()
        let fields = ["id", "type", "date", "start", "amount", "label", "activity_id", "subject_id", "category", "note"]
        let rows = history.map { entry in
            let values: [String] = [
                entry.id.uuidString, entry.kind.rawValue, dates.string(from: entry.date),
                entry.start.map { dates.string(from: $0) } ?? "", String(entry.amount), entry.label,
                entry.activityID ?? "", entry.subjectID?.uuidString ?? "", entry.category?.rawValue ?? "", entry.note
            ]
            return values.map(csvField).joined(separator: ",")
        }
        return Data(([fields.joined(separator: ",")] + rows).joined(separator: "\r\n").appending("\r\n").utf8)
    }

    private static func csvField(_ field: String) -> String {
        let first = field.drop(while: { $0 == " " }).first
        let formulas: Set<Character> = ["=", "+", "-", "@", "\t", "\r"]
        let safe = first.map(formulas.contains) == true ? "'" + field : field
        return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
