import Foundation
import SQLite3

public enum SQLiteValue: Sendable {
    case null
    case integer(Int64)
    case real(Double)
    case text(String)

    public static func int(_ value: Int) -> SQLiteValue { .integer(Int64(value)) }
    public static func bool(_ value: Bool) -> SQLiteValue { .integer(value ? 1 : 0) }
    public static func optionalText(_ value: String?) -> SQLiteValue { value.map(SQLiteValue.text) ?? .null }
    public static func optionalReal(_ value: Double?) -> SQLiteValue { value.map(SQLiteValue.real) ?? .null }
    public static func optionalDate(_ value: Date?) -> SQLiteValue { value.map { .real($0.timeIntervalSince1970) } ?? .null }
}

public struct SQLiteRow: Sendable {
    private let values: [SQLiteValue]

    init(values: [SQLiteValue]) { self.values = values }

    public func text(_ index: Int) -> String {
        switch values[index] {
        case let .text(s): return s
        case let .integer(i): return String(i)
        case let .real(d): return String(d)
        case .null: return ""
        }
    }

    public func optionalText(_ index: Int) -> String? {
        if case .null = values[index] { return nil }
        return text(index)
    }

    public func int(_ index: Int) -> Int { Int(int64(index)) }

    public func optionalInt(_ index: Int) -> Int? {
        if case .null = values[index] { return nil }
        return Int(int64(index))
    }

    public func int64(_ index: Int) -> Int64 {
        switch values[index] {
        case let .integer(i): return i
        case let .real(d): return Int64(d)
        case let .text(s): return Int64(s) ?? 0
        case .null: return 0
        }
    }

    public func double(_ index: Int) -> Double {
        switch values[index] {
        case let .real(d): return d
        case let .integer(i): return Double(i)
        case let .text(s): return Double(s) ?? 0
        case .null: return 0
        }
    }

    public func optionalDouble(_ index: Int) -> Double? {
        if case .null = values[index] { return nil }
        return double(index)
    }

    public func bool(_ index: Int) -> Bool { int64(index) != 0 }
    public func date(_ index: Int) -> Date { Date(timeIntervalSince1970: double(index)) }
    public func optionalDate(_ index: Int) -> Date? { optionalDouble(index).map { Date(timeIntervalSince1970: $0) } }
}

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// Thin, thread-safe SQLite3 wrapper with prepared statement caching and zero external dependencies.
public final class SQLiteDatabase: @unchecked Sendable {
    public let path: String
    public let readOnly: Bool
    private var handle: OpaquePointer?
    private var transactionDepth = 0
    private let lock = NSRecursiveLock()
    private var stmtCache: [String: OpaquePointer] = [:]
    private static let maxCachedStatements = 128

    public var isInMemory: Bool { path == ":memory:" }

