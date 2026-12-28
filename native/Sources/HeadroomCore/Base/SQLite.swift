import Foundation
import SQLite3

public struct SQLiteError: Error, CustomStringConvertible {
  public let code: Int32
  public let message: String
  public var description: String { message }
}

public struct RunResult {
  public let changes: Int
  public let lastInsertRowid: Int64
}

let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public final class Database {
  public private(set) var handle: OpaquePointer?
  public let path: String
  public var dir: String
  private var cache: [String: Statement] = [:]

  public init(path: String) throws {
    self.path = path
    dir = (path as NSString).deletingLastPathComponent
    var h: OpaquePointer?
    let rc = sqlite3_open_v2(path, &h, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil)
    guard rc == SQLITE_OK, let h else {
      let msg = h.map { String(cString: sqlite3_errmsg($0)) } ?? "unable to open database file"
      sqlite3_close_v2(h)
      throw SQLiteError(code: rc, message: msg)
    }
    handle = h
    try exec("PRAGMA foreign_keys = ON")
  }

  deinit { close() }

  public var isOpen: Bool { handle != nil }

  public func close() {
    for s in cache.values { s.finalize() }
    cache.removeAll()
    if let h = handle { sqlite3_close_v2(h) }
    handle = nil
  }

  func error(_ rc: Int32) -> SQLiteError {
    SQLiteError(code: rc, message: handle.map { String(cString: sqlite3_errmsg($0)) } ?? "database is not open")
  }

  public func exec(_ sql: String) throws {
    guard let h = handle else { throw SQLiteError(code: SQLITE_MISUSE, message: "database is not open") }
    var err: UnsafeMutablePointer<CChar>?
    let rc = sqlite3_exec(h, sql, nil, nil, &err)
    if rc != SQLITE_OK {
      let msg = err.map { String(cString: $0) } ?? String(cString: sqlite3_errmsg(h))
      sqlite3_free(err)
      throw SQLiteError(code: rc, message: msg)
    }
  }

  public func prepare(_ sql: String) throws -> Statement {
    if let s = cache[sql] { return s }
    guard let h = handle else { throw SQLiteError(code: SQLITE_MISUSE, message: "database is not open") }
    var st: OpaquePointer?
    let rc = sqlite3_prepare_v2(h, sql, -1, &st, nil)
    guard rc == SQLITE_OK, let st else { throw error(rc) }
    let s = Statement(self, st)
    cache[sql] = s
    return s
  }

  public func tx<T>(_ fn: () throws -> T) throws -> T {
    if let h = handle, sqlite3_get_autocommit(h) == 0 { return try fn() }
    try exec("BEGIN IMMEDIATE")
    do {
      let r = try fn()
      try exec("COMMIT")
      return r
    } catch {
      try? exec("ROLLBACK")
      throw error
    }
  }

  func part(_ fn: () throws -> Void) throws {
    try exec("SAVEPOINT part")
    do { try fn() } catch { try? exec("ROLLBACK TO part") }
    try exec("RELEASE part")
  }

  public var changes: Int { handle.map { Int(sqlite3_changes($0)) } ?? 0 }
  public var lastInsertRowid: Int64 { handle.map { sqlite3_last_insert_rowid($0) } ?? 0 }
}

public final class Statement {
  unowned let db: Database
  var st: OpaquePointer?
  private var names: [String] = []

  init(_ db: Database, _ st: OpaquePointer) {
    self.db = db
    self.st = st
  }

  func finalize() {
    if let st { sqlite3_finalize(st) }
    st = nil
  }

  func bind(_ args: [JSON]) throws {
    guard let st else { throw SQLiteError(code: SQLITE_MISUSE, message: "statement has been finalized") }
    sqlite3_reset(st)
    sqlite3_clear_bindings(st)
    for (i, a) in args.enumerated() {
      let idx = Int32(i + 1)
      let rc: Int32
      switch a {
      case .null: rc = sqlite3_bind_null(st, idx)
      case .number(let d): rc = sqlite3_bind_double(st, idx, d)
      case .bool(let b): rc = sqlite3_bind_int64(st, idx, b ? 1 : 0)
      case .string(let s): rc = sqlite3_bind_text(st, idx, s, -1, SQLITE_TRANSIENT)
      case .array, .object:
        throw SQLiteError(code: SQLITE_MISMATCH, message: "Provided value cannot be bound to SQLite parameter \(idx).")
      }
      if rc != SQLITE_OK { throw db.error(rc) }
    }
  }

  func row() -> JSON {
    var o = JSONObject()
    let n = sqlite3_column_count(st)
    if names.count != Int(n) { names = (0..<n).map { String(cString: sqlite3_column_name(st, $0)) } }
    for i in 0..<n {
      let name = names[Int(i)]
      switch sqlite3_column_type(st, i) {
      case SQLITE_INTEGER: o[name] = .number(Double(sqlite3_column_int64(st, i)))
      case SQLITE_FLOAT: o[name] = .number(sqlite3_column_double(st, i))
      case SQLITE_TEXT: o[name] = .string(String(cString: sqlite3_column_text(st, i)))
      case SQLITE_BLOB:
        let len = Int(sqlite3_column_bytes(st, i))
        let p = sqlite3_column_blob(st, i)
        let bytes = p.map { Array(UnsafeRawBufferPointer(start: $0, count: len)) } ?? []
        o[name] = .array(bytes.map { .number(Double($0)) })
      default: o[name] = .null
      }
    }
    return .object(o)
  }

  func step() throws -> Bool {
    let rc = sqlite3_step(st)
    if rc == SQLITE_ROW { return true }
    if rc == SQLITE_DONE { return false }
    let e = db.error(rc)
    sqlite3_reset(st)
    throw e
  }

  @discardableResult
  public func run(_ args: JSON...) throws -> RunResult { try run(args) }

  @discardableResult
  public func run(_ args: [JSON]) throws -> RunResult {
    try bind(args)
    defer { sqlite3_reset(st) }
    while try step() {}
    return RunResult(changes: db.changes, lastInsertRowid: db.lastInsertRowid)
  }

  public func get(_ args: JSON...) throws -> JSON? { try get(args) }

  public func get(_ args: [JSON]) throws -> JSON? {
    try bind(args)
    defer { sqlite3_reset(st) }
    guard try step() else { return Optional<JSON>.none }
    return row()
  }

  public func all(_ args: JSON...) throws -> [JSON] { try all(args) }

  public func all(_ args: [JSON]) throws -> [JSON] {
    try bind(args)
    defer { sqlite3_reset(st) }
    var out: [JSON] = []
    while try step() { out.append(row()) }
    return out
  }
}
