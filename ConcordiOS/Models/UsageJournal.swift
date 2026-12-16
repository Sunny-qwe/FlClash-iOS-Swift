import Foundation
import SQLite3

struct ConcordUsageEntry: Codable, Equatable {
    var slot: Int64
    var app: String
    var domain: String
    var host: String
    var node: String
    var direct: Bool
    var up: Int64
    var down: Int64

    var total: Int64 { UsageJournal.add(up, down) }

    var identity: String {
        let parts = [String(slot), app, domain, host, node, direct ? "1" : "0"]
        return parts.map { "\($0.utf8.count):\($0)" }.joined()
    }
}

struct ConcordUsageBatch: Codable {
    let id: UInt64
    let entries: [ConcordUsageEntry]
}

struct UsageRecordingSettings: Codable {
    var enabled = true
    static let fileName = "usage-settings.json"

    static func load(in home: URL) -> Self {
        guard let data = try? Data(contentsOf: home.appendingPathComponent(fileName)),
              let value = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return value
    }

    func save(in home: URL) throws {
        try JSONEncoder().encode(self).write(to: home.appendingPathComponent(Self.fileName), options: .atomic)
    }
}

struct UsageHistoryQuery: Hashable {
    var days = 1
    var dimension = "域名"
    var text = ""
    var direction = "全部"

    func category(_ entry: ConcordUsageEntry) -> String {
        let value: String
        switch dimension {
        case "主机": value = entry.host
        case "节点": value = entry.node
        case "应用": value = entry.app
        default: value = entry.domain
        }
        return value.isEmpty ? "未知" : value
    }

    func summarize(_ rows: [ConcordUsageEntry], now: Date = Date(), calendar: Calendar = .current) -> UsageHistorySummary {
        let start = calendar.startOfDay(for: now)
        let cutoff = calendar.date(byAdding: .day, value: 1 - max(1, days), to: start) ?? start
        let minimum = Int64(cutoff.timeIntervalSince1970 * 1000)
        var result = UsageHistorySummary()
        var buckets: [Date: Int64] = [:]
        var groups: [String: Int64] = [:]
        for entry in rows {
            if Task.isCancelled { return UsageHistorySummary() }
            guard entry.slot >= minimum,
                  direction == "全部" || entry.direct == (direction == "直连"),
                  text.isEmpty || [entry.app, entry.domain, entry.host, entry.node].contains(where: { $0.localizedCaseInsensitiveContains(text) }) else { continue }
            result.entries.append(entry)
            result.up = UsageJournal.add(result.up, entry.up)
            result.down = UsageJournal.add(result.down, entry.down)
            if entry.direct { result.direct = UsageJournal.add(result.direct, entry.total) }
            else { result.proxy = UsageJournal.add(result.proxy, entry.total) }
            let time = Date(timeIntervalSince1970: Double(entry.slot) / 1000)
            let bucket = days == 1 ? calendar.dateInterval(of: .hour, for: time)?.start ?? time : calendar.startOfDay(for: time)
            buckets[bucket] = UsageJournal.add(buckets[bucket, default: 0], entry.total)
            let label = category(entry)
            groups[label] = UsageJournal.add(groups[label, default: 0], entry.total)
        }
        result.series = buckets.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
        result.groups = groups.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.map { ($0.key, $0.value) }
        return result
    }
}

struct UsageHistorySummary {
    var entries: [ConcordUsageEntry] = []
    var up: Int64 = 0
    var down: Int64 = 0
    var proxy: Int64 = 0
    var direct: Int64 = 0
    var series: [(Date, Int64)] = []
    var groups: [(String, Int64)] = []
}

private final class UsageDatabase {
    private var handle: OpaquePointer?
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(file: URL, writable: Bool) throws {
        let flags = writable ? SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE : SQLITE_OPEN_READONLY
        let code = sqlite3_open_v2(file.path, &handle, flags | SQLITE_OPEN_FULLMUTEX, nil)
        guard code == SQLITE_OK else {
            let error = failure()
            if let handle { sqlite3_close(handle) }
            handle = nil
            throw error
        }
        do {
            sqlite3_busy_timeout(handle, 1000)
            try execute("PRAGMA cache_size = -256")
            if writable {
                try execute("PRAGMA synchronous = FULL")
                try execute("CREATE TABLE IF NOT EXISTS entries (identity TEXT PRIMARY KEY, slot INTEGER NOT NULL, app TEXT NOT NULL, domain TEXT NOT NULL, host TEXT NOT NULL, node TEXT NOT NULL, direct INTEGER NOT NULL, up INTEGER NOT NULL, down INTEGER NOT NULL)")
                try execute("CREATE TABLE IF NOT EXISTS acknowledgments (session TEXT PRIMARY KEY, batch TEXT NOT NULL)")
            }
        } catch {
            if let handle { sqlite3_close(handle) }
            handle = nil
            throw error
        }
    }