    public init(path: String, readOnly: Bool = false) throws {
        self.path = path
        self.readOnly = readOnly
        if !readOnly && path != ":memory:" {
            try FileManager.default.createDirectory(
                at: URL(fileURLWithPath: path).deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
        }
        try openHandle()
    }

    deinit {
        lock.lock()
        defer { lock.unlock() }
        closeHandle()
    }

    private func openHandle() throws {
        let flags: Int32 = readOnly
            ? (SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX)
            : (SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX)
        var db: OpaquePointer?
        let rc = sqlite3_open_v2(path, &db, flags, nil)
        guard rc == SQLITE_OK, let opened = db else {
            let message = db.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "Unable to open SQLite database"
            if let db { sqlite3_close(db) }
            throw ReadingCoreError.sqliteError(code: rc, message: message)
        }
        self.handle = opened
        sqlite3_busy_timeout(opened, 5_000)
        if readOnly {
            try? execute("PRAGMA query_only = ON;")
            try? execute("PRAGMA temp_store = MEMORY;")
            try? execute("PRAGMA cache_size = -1000;")
            if !isInMemory { try? execute("PRAGMA mmap_size = 134217728;") }
        } else {
            try execute("PRAGMA foreign_keys = ON;")
            try? execute("PRAGMA temp_store = MEMORY;")
            try? execute("PRAGMA cache_size = -2000;")
            if !isInMemory {
                try execute("PRAGMA journal_mode = WAL;")
                try execute("PRAGMA synchronous = NORMAL;")
                try? execute("PRAGMA mmap_size = 67108864;")
            }
        }
    }

    public func shrinkMemory() {
        lock.lock()
        defer { lock.unlock() }
        if let handle {
            sqlite3_db_release_memory(handle)
        }
    }

    private func closeHandle() {
        for stmt in stmtCache.values { sqlite3_finalize(stmt) }
        stmtCache.removeAll()
        if let handle {
            sqlite3_close_v2(handle)
            self.handle = nil
        }
    }

    private func withStatement<T>(_ sql: String, db: OpaquePointer, _ body: (OpaquePointer) throws -> T) throws -> T {
        let cacheable = sql.utf8.count <= 900 && !sql.contains(" IN (")
        if cacheable, let cached = stmtCache[sql] {
            defer {
                sqlite3_reset(cached)
                sqlite3_clear_bindings(cached)
            }
            return try body(cached)
        }

        var stmt: OpaquePointer?
        let prepRC = cacheable
            ? sqlite3_prepare_v3(db, sql, -1, UInt32(SQLITE_PREPARE_PERSISTENT), &stmt, nil)
            : sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        guard prepRC == SQLITE_OK, let statement = stmt else {
            throw ReadingCoreError.sqliteError(code: prepRC, message: String(cString: sqlite3_errmsg(db)))
        }

        if cacheable && stmtCache.count < Self.maxCachedStatements {
            stmtCache[sql] = statement
            defer {
                sqlite3_reset(statement)
                sqlite3_clear_bindings(statement)
            }
            return try body(statement)
        } else {
            defer { sqlite3_finalize(statement) }
            return try body(statement)
        }
    }

    public func execute(_ sql: String, bindings: [SQLiteValue] = []) throws {
        lock.lock()
        defer { lock.unlock() }
        guard let db = handle else {
            throw ReadingCoreError.sqliteError(code: SQLITE_MISUSE, message: "Database is closed")
        }

        if bindings.isEmpty {
            var errMsg: UnsafeMutablePointer<CChar>?
            let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
            if rc != SQLITE_OK {
                let message = errMsg.map { String(cString: $0) } ?? String(cString: sqlite3_errmsg(db))
                sqlite3_free(errMsg)
                throw ReadingCoreError.sqliteError(code: rc, message: message)
            }
            return
        }

        try withStatement(sql, db: db) { statement in
            try bind(bindings, to: statement, db: db)
            let stepRC = sqlite3_step(statement)
            guard stepRC == SQLITE_DONE || stepRC == SQLITE_ROW else {
                throw ReadingCoreError.sqliteError(code: stepRC, message: String(cString: sqlite3_errmsg(db)))
            }
        }
    }

    public func query(_ sql: String, bindings: [SQLiteValue] = []) throws -> [SQLiteRow] {
        lock.lock()
        defer { lock.unlock() }
        guard let db = handle else {
            throw ReadingCoreError.sqliteError(code: SQLITE_MISUSE, message: "Database is closed")
        }

        return try withStatement(sql, db: db) { statement in
            if !bindings.isEmpty {
                try bind(bindings, to: statement, db: db)
            }

            let columnCount = Int(sqlite3_column_count(statement))
            var rows: [SQLiteRow] = []

            while true {
                let rc = sqlite3_step(statement)
                if rc == SQLITE_ROW {
                    var values: [SQLiteValue] = []
                    values.reserveCapacity(columnCount)
                    for col in 0..<columnCount {
                        let colIdx = Int32(col)
                        switch sqlite3_column_type(statement, colIdx) {
                        case SQLITE_NULL:
                            values.append(.null)
                        case SQLITE_INTEGER:
                            values.append(.integer(sqlite3_column_int64(statement, colIdx)))
                        case SQLITE_FLOAT:
                            values.append(.real(sqlite3_column_double(statement, colIdx)))
                        default:
                            if let ptr = sqlite3_column_text(statement, colIdx) {
                                let len = Int(sqlite3_column_bytes(statement, colIdx))
                                let buf = UnsafeBufferPointer(start: ptr, count: len)
                                values.append(.text(String(decoding: buf, as: UTF8.self)))
                            } else {
                                values.append(.text(""))
                            }
                        }
                    }
                    rows.append(SQLiteRow(values: values))
                } else if rc == SQLITE_DONE {
                    break
                } else {
                    throw ReadingCoreError.sqliteError(code: rc, message: String(cString: sqlite3_errmsg(db)))
                }
            }
            return rows
        }
    }

    public static func placeholders(count: Int) -> String {
        guard count > 0 else { return "" }
        return Array(repeating: "?", count: count).joined(separator: ", ")
    }

    public static func forEachChunk<T>(
        _ items: [T],
        size: Int = 200,
        _ body: (ArraySlice<T>, String) throws -> Void
    ) rethrows {
        let chunkSize = max(1, size)
        var offset = 0
        while offset < items.count {
            let end = min(offset + chunkSize, items.count)
            let slice = items[offset..<end]
            try body(slice, placeholders(count: slice.count))
            offset = end
        }
    }

    public func inTransaction<T>(_ body: () throws -> T) throws -> T {
        lock.lock()
        defer { lock.unlock() }
        if transactionDepth == 0 {
            try execute("BEGIN IMMEDIATE TRANSACTION;")
            transactionDepth = 1
            do {
                let result = try body()
                try execute("COMMIT TRANSACTION;")
                transactionDepth = 0
                return result
            } catch {
                try? execute("ROLLBACK TRANSACTION;")
                transactionDepth = 0
                throw error
            }
        } else {
            let savepoint = "sp_\(transactionDepth)"
            try execute("SAVEPOINT \(savepoint);")
            transactionDepth += 1
            do {
                let result = try body()
                transactionDepth -= 1
                try execute("RELEASE SAVEPOINT \(savepoint);")
                return result
            } catch {
                transactionDepth -= 1
                try? execute("ROLLBACK TO SAVEPOINT \(savepoint);")
                try? execute("RELEASE SAVEPOINT \(savepoint);")
                throw error
            }
        }
    }

    /// Exports a consistent snapshot of the live database (safe with WAL mode).
    public func backup(to destinationURL: URL) throws {
        lock.lock()
        defer { lock.unlock() }
        guard let srcDB = handle else {
            throw ReadingCoreError.sqliteError(code: SQLITE_MISUSE, message: "Database is closed")
        }

        let fm = FileManager.default
        try fm.createDirectory(at: destinationURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try removeSQLiteFiles(atPath: destinationURL.path, fm: fm)

        let openedDest = try Self.openRaw(path: destinationURL.path, readOnly: false)
        defer { sqlite3_close_v2(openedDest) }

        try Self.copyDatabase(from: srcDB, to: openedDest)
        // Convert backup header from WAL to DELETE journal mode for single-file portability.
        _ = sqlite3_exec(openedDest, "PRAGMA journal_mode = DELETE;", nil, nil, nil)
    }

    /// Replaces this database's contents from a validated SQLite backup file.
    public func restore(from sourceURL: URL, requiredTables: [String]) throws {
        lock.lock()
        defer { lock.unlock() }
        guard handle != nil else {
            throw ReadingCoreError.sqliteError(code: SQLITE_MISUSE, message: "Database is closed")
        }
        guard FileManager.default.fileExists(atPath: sourceURL.path) else {
            throw ReadingCoreError.invalidBackupFile("Backup file does not exist.")
        }

        do {
            let validator = try SQLiteDatabase(path: sourceURL.path, readOnly: true)
            guard try validator.query("PRAGMA quick_check;").first?.text(0).lowercased() == "ok" else {
                throw ReadingCoreError.invalidBackupFile("SQLite integrity check failed.")
            }
            let existingTables = Set(try validator.query("SELECT name FROM sqlite_master WHERE type = 'table';").map { $0.text(0) })
            for required in requiredTables where !existingTables.contains(required) {
                throw ReadingCoreError.invalidBackupFile("Missing required table '\(required)'.")
            }
        } catch let error as ReadingCoreError {
            if case .invalidBackupFile = error { throw error }
            throw ReadingCoreError.invalidBackupFile(error.localizedDescription)
        } catch {
            throw ReadingCoreError.invalidBackupFile("Unable to validate backup schema: \(error.localizedDescription)")
        }

        if isInMemory {
            guard let destDB = handle else {
                throw ReadingCoreError.sqliteError(code: SQLITE_MISUSE, message: "Database is closed")
            }
            for stmt in stmtCache.values { sqlite3_finalize(stmt) }
            stmtCache.removeAll()
            let openedSrc: OpaquePointer
            do {
                openedSrc = try Self.openRaw(path: sourceURL.path, readOnly: true)
            } catch {
                throw ReadingCoreError.invalidBackupFile("Unable to open backup file for restore.")
            }
            defer { sqlite3_close_v2(openedSrc) }
            try Self.copyDatabase(from: openedSrc, to: destDB)
            return
        }

        closeHandle()

        let fm = FileManager.default
        let targetURL = URL(fileURLWithPath: path)
        let stagedURL = targetURL.deletingLastPathComponent().appendingPathComponent(".restore-\(UUID().uuidString).sqlite")
        defer { try? fm.removeItem(at: stagedURL) }

        do {
            try SQLiteDatabase(path: sourceURL.path, readOnly: true).backup(to: stagedURL)
            try removeSQLiteFiles(atPath: path, fm: fm)
            try fm.moveItem(at: stagedURL, to: targetURL)
        } catch {
            try? openHandle()
            throw error
        }
        try openHandle()
    }

    private func removeSQLiteFiles(atPath basePath: String, fm: FileManager) throws {
        for suffix in ["", "-wal", "-shm"] {
            let p = basePath + suffix
            if fm.fileExists(atPath: p) { try fm.removeItem(atPath: p) }
        }
    }

    private static func openRaw(path: String, readOnly: Bool) throws -> OpaquePointer {
        let flags: Int32 = readOnly
            ? (SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX)
            : (SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX)
        var db: OpaquePointer?
        let rc = sqlite3_open_v2(path, &db, flags, nil)
        guard rc == SQLITE_OK, let opened = db else {
            let message = db.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "Unable to open SQLite file"
            if let db { sqlite3_close(db) }
            throw ReadingCoreError.sqliteError(code: rc, message: message)
        }
        return opened
    }

    private static func copyDatabase(from srcDB: OpaquePointer, to destDB: OpaquePointer) throws {
        guard let backup = sqlite3_backup_init(destDB, "main", srcDB, "main") else {
            throw ReadingCoreError.sqliteError(code: sqlite3_errcode(destDB), message: String(cString: sqlite3_errmsg(destDB)))
        }
        let stepRC = sqlite3_backup_step(backup, -1)
        let finishRC = sqlite3_backup_finish(backup)
        guard stepRC == SQLITE_DONE && finishRC == SQLITE_OK else {
            let errCode = finishRC != SQLITE_OK ? finishRC : stepRC
            throw ReadingCoreError.sqliteError(code: errCode, message: String(cString: sqlite3_errmsg(destDB)))
        }
    }

    private func bind(_ bindings: [SQLiteValue], to statement: OpaquePointer, db: OpaquePointer) throws {
        for (idx, value) in bindings.enumerated() {
            let bindIndex = Int32(idx + 1)
            let rc: Int32
            switch value {
            case .null: rc = sqlite3_bind_null(statement, bindIndex)
            case let .integer(i): rc = sqlite3_bind_int64(statement, bindIndex, i)
            case let .real(d): rc = sqlite3_bind_double(statement, bindIndex, d)
            case let .text(s): rc = sqlite3_bind_text(statement, bindIndex, s, -1, sqliteTransient)
            }
            if rc != SQLITE_OK {
                throw ReadingCoreError.sqliteError(code: rc, message: String(cString: sqlite3_errmsg(db)))
            }
        }
    }
}
