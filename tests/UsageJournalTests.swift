import Foundation

func require(_ condition: Bool) { precondition(condition) }

enum TestFailure: Error { case expected }

actor BatchSource {
    var batches: [ConcordUsageBatch]
    var calls = 0
    var acknowledgments: [UInt64] = []
    var failNextAck = false

    init(_ batches: [ConcordUsageBatch], failNextAck: Bool = false) {
        self.batches = batches
        self.failNextAck = failNextAck
    }

    func take() -> ConcordUsageBatch {
        calls += 1
        return batches.first ?? ConcordUsageBatch(id: 0, entries: [])
    }

    func ack(_ id: UInt64) throws {
        if failNextAck { failNextAck = false; throw TestFailure.expected }
        acknowledgments.append(id)
        if batches.first?.id == id { batches.removeFirst() }
    }
}

actor TestLatch {
    private var opened = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    func wait() async {
        if opened { return }
        await withCheckedContinuation { waiters.append($0) }
    }
    func open() {
        opened = true
        for waiter in waiters { waiter.resume() }
        waiters.removeAll()
    }
}

@main
struct UsageJournalTests {
    static func main() async throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let directory = UsageJournal.directory(in: home)
        let now = Date()
        let slot = Int64(now.timeIntervalSince1970 * 1000)
        let row = ConcordUsageEntry(slot: slot, app: "应用|a", domain: "example.com", host: "www.example.com", node: "节点|b", direct: false, up: 100, down: 200)
        let first = ConcordUsageBatch(id: 10, entries: [row])
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        precondition(UsageRecordingSettings.load(in: home).enabled)
        try UsageRecordingSettings(enabled: false).save(in: home)
        precondition(!UsageRecordingSettings.load(in: home).enabled)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let queryNow = Date(timeIntervalSince1970: 1_800_100_000)
        var current = row
        current.slot = Int64(queryNow.timeIntervalSince1970 * 1000)
        var old = current
        old.slot -= 100 * 86_400_000
        var direct = current
        direct.direct = true
        direct.host = "direct.example"
        let totals = UsageHistoryQuery().summarize([current, old, direct], now: queryNow, calendar: utc)
        precondition(totals.entries.count == 2 && totals.up == 200 && totals.down == 400)
        precondition(totals.proxy == 300 && totals.direct == 300 && totals.groups.count == 1)
        let onlyDirect = UsageHistoryQuery(days: 7, dimension: "主机", text: "DIRECT", direction: "直连")
            .summarize([current, direct], now: queryNow, calendar: utc)
        precondition(onlyDirect.entries == [direct] && onlyDirect.groups.first?.0 == "direct.example")
        precondition(UsageJournal.csvCell("=1+1") == "\"'=1+1\"")
        precondition(UsageJournal.csvCell("a,\"b\"") == "\"a,\"\"b\"\"\"")
        precondition(UsageJournal.csvCell(" \t@SUM(A1)").hasPrefix("\"'"))
        precondition(UsageJournal.csv([row]).contains("slot,app,domain,host,node,direct,up,down\r\n"))
        try UsageJournal.prune(in: directory)
        require(try UsageJournal.read(in: directory).isEmpty)
        try UsageJournal.persist(first, session: "core1", in: directory)
        try UsageJournal.persist(first, session: "core1", in: directory)
        var rows = try UsageJournal.read(in: directory)
        precondition(rows == [row], "Retry must not duplicate bytes")
        try UsageJournal.persist(ConcordUsageBatch(id: 11, entries: [row]), session: "core1", in: directory)
        try UsageJournal.persist(first, session: "core1", in: directory)
        rows = try UsageJournal.read(in: directory)
        precondition(rows.first?.up == 200 && rows.first?.down == 400)
        try UsageJournal.persist(first, session: "core2", in: directory)
        require(try UsageJournal.read(in: directory).first?.up == 300)

