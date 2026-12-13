import Foundation
import SQLite3

final class LogStore {
    private(set) var count = 0
    private var byCall: [String: [LogQSO]] = [:]
    private var byCanon: [String: String] = [:]      // forma "senza ambiguità OCR" → nominativo reale
    private var byDay: [String: [LogQSO]] = [:]

    /// 0/O, 1/I/L, 5/S, 8/B, 2/Z si confondono nell'OCR: li riduco a una forma unica
    static func canon(_ s: String) -> String {
        String(s.uppercased().map { c -> Character in
            switch c {
            case "0": return "O"
            case "1": return "I"
            case "5": return "S"
            case "8": return "B"
            case "2": return "Z"
            case "4": return "A"
            case "6": return "G"
            case "7": return "T"
            default: return c
            }
        })
    }

    func set(_ q: [LogQSO]) {
        count = q.count
        byCall = Dictionary(grouping: q, by: { Parser.baseCall($0.call) })
        byCanon = [:]
        for k in byCall.keys { byCanon[Self.canon(k)] = k }
        byDay = Dictionary(grouping: q, by: { DateUtil.string($0.date) })
    }

    /// Nominativo del log corrispondente a quello letto (anche con errori 0/O, 1/I…)
    func resolve(_ call: String) -> String? {
        let b = Parser.baseCall(call)
        if byCall[b] != nil { return b }
        return byCanon[Self.canon(b)]
    }

    /// Parola letta (anche senza cifre) → nominativo del log con la stessa forma
    func lookupLoose(_ token: String) -> String? { byCanon[Self.canon(token)] }

    func qsos(onDay d: Date) -> [LogQSO] { byDay[DateUtil.string(d)] ?? [] }
    func matches(_ call: String) -> [LogQSO] {
        (byCall[Parser.baseCall(call)] ?? []).sorted { $0.date > $1.date }
    }
    func has(_ call: String) -> Bool { byCall[Parser.baseCall(call)] != nil }
}

// MARK: - ADIF

enum ADIFReader {
    static func load(path: String) throws -> [LogQSO] {
        guard !path.isEmpty, let data = FileManager.default.contents(atPath: path) else {
            throw AppError.msg(L.t("File ADIF non trovato", "ADIF file not found"))
        }
        return parse(data).compactMap(toQSO)
    }

    static func parse(_ data: Data) -> [[String: String]] {
        let b = [UInt8](data)
        var records: [[String: String]] = []
        var cur: [String: String] = [:]
        var i = 0
        while i < b.count {
            guard b[i] == 0x3C else { i += 1; continue }           // '<'
            var j = i + 1
            while j < b.count && b[j] != 0x3E { j += 1 }           // '>'
            guard j < b.count else { break }
            let tag = String(decoding: b[(i + 1)..<j], as: UTF8.self)
            let parts = tag.split(separator: ":")
            let name = parts.first.map { $0.uppercased() } ?? ""
            if name == "EOR" { if !cur.isEmpty { records.append(cur) }; cur = [:]; i = j + 1; continue }
            if name == "EOH" { cur = [:]; i = j + 1; continue }
            if parts.count >= 2, let len = Int(parts[1]) {
                let start = j + 1, end = min(start + len, b.count)
                cur[name] = String(decoding: b[start..<end], as: UTF8.self)
                i = end; continue
            }
            i = j + 1
        }
        return records
    }

    static func toQSO(_ r: [String: String]) -> LogQSO? {
        guard let call = r["CALL"]?.trimmed, !call.isEmpty,
              let ds = r["QSO_DATE"], let v = Int(ds.trimmed) else { return nil }
        var hour = 12, minute = 0
        if let t = r["TIME_ON"]?.trimmed, t.count >= 4, let tv = Int(t.prefix(4)) { hour = tv / 100; minute = tv % 100 }
        guard var date = DateUtil.make(v / 10000, (v / 100) % 100, v % 100, hour: hour) else { return nil }
        date.addTimeInterval(Double(minute * 60))
        let freq = Double(r["FREQ"] ?? "")
        return LogQSO(call: call.uppercased(), date: date,
                      band: Bands.fromLog(bandText: r["BAND"] ?? "", freq: freq),
                      mode: Modes.normalize(r["MODE"] ?? "", sub: r["SUBMODE"] ?? ""),
                      country: r["COUNTRY"] ?? "")
    }
}

// MARK: - MacLoggerDX (database SQLite)

enum MLDXReader {
    static let defaultPaths = [
        "~/Documents/MLDX_Logs/MacLoggerDX.sql",
        "~/Library/Application Support/MacLoggerDX/MacLoggerDX.sql",
        "~/Documents/MacLoggerDX.sql"
    ]