    deinit { if let handle { sqlite3_close(handle) } }

    private func failure() -> NSError {
        let detail = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "无法打开数据库"
        return NSError(domain: "ConcordUsage", code: 1, userInfo: [NSLocalizedDescriptionKey: "流量统计保存失败：" + detail])
    }

    func execute(_ sql: String) throws {
        guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else { throw failure() }
    }

    private func statement(_ sql: String, strings: [String], integers: [Int64], row: (OpaquePointer) -> Void = { _ in }) throws {
        var prepared: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &prepared, nil) == SQLITE_OK, let prepared else { throw failure() }
        defer { sqlite3_finalize(prepared) }
        var index: Int32 = 1
        for value in strings {
            guard value.utf8.count <= Int(Int32.max),
                  sqlite3_bind_text(prepared, index, value, Int32(value.utf8.count), Self.transient) == SQLITE_OK else { throw failure() }
            index += 1
        }
        for value in integers {
            guard sqlite3_bind_int64(prepared, index, value) == SQLITE_OK else { throw failure() }
            index += 1
        }
        while true {
            switch sqlite3_step(prepared) {
            case SQLITE_ROW: row(prepared)
            case SQLITE_DONE: return
            default: throw failure()
            }
        }
    }

    func persist(_ batch: ConcordUsageBatch, session: String) throws {
        try execute("BEGIN IMMEDIATE")
        do {
            var previous: UInt64 = 0
            try statement("SELECT batch FROM acknowledgments WHERE session = ?", strings: [session], integers: []) {
                previous = UInt64(String(cString: sqlite3_column_text($0, 0))) ?? 0
            }
            if batch.id > previous {
                for entry in batch.entries {
                    try statement("INSERT INTO entries (identity,app,domain,host,node,slot,direct,up,down) VALUES (?,?,?,?,?,?,?,?,?) ON CONFLICT(identity) DO UPDATE SET up = CASE WHEN entries.up > 9223372036854775807 - excluded.up THEN 9223372036854775807 ELSE entries.up + excluded.up END, down = CASE WHEN entries.down > 9223372036854775807 - excluded.down THEN 9223372036854775807 ELSE entries.down + excluded.down END",
                        strings: [entry.identity, entry.app, entry.domain, entry.host, entry.node],
                        integers: [entry.slot, entry.direct ? 1 : 0, max(0, entry.up), max(0, entry.down)])
                }
                try statement("INSERT INTO acknowledgments (session,batch) VALUES (?,?) ON CONFLICT(session) DO UPDATE SET batch = excluded.batch", strings: [session, String(batch.id)], integers: [])
            }
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    func read(cutoff: Int64) throws -> [ConcordUsageEntry] {
        var entries: [ConcordUsageEntry] = []
        try statement("SELECT slot,app,domain,host,node,direct,up,down FROM entries WHERE slot >= ?", strings: [], integers: [cutoff]) { row in
            entries.append(ConcordUsageEntry(slot: sqlite3_column_int64(row, 0),
                app: Self.string(row, 1), domain: Self.string(row, 2),
                host: Self.string(row, 3), node: Self.string(row, 4),
                direct: sqlite3_column_int64(row, 5) != 0, up: sqlite3_column_int64(row, 6), down: sqlite3_column_int64(row, 7)))
        }
        return entries
    }

    private static func string(_ statement: OpaquePointer, _ index: Int32) -> String {
        guard let bytes = sqlite3_column_text(statement, index) else { return "" }
        return String(decoding: UnsafeBufferPointer(start: bytes, count: Int(sqlite3_column_bytes(statement, index))), as: UTF8.self)
    }
}

enum UsageJournal {
    static let retentionDays = 90

    static func csvCell(_ value: String) -> String {
        let first = value.trimmingCharacters(in: .whitespacesAndNewlines).first
        let formula = first.map { "=+-@".contains($0) } ?? false
        let escaped = (formula ? "'" + value : value).replacingOccurrences(of: "\"", with: "\"\"")
        return "\"" + escaped + "\""
    }

    static func csv(_ entries: [ConcordUsageEntry]) -> String {
        var output = "slot,app,domain,host,node,direct,up,down\r\n"
        for entry in entries {
            output += [String(entry.slot), entry.app, entry.domain, entry.host, entry.node,
                       entry.direct ? "true" : "false", String(entry.up), String(entry.down)]
                .map(csvCell).joined(separator: ",") + "\r\n"
        }
        return output
    }

    static func add(_ a: Int64, _ b: Int64) -> Int64 {
        let (value, overflow) = max(0, a).addingReportingOverflow(max(0, b))
        return overflow ? Int64.max : value
    }

    static func directory(in home: URL) -> URL {
        home.appendingPathComponent("usage", isDirectory: true)
    }

    static func dateKey(_ slot: Int64) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date(timeIntervalSince1970: Double(slot) / 1000))
    }

    static func persist(_ batch: ConcordUsageBatch, session: String, in directory: URL) throws {
        guard batch.id != 0 else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        #if os(iOS)
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: directory.path)
        #endif
        let days = Dictionary(grouping: batch.entries, by: { entry -> Int64 in
            let day = entry.slot / 86_400_000
            return entry.slot % 86_400_000 < 0 ? day - 1 : day
        })
        for entries in days.values {
            guard let first = entries.first else { continue }
            let date = dateKey(first.slot)
            let file = directory.appendingPathComponent(date + ".sqlite")
            let database = try UsageDatabase(file: file, writable: true)
            try database.persist(ConcordUsageBatch(id: batch.id, entries: entries), session: session)
            #if os(iOS)
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: file.path)
            #endif
        }
    }

    static func read(in directory: URL, now: Date = Date()) throws -> [ConcordUsageEntry] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        let cutoff = Int64(now.addingTimeInterval(-Double(retentionDays) * 86400).timeIntervalSince1970 * 1000)
        var rows: [ConcordUsageEntry] = []
        for file in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            where file.pathExtension == "sqlite" {
            let database = try UsageDatabase(file: file, writable: false)
            rows.append(contentsOf: try database.read(cutoff: cutoff))
        }
        return rows.sorted { $0.slot == $1.slot ? $0.identity < $1.identity : $0.slot < $1.slot }
    }

    static func prune(in directory: URL, now: Date = Date()) throws {
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        let cutoff = dateKey(Int64(now.addingTimeInterval(-Double(retentionDays) * 86400).timeIntervalSince1970 * 1000))
        for file in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            where file.pathExtension == "sqlite" && file.deletingPathExtension().lastPathComponent < cutoff {
            try FileManager.default.removeItem(at: file)
        }
    }
}

actor CoreUsageRecorder {
    private let session: String
    private var active: Task<Bool, Error>?
    private var activeToken: UUID?
    private var lastPruned: Date?

    init(session: String = UUID().uuidString) { self.session = session }

    @discardableResult
    func collect(in directory: URL,
                 afterPending: Bool = false,
                 take: @escaping () async throws -> ConcordUsageBatch,
                 ack: @escaping (UInt64) async throws -> Void) async throws -> Bool {
        while let active {
            let token = activeToken
            let collected = try await active.value
            if !afterPending { return collected }
            if activeToken == token {
                self.active = nil
                activeToken = nil
                break
            }
        }
        let session = self.session
        let task = Task {
            let batch = try await take()
            guard batch.id != 0 else { return false }
            try UsageJournal.persist(batch, session: session, in: directory)
            try await ack(batch.id)
            return true
        }
        let token = UUID()
        active = task
        activeToken = token
        defer {
            if activeToken == token { active = nil; activeToken = nil }
        }
        let collected = try await task.value
        if lastPruned.map({ Date().timeIntervalSince($0) >= 86400 }) ?? true {
            try UsageJournal.prune(in: directory)
            lastPruned = Date()
        }
        return collected
    }
}