        var other = row
        other.app = "应用"
        other.domain = "a|example.com"
        precondition(other.identity != row.identity)
        other.host = "a\0b"
        let unicodeDirectory = home.appendingPathComponent("unicode")
        try UsageJournal.persist(ConcordUsageBatch(id: 1, entries: [other]), session: "unicode", in: unicodeDirectory)
        require(try UsageJournal.read(in: unicodeDirectory) == [other])
        precondition(UsageJournal.add(Int64.max, 1) == Int64.max)
        precondition(UsageJournal.add(-1, 3) == 3)
        let hugeDirectory = home.appendingPathComponent("overflow")
        var huge = row
        huge.up = Int64.max
        huge.down = -1
        try UsageJournal.persist(ConcordUsageBatch(id: 1, entries: [huge]), session: "huge", in: hugeDirectory)
        try UsageJournal.persist(ConcordUsageBatch(id: 2, entries: [row]), session: "huge", in: hugeDirectory)
        let hugeRows = try UsageJournal.read(in: hugeDirectory)
        precondition(hugeRows.first?.up == Int64.max)
        precondition(hugeRows.first?.down == row.down)

        let crossDirectory = home.appendingPathComponent("cross-day")
        var yesterday = row
        yesterday.slot -= 86_400_000
        try UsageJournal.persist(ConcordUsageBatch(id: 12, entries: [row]), session: "multi", in: crossDirectory)
        let across = ConcordUsageBatch(id: 12, entries: [row, yesterday])
        try UsageJournal.persist(across, session: "multi", in: crossDirectory)
        try UsageJournal.persist(across, session: "multi", in: crossDirectory)
        let crossRows = try UsageJournal.read(in: crossDirectory)
        precondition(crossRows.count == 2 && crossRows.allSatisfy { $0.up == 100 })
        precondition(UsageJournal.dateKey(0) == "1970-01-01")
        var expired = row
        expired.slot -= 100 * 86_400_000
        try UsageJournal.persist(ConcordUsageBatch(id: 13, entries: [expired]), session: "multi", in: crossDirectory)
        require(try UsageJournal.read(in: crossDirectory).count == 2)
        try UsageJournal.prune(in: crossDirectory)
        precondition(!FileManager.default.fileExists(atPath: crossDirectory.appendingPathComponent(UsageJournal.dateKey(expired.slot) + ".sqlite").path))

        let retryDirectory = home.appendingPathComponent("ack-retry")
        let recorder = CoreUsageRecorder(session: "retry")
        let source = BatchSource([first], failNextAck: true)
        do {
            try await recorder.collect(in: retryDirectory, take: { await source.take() }, ack: { try await source.ack($0) })
            preconditionFailure("Expected acknowledgment failure")
        } catch TestFailure.expected {}
        try await recorder.collect(in: retryDirectory, take: { await source.take() }, ack: { try await source.ack($0) })
        require(try UsageJournal.read(in: retryDirectory) == [row])
        let acked = await source.acknowledgments
        precondition(acked == [10])

        let corruptDirectory = home.appendingPathComponent("corrupt")
        try FileManager.default.createDirectory(at: corruptDirectory, withIntermediateDirectories: true)
        try Data("invalid JSON".utf8).write(to: corruptDirectory.appendingPathComponent(UsageJournal.dateKey(slot) + ".sqlite"))
        let badSource = BatchSource([first])
        do {
            try await CoreUsageRecorder().collect(in: corruptDirectory, take: { await badSource.take() }, ack: { try await badSource.ack($0) })
            preconditionFailure("Corrupt journal must refuse acknowledgment")
        } catch { }
        let badAcks = await badSource.acknowledgments
        precondition(badAcks.isEmpty)

        let entered = TestLatch()
        let release = TestLatch()
        let finalSource = BatchSource([first, ConcordUsageBatch(id: 11, entries: [row])])
        let finalRecorder = CoreUsageRecorder(session: "final")
        let finalDirectory = home.appendingPathComponent("final")
        let pending = Task {
            try await finalRecorder.collect(in: finalDirectory, take: {
                await entered.open()
                await release.wait()
                return await finalSource.take()
            }, ack: { try await finalSource.ack($0) })
        }
        await entered.wait()
        let final = Task {
            try await finalRecorder.collect(in: finalDirectory, afterPending: true,
                take: { await finalSource.take() }, ack: { try await finalSource.ack($0) })
        }
        await release.open()
        _ = try await pending.value
        _ = try await final.value
        require(try UsageJournal.read(in: finalDirectory).first?.up == 200)
        let calls = await finalSource.calls
        precondition(calls == 2, "Final drain must take a fresh batch after an in-flight collection")
        print("PASS: usage settings, filtering, totals, CSV escaping, retries, sessions, cross-day recovery, overflow, retention, corrupt data refusal and final drain")
    }
}