    static func autodetect() -> String? {
        let fm = FileManager.default
        for p in defaultPaths {
            let e = (p as NSString).expandingTildeInPath
            if fm.fileExists(atPath: e) { return e }
        }
        let dir = ("~/Documents/MLDX_Logs" as NSString).expandingTildeInPath
        if let f = try? fm.contentsOfDirectory(atPath: dir).first(where: { $0.hasSuffix(".sql") }) { return dir + "/" + f }
        return nil
    }

    static func load(path: String) throws -> [LogQSO] {
        let fm = FileManager.default
        let real = path.isEmpty ? (autodetect() ?? "") : (path as NSString).expandingTildeInPath
        guard !real.isEmpty, fm.fileExists(atPath: real) else {
            throw AppError.msg(L.t("Database MacLoggerDX non trovato", "MacLoggerDX database not found"))
        }
        // Lavora su una copia: nessun rischio per il log e nessun blocco con MacLoggerDX aperto
        let tmp = fm.temporaryDirectory.appendingPathComponent("qslorg-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }
        let dst = tmp.appendingPathComponent("log.sql")
        try fm.copyItem(at: URL(fileURLWithPath: real), to: dst)
        for ext in ["-wal", "-shm"] where fm.fileExists(atPath: real + ext) {
            try? fm.copyItem(at: URL(fileURLWithPath: real + ext), to: URL(fileURLWithPath: dst.path + ext))
        }

        var db: OpaquePointer?
        guard sqlite3_open_v2(dst.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else {
            throw AppError.msg(L.t("Impossibile aprire il database", "Cannot open database"))
        }
        defer { sqlite3_close(db) }

        func rows(_ sql: String) -> [[Any?]] {
            var st: OpaquePointer?
            var out: [[Any?]] = []
            guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { return [] }
            defer { sqlite3_finalize(st) }
            let n = sqlite3_column_count(st)
            while sqlite3_step(st) == SQLITE_ROW {
                var r: [Any?] = []
                for i in 0..<n {
                    switch sqlite3_column_type(st, i) {
                    case SQLITE_INTEGER: r.append(Double(sqlite3_column_int64(st, i)))
                    case SQLITE_FLOAT: r.append(sqlite3_column_double(st, i))
                    case SQLITE_TEXT:
                        if let p = sqlite3_column_text(st, i) { r.append(String(cString: p)) } else { r.append(nil) }
                    default: r.append(nil)
                    }
                }
                out.append(r)
            }
            return out
        }

        let tables = rows("SELECT name FROM sqlite_master WHERE type='table'").compactMap { $0.first as? String }
        var chosen: (String, [String])?
        for t in tables.sorted(by: >) {
            let cols = rows("PRAGMA table_info(\"\(t)\")").compactMap { $0.count > 1 ? ($0[1] as? String)?.lowercased() : nil }
            guard cols.contains("call") else { continue }
            if chosen == nil || (t.lowercased().contains("qso") && !chosen!.0.lowercased().contains("qso")) { chosen = (t, cols) }
        }
        guard let found = chosen else {
            throw AppError.msg(L.t("Tabella QSO non trovata nel database", "QSO table not found in database"))
        }
        let table = found.0, cols = found.1
        func pick(_ names: [String]) -> String? { names.first { cols.contains($0) } }
        guard let tc = pick(["qso_start", "qso_date", "start_time", "time_on", "qso_time", "date"]) else {
            throw AppError.msg(L.t("Colonna data non trovata", "Date column not found"))
        }
        let sel = ["call", tc, pick(["band_rx", "band", "band_tx"]), pick(["rx_frequency", "frequency", "tx_frequency", "freq"]),
                   pick(["mode"]), pick(["submode"]), pick(["dxcc_country", "country", "dxcc_name"])]
            .map { $0.map { "\"\($0)\"" } ?? "NULL" }.joined(separator: ",")

        return rows("SELECT \(sel) FROM \"\(table)\"").compactMap { r -> LogQSO? in
            guard let call = (r[0] as? String)?.trimmed, !call.isEmpty, let date = DateUtil.fromAny(r[1]) else { return nil }
            var freq = r[3] as? Double
            if freq == nil, let s = r[3] as? String { freq = Double(s) }
            let bandText = (r[2] as? String) ?? ""
            return LogQSO(call: call.uppercased(), date: date,
                          band: Bands.fromLog(bandText: bandText, freq: freq),
                          mode: Modes.normalize((r[4] as? String) ?? "", sub: (r[5] as? String) ?? ""),
                          country: (r[6] as? String) ?? "")
        }
    }
}
