import Foundation
import SwiftUI
import CryptoKit

struct TreeFile { let name: String; let done: Bool }
struct TreeCat { let name: String; let files: [TreeFile] }
struct TreeCountry { let name: String; let cats: [TreeCat] }

@MainActor
final class AppModel: ObservableObject {
    @Published var items: [QSLItem] = []
    @Published var selection: UUID?
    @Published var busy = false
    @Published var progress = 0.0
    @Published var logInfo = ""
    @Published var alertText: String?
    @Published var dupGroups: [DupGroup] = []
    @Published var autoDeleted = 0          // QSL già presenti nella cartella organizzata, eliminate in automatico

    // Indice della cartella organizzata
    private var destKeys: Set<String> = []
    private var destBySize: [Int: [URL]] = [:]

    let settings = AppSettings.shared
    let log = LogStore()
    let prefixes = PrefixDB()

    func idx(_ id: UUID) -> Int? { items.firstIndex { $0.id == id } }
    func update(_ id: UUID, _ change: (inout QSLItem) -> Void) { if let i = idx(id) { change(&items[i]) } }

    var readyCount: Int { items.filter { $0.displayStatus == .ready }.count }

    private var starting = false

    func start() async {
        if starting { return }
        starting = true
        defer { starting = false }
        await reloadLog()
        scan()
        buildDestIndex()
        purgeIdenticalToDest()
        relinkWithLog()
        await analyzeAll()
    }

    /// Dopo aver (ri)caricato il log, ricollega le QSL già analizzate senza rifare l'OCR
    func relinkWithLog() {
        for i in items.indices where items[i].status == .analyzed && items[i].kind == .qsl && !items[i].ocrText.isEmpty {
            var it = items[i]
            let p = parsedFromText(it)
            if log.count > 0 {
                let ranked = rankCandidates(p.calls)
                if !ranked.isEmpty { it.callCandidates = ranked }
                if let first = ranked.first, log.has(first), !log.has(it.call) { it.call = first }
            }
            fill(&it, p)
            items[i] = it
        }
        for id in items.map(\.id) { removeIfAlreadyOrganized(id) }
    }

    // MARK: - QSL già presenti nella cartella organizzata

    static func destKey(folder: String, stem: String) -> String {
        var st = stem
        if let r = st.range(of: "_\\d+$", options: .regularExpression) { st.removeSubrange(r) }   // toglie _2, _3…
        return (folder + "/" + st).lowercased()
    }

    private var destPath: String {
        settings.destFolder.isEmpty ? "" : URL(fileURLWithPath: settings.destFolder).standardizedFileURL.path
    }

    private func isInsideDest(_ u: URL) -> Bool {
        let p = u.standardizedFileURL.path
        return !destPath.isEmpty && (p == destPath || p.hasPrefix(destPath + "/"))
    }

    func buildDestIndex() {
        destKeys = []; destBySize = [:]
        guard !destPath.isEmpty, let en = FileManager.default.enumerator(
            at: URL(fileURLWithPath: destPath), includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]) else { return }
        for case let u as URL in en where OCREngine.extensions.contains(u.pathExtension.lowercased()) {
            destKeys.insert(Self.destKey(folder: u.deletingLastPathComponent().lastPathComponent,
                                         stem: u.deletingPathExtension().lastPathComponent))
            destBySize[fileSize(u), default: []].append(u)
        }
    }

    private func addToDestIndex(_ u: URL) {
        destKeys.insert(Self.destKey(folder: u.deletingLastPathComponent().lastPathComponent,
                                     stem: u.deletingPathExtension().lastPathComponent))
        destBySize[fileSize(u), default: []].append(u)
    }

    private func existsInDest(_ it: QSLItem) -> Bool {
        guard it.isComplete else { return false }
        let folder = it.kind == .award ? Organizer.clean(settings.awardFolder) : Organizer.category(it.mode, settings)
        return destKeys.contains(Self.destKey(folder: folder, stem: Organizer.baseName(it, settings)))
    }

    private func identicalInDest(_ u: URL) -> Bool {
        guard let candidates = destBySize[fileSize(u)] else { return false }
        return candidates.contains { FileManager.default.contentsEqual(atPath: $0.path, andPath: u.path) }
    }

    /// Sposta nel Cestino la QSL della cartella controllata (mai un file della cartella organizzata)
    @discardableResult
    private func trashSource(_ id: UUID) -> Bool {
        guard let i = idx(id) else { return false }
        let u = items[i].url
        guard !isInsideDest(u) else { return false }
        do {
            try FileManager.default.trashItem(at: u, resultingItemURL: nil)
            items.remove(at: i)
            autoDeleted += 1
            if selection == id { selection = items.indices.contains(i) ? items[i].id : items.last?.id }
            return true
        } catch { return false }
    }

    /// Cancellazione manuale: la QSL selezionata va nel Cestino e si passa alla successiva
    func deleteManually(_ id: UUID) {
        guard let i = idx(id) else { return }
        let u = items[i].url
        do {
            try FileManager.default.trashItem(at: u, resultingItemURL: nil)
            items.remove(at: i)
            selection = items.indices.contains(i) ? items[i].id : items.last?.id
        } catch {
            alertText = L.t("Impossibile cancellare ", "Cannot delete ") + u.lastPathComponent + ": " + error.localizedDescription
        }
    }

    /// File identici a uno già organizzato → Cestino (prima ancora dell'analisi)
    func purgeIdenticalToDest() {
        for it in items where it.status != .done && !isInsideDest(it.url) && identicalInDest(it.url) {
            if settings.autoDeleteExisting { trashSource(it.id) }
            else if let i = idx(it.id) {
                items[i].status = .done
                items[i].message = L.t("Già presente nella cartella organizzata", "Already in the organized folder")
            }
        }
    }

    /// Stessi dati (nominativo, data, banda, modo) di una QSL già organizzata → Cestino
    func removeIfAlreadyOrganized(_ id: UUID) {
        guard let i = idx(id) else { return }
        let it = items[i]
        guard it.status == .analyzed, !isInsideDest(it.url) else { return }
        guard existsInDest(it) || identicalInDest(it.url) else { return }
        if settings.autoDeleteExisting { trashSource(id) }
        else {
            // con l'eliminazione spenta: resta in elenco, evidenziata come già organizzata
            items[i].status = .done
            items[i].message = "→ " + Organizer.relativePath(it)
        }
    }

    private var logLoading = false

    func reloadLog(forceDownload: Bool = false) async {
        // Una sola lettura del log alla volta (LoTW accetta una sola richiesta per utente)
        if logLoading { return }
        logLoading = true
        defer { logLoading = false }
        prefixes.loadCty(path: settings.ctyPath)
        let s = settings
        var sources: [[LogQSO]] = []
        var parts: [String] = []
        var errors: [String] = []
        logInfo = L.t("Caricamento log…", "Loading log…")

        func run(_ name: String, _ job: @escaping () async throws -> [LogQSO]) async {
            do {
                let q = try await Task.detached(priority: .userInitiated) { try await job() }.value
                sources.append(q); parts.append("\(name) \(q.count)")
            } catch { errors.append("\(name): \(error.localizedDescription)") }
        }
        if s.useMLDX { let p = s.mldxPath; await run("MacLoggerDX") { try MLDXReader.load(path: p) } }
        if s.useQRZ { let k = s.qrzKey; let f = forceDownload; await run("QRZ") { try await QRZReader.load(key: k, force: f) } }
        if s.useLoTW { let u = s.lotwUser, pw = s.lotwPassword, f = forceDownload
            await run("LoTW") { try await LoTWReader.load(user: u, password: pw, force: f) } }
        if s.useEQSL { let u = s.eqslUser, pw = s.eqslPassword, n = s.eqslNickname, f = forceDownload
            await run("eQSL") { try await EQSLReader.load(user: u, password: pw, nickname: n, force: f) } }
        if s.useADIF { let p = s.adifPath; await run("ADIF") { try ADIFReader.load(path: p) } }

        let merged = mergeLogs(sources)
        log.set(merged)
        if parts.isEmpty && errors.isEmpty {
            logInfo = L.t("Nessun log: solo OCR", "No log: OCR only")
        } else {
            logInfo = parts.joined(separator: " · ") + (parts.count > 1 ? " → \(merged.count) QSO" : " QSO")
        }
        if prefixes.ctyLoaded > 0 { logInfo += " · cty.dat: \(prefixes.ctyLoaded)" }
        if !errors.isEmpty {
            logInfo += "\n⚠︎ " + errors.joined(separator: " · ")
            alertText = errors.joined(separator: "\n")
        }
    }

    func refreshDownloads() async {
        await reloadLog(forceDownload: true)
        relinkWithLog()
    }

    func scan() {
        guard !settings.sourceFolder.isEmpty else { items = []; return }
        let fm = FileManager.default
        let src = URL(fileURLWithPath: settings.sourceFolder)
        let dest = settings.destFolder.isEmpty ? "" : URL(fileURLWithPath: settings.destFolder).standardizedFileURL.path
        guard let en = fm.enumerator(at: src, includingPropertiesForKeys: [.isRegularFileKey],
                                     options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { items = []; return }
        var found: [URL] = []
        for case let u as URL in en {
            let p = u.standardizedFileURL.path
            if !dest.isEmpty && (p == dest || p.hasPrefix(dest + "/")) { en.skipDescendants(); continue }
            let ext = u.pathExtension.lowercased()
            if OCREngine.extensions.contains(ext) { found.append(u) }
            else if ["php", "htm", "html", "cfm", "asp", "aspx", "jsp", "bin", "dat", "tmp", "download", ""].contains(ext),
                    ImageSniffer.detect(u) != nil { found.append(u) }      // immagini con estensione sbagliata
        }
        found.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        var existing: [String: QSLItem] = [:]
        for it in items { existing[it.url.standardizedFileURL.path] = it }
        items = found.map { existing[$0.standardizedFileURL.path] ?? QSLItem(url: $0) }
        if let s = selection, idx(s) == nil { selection = nil }
        if selection == nil { selection = items.first?.id }
    }

    func analyzeAll(force: Bool = false) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        let ids = items.filter { force ? $0.status != .done : $0.status == .pending }.map(\.id)
        for (n, id) in ids.enumerated() {
            progress = Double(n) / Double(max(ids.count, 1))
            await analyze(id)
        }
        progress = 1
    }

    func analyze(_ id: UUID) async {
        guard let i = idx(id) else { return }
        items[i].status = .analyzing
        let url = items[i].url, own = settings.ownCall
        let res: Result<[OCRLine], Error> = await Task.detached(priority: .userInitiated) {
            do { return .success(try OCREngine.recognize(url: url, own: own)) } catch { return .failure(error) }
        }.value
        guard let j = idx(id) else { return }
        var it = items[j]
        var lines: [OCRLine]
        switch res {
        case .success(let l): lines = l
        case .failure(let e):
            it.status = .error; it.message = e.localizedDescription; items[j] = it; return
        }
        // anche il nome del file può contenere dati utili (es. eQSL_IK6ABC_20261210.jpg)
        lines.append(OCRLine(text: url.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: "_", with: " "), height: 0.08))
        it.ocrText = lines.map(\.text).joined(separator: "\n")
        var p = Parser.parse(lines, own: own)
        p.calls = mergeLoose(p.calls, lines, own: own)
        if Parser.isAward(lines, own: own) {
            it.kind = .award
            it.awardName = Parser.awardName(lines, own: own)
            it.date = p.dates.first
            it.message = L.t("Riconosciuto come diploma", "Recognized as an award")
            it.status = .analyzed
            items[j] = it
            return
        }
        it.kind = .qsl
        it.callCandidates = rankCandidates(p.calls)
        it.call = it.callCandidates.first ?? ""
        fill(&it, p)
        it.status = .analyzed
        items[j] = it
        removeIfAlreadyOrganized(id)
    }

    private func parsedFromText(_ it: QSLItem) -> ParsedInfo {
        let lines = it.ocrText.components(separatedBy: "\n").map { OCRLine(text: $0, height: 0.01) }
        var p = Parser.parse(lines, own: settings.ownCall)
        p.calls = mergeLoose(p.calls, lines, own: settings.ownCall)
        return p
    }

    /// Aggiunge in testa i nominativi del log ritrovati tra le parole lette male dall'OCR
    private func mergeLoose(_ calls: [String], _ lines: [OCRLine], own: String) -> [String] {
        guard log.count > 0 else { return calls }
        let maxH = lines.map(\.height).max() ?? 0
        let ownBase = Parser.baseCall(own)
        var found: [(String, CGFloat)] = []
        for (t, h, afterDE) in Parser.looseTokens(lines) {
            guard t.count >= 4 || afterDE, h >= maxH * 0.45 || afterDE else { continue }
            guard let real = log.lookupLoose(t), real != ownBase else { continue }
            if let i = found.firstIndex(where: { $0.0 == real }) { found[i].1 += h } else { found.append((real, h + (afterDE ? 0.05 : 0))) }
        }
        let loose = found.sorted { $0.1 > $1.1 }.map(\.0)
        // i nominativi "veri" già presenti nel log hanno la precedenza solo se letti più grandi
        var out: [String] = []
        for c in loose + calls where !out.contains(c) { out.append(c) }
        return out
    }

    /// Nominativi letti: prima quelli presenti nel log (anche corretti 0/O, 1/I…), poi gli altri
    private func rankCandidates(_ calls: [String]) -> [String] {
        var inLog: [String] = [], other: [String] = []
        for c in calls {
            if let r = log.resolve(c) {
                let real = c.contains("/") && Parser.baseCall(c) == r ? c : r
                if !inLog.contains(real) { inLog.append(real) }
            } else if !other.contains(c) { other.append(c) }
        }
        return inLog + other
    }

    private func fill(_ it: inout QSLItem, _ p: ParsedInfo) {
        it.fromLog = false
        it.message = ""
        it.logQSO = nil
        // cosa dice la QSL (per il confronto con il log)
        it.ocrCall = it.call
        it.ocrDate = p.dates.first
        it.ocrTime = p.time.map { String(format: "%02d:%02d", $0.0, $0.1) } ?? ""
        it.ocrBand = p.bands.first ?? ""
        it.ocrMode = p.modes.first ?? ""

        if let r = log.resolve(it.call), Parser.baseCall(it.call) != r, !it.call.contains("/") { it.call = r }
        it.logMatches = it.call.isEmpty ? [] : log.matches(it.call)
        if let q = findInLog(it, p) {
            if it.ocrDate == nil, let wd = p.weakDates.first(where: { dayDiff($0, q.date) == 0 }) { it.ocrDate = wd }
            let read = it.ocrCall
            apply(q, to: &it)
            it.logMatches = log.matches(q.call)
            if !read.isEmpty && LogStore.canon(Parser.baseCall(read)) != LogStore.canon(Parser.baseCall(q.call)) {
                it.message = L.t("Nominativo corretto dal log: \(read) → \(q.call)", "Callsign corrected from log: \(read) → \(q.call)")
            } else if read.isEmpty {
                it.message = L.t("Trovato nel log per data, ora, banda e modo", "Found in log by date, time, band and mode")
            }
            return
        }
        it.date = p.dates.first
        it.hasTime = false
        if let d = it.date, let t = Parser.time(in: it.ocrText), let dt = DateUtil.withTime(d, t.0, t.1) {
            it.date = dt; it.hasTime = true
        }
        it.band = p.bands.first ?? ""
        it.mode = p.modes.first ?? ""
        it.country = prefixes.country(for: it.call) ?? ""
        if it.call.isEmpty {
            it.message = L.t("Nominativo non riconosciuto", "Callsign not recognized")
        } else if !it.logMatches.isEmpty, let d = p.dates.first {
            it.message = L.t("Il QSO del \(DateUtil.string(d)) con \(it.call) non è nel log: dati presi dalla QSL",
                             "QSO of \(DateUtil.string(d)) with \(it.call) is not in the log: data taken from the QSL")
        } else if it.logMatches.count > 1 {
            it.message = L.t("\(it.logMatches.count) QSO nel log con \(it.call): scegli quale",
                             "\(it.logMatches.count) QSOs in log with \(it.call): pick one")
        } else if it.logMatches.isEmpty && log.count > 0 {
            it.message = L.t("Nominativo non trovato nel log", "Callsign not found in log")
        }
    }

    private func dayDiff(_ a: Date, _ b: Date) -> Int {
        let cal = DateUtil.calendar
        return abs(cal.dateComponents([.day], from: cal.startOfDay(for: a), to: cal.startOfDay(for: b)).day ?? 99)
    }

    private func modeMatches(_ ocr: [String], _ m: String) -> Bool {
        ocr.contains(m) || (ocr.contains("SSB") && Modes.isPhone(m)) || (Modes.isPhone(m) && ocr.contains(where: Modes.isPhone))
    }

    /// Punteggio di un QSO del log rispetto a ciò che è scritto sulla QSL:
    /// nominativo → data → ora → frequenza/banda → modo
    private func score(_ q: LogQSO, call: String, _ p: ParsedInfo) -> Double {
        var s = 0.0
        let cc = LogStore.canon(Parser.baseCall(call))
        let qc = LogStore.canon(Parser.baseCall(q.call))
        var callPts = 0.0
        if !cc.isEmpty {
            let d = editDistance(cc, qc)
            callPts = d == 0 ? 100 : (d == 1 ? 60 : (d == 2 ? 25 : 0))
        }
        // parole grandi lette male (es. "PCEK" / "PCZY" per PC2K)
        for w in p.words where w.count >= 4 || w.count == qc.count {
            let d = editDistance(LogStore.canon(w), qc)
            callPts = max(callPts, d == 0 ? 90 : (d == 1 && qc.count >= 4 ? 50 : 0))
        }
        s += callPts
        let weak = p.dates.isEmpty
        let days = weak ? p.weakDates : p.dates
        if let dd = days.map({ dayDiff($0, q.date) }).min(), !(weak && dd != 0) {
            s += weak ? 45 : (dd == 0 ? 60 : (dd == 1 ? 20 : (dd <= 3 ? 0 : -40)))
            if let t = p.time {
                let mins = days.compactMap { DateUtil.withTime($0, t.0, t.1) }
                    .map { abs($0.timeIntervalSince(q.date)) / 60 }.min() ?? 9999
                s += mins <= 3 ? 60 : (mins <= 15 ? 35 : (mins <= 60 ? 10 : (mins > 180 ? -20 : 0)))
            }
        } else if let t = p.time {
            // data non letta: confronto solo l'ora del giorno
            let c = DateUtil.calendar.dateComponents([.hour, .minute], from: q.date)
            var diff = abs((c.hour ?? 0) * 60 + (c.minute ?? 0) - (t.0 * 60 + t.1))
            diff = min(diff, 1440 - diff)
            s += diff <= 3 ? 40 : (diff <= 15 ? 20 : 0)
        }
        if !p.bands.isEmpty { s += p.bands.contains(q.band) ? 30 : -30 }
        if !p.modes.isEmpty { s += modeMatches(p.modes, q.mode) ? 15 : -10 }
        return s
    }

    /// Cerca il QSO nel log: tra quelli con lo stesso nominativo e tra quelli dello stesso giorno
    private func findInLog(_ it: QSLItem, _ p: ParsedInfo) -> LogQSO? {
        guard log.count > 0 else { return nil }
        var cands: [UUID: LogQSO] = [:]
        let exact = it.call.isEmpty ? [] : log.matches(it.call)
        for q in exact { cands[q.id] = q }
        for d in p.dates { for off in [-86400.0, 0, 86400] { for q in log.qsos(onDay: d.addingTimeInterval(off)) { cands[q.id] = q } } }
        guard !cands.isEmpty else { return nil }
        let scored = cands.values.map { ($0, score($0, call: it.call, p)) }.sorted { $0.1 > $1.1 }
        let best = scored[0]

        // Un solo QSO con quel nominativo e nessun dato della QSL che lo contraddica
        if exact.count == 1, best.0.id == exact[0].id {
            let dateOK = p.dates.isEmpty || p.dates.contains { dayDiff($0, best.0.date) <= 3 }
            let bandOK = p.bands.isEmpty || p.bands.contains(best.0.band)
            if dateOK && bandOK { return best.0 }
        }
        guard best.1 >= 130 else { return nil }
        if scored.count > 1 && best.1 - scored[1].1 < 20 { return nil }     // troppo incerto: scegli a mano
        return best.0
    }

    private func apply(_ q: LogQSO, to it: inout QSLItem) {
        it.logQSO = q
        it.call = q.call
        it.date = q.date
        it.hasTime = true
        it.band = q.band
        it.mode = q.mode
        it.country = q.country.isEmpty ? (prefixes.country(for: q.call) ?? "") : prefixes.normalizeCountry(q.country)
        it.fromLog = true
        it.message = L.t("Dati presi dal log", "Data taken from log")
    }

    func setKind(_ kind: ItemKind, for id: UUID) {
        guard let i = idx(id) else { return }
        var it = items[i]
        it.kind = kind
        if kind == .award {
            if it.awardName.isEmpty {
                it.awardName = Parser.awardName(it.ocrText.components(separatedBy: "\n").map { OCRLine(text: $0, height: 0.01) },
                                                own: settings.ownCall)
            }
            it.message = ""
        } else {
            if it.call.isEmpty {
                let p = parsedFromText(it)
                it.callCandidates = rankCandidates(p.calls)
                it.call = it.callCandidates.first ?? ""
            }
            fill(&it, parsedFromText(it))
        }
        if it.status != .done && it.status != .pending { it.status = .analyzed }
        items[i] = it
    }

    func callEdited(_ id: UUID) {
        guard let i = idx(id) else { return }
        var it = items[i]
        it.call = it.call.uppercased().trimmed
        fill(&it, parsedFromText(it))
        if it.status != .done { it.status = .analyzed }
        items[i] = it
    }

    func useMatch(_ q: LogQSO, for id: UUID) {
        update(id) { apply(q, to: &$0); if $0.status != .done { $0.status = .analyzed } }
    }

    func countryFromPrefix(_ id: UUID) {
        update(id) { $0.country = prefixes.country(for: $0.call) ?? $0.country }
    }

    @Published var lastAction = ""

    /// Organizza una sola QSL (dal pannello), ricarica l'elenco e passa alla prossima da sistemare
    func organizeOne(_ id: UUID) {
        guard let i = idx(id) else { return }
        let it = items[i]
        guard it.isComplete, it.status != .done else { return }
        do {
            let target = try Organizer.perform(it, settings: settings)
            addToDestIndex(target)
            items[i].status = .done
            items[i].message = "→ " + Organizer.relativePath(it)
            if settings.operation == .move { items[i].url = target }
            lastAction = "✓ " + Organizer.relativePath(it)
        } catch {
            alertText = "\(it.url.lastPathComponent): \(error.localizedDescription)"
            return
        }
        // ricarica la cartella
        scan()
        // prossima QSL ancora da sistemare (dalla stessa posizione in giù, poi dall'inizio)
        let start = min(i, max(items.count - 1, 0))
        let order = Array(items.indices[start...]) + Array(items.indices[..<start])
        selection = order.map { items[$0] }.first { $0.status != .done }?.id ?? items.first?.id
    }

    func organizeReady() { organize(items.filter { $0.displayStatus == .ready }.map(\.id)) }

    func organize(_ ids: [UUID]) {
        var ok = 0, skipped = 0
        var errors: [String] = []
        for id in ids {
            guard let i = idx(id) else { continue }
            let it = items[i]
            guard it.isComplete, it.status != .done else { skipped += 1; continue }
            do {
                let target = try Organizer.perform(it, settings: settings)
                addToDestIndex(target)
                items[i].status = .done
                items[i].message = "→ " + Organizer.relativePath(it)
                if settings.operation == .move { items[i].url = target }
                ok += 1
            } catch {
                errors.append("\(it.url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        var msg = L.t("QSL organizzate: \(ok)", "QSLs organized: \(ok)")
        if skipped > 0 { msg += "\n" + L.t("Saltate (incomplete o già fatte): \(skipped)", "Skipped (incomplete or done): \(skipped)") }
        if !errors.isEmpty { msg += "\n\n" + errors.prefix(10).joined(separator: "\n") }
        alertText = msg
    }

    // MARK: - Duplicati

    func fileSize(_ u: URL) -> Int { (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 }

    func findDuplicates() async {
        guard !busy else { return }
        busy = true; progress = 0
        defer { busy = false }
        let files = items.map { ($0.id, $0.url) }
        let hashes: [UUID: String] = await Task.detached(priority: .userInitiated) {
            var h: [UUID: String] = [:]
            for (id, u) in files {
                if let d = try? Data(contentsOf: u, options: .mappedIfSafe) {
                    h[id] = SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined()
                }
            }
            return h
        }.value

        // union-find
        var parent: [UUID: UUID] = [:]
        for it in items { parent[it.id] = it.id }
        func root(_ x: UUID) -> UUID { var r = x; while parent[r]! != r { r = parent[r]! }; return r }
        func join(_ a: UUID, _ b: UUID) { let ra = root(a), rb = root(b); if ra != rb { parent[rb] = ra } }

        // 1) file identici
        var byHash: [String: [UUID]] = [:]
        for (id, h) in hashes { byHash[h, default: []].append(id) }
        for ids in byHash.values where ids.count > 1 { for x in ids.dropFirst() { join(ids[0], x) } }

        // 2) stesso QSO: nominativo + banda + modo, orario entro la tolleranza
        let tol = Double(max(settings.dupMinutes, 0) * 60)
        var byQSO: [String: [QSLItem]] = [:]
        for it in items where it.kind == .qsl && it.hasTime && it.date != nil && !it.call.isEmpty && !it.band.isEmpty {
            byQSO["\(Parser.baseCall(it.call))|\(it.band)|\(Modes.isPhone(it.mode) ? "SSB" : it.mode.uppercased())", default: []].append(it)
        }
        for list in byQSO.values where list.count > 1 {
            let s = list.sorted { $0.date! < $1.date! }
            for i in 1..<s.count where s[i].date!.timeIntervalSince(s[i - 1].date!) <= tol { join(s[i - 1].id, s[i].id) }
        }

        var groups: [UUID: [UUID]] = [:]
        for it in items { groups[root(it.id), default: []].append(it.id) }
        dupGroups = groups.values.filter { $0.count > 1 }.map { ids in
            let keep = ids.max { a, b in
                let ua = items[idx(a)!].url, ub = items[idx(b)!].url
                let sa = fileSize(ua), sb = fileSize(ub)
                return sa != sb ? sa < sb : ua.lastPathComponent > ub.lastPathComponent
            }!
            let hs = Set(ids.compactMap { hashes[$0] })
            return DupGroup(itemIDs: ids, keep: keep, identical: hs.count == 1 && ids.allSatisfy { hashes[$0] != nil })
        }
        .sorted { (items[idx($0.keep)!].url.lastPathComponent) < (items[idx($1.keep)!].url.lastPathComponent) }
        progress = 1
    }

    var duplicatesToDelete: Int { dupGroups.reduce(0) { $0 + $1.itemIDs.count - 1 } }

    /// Sposta nel Cestino tutti i file dei gruppi tranne quello da tenere
    func trashDuplicates() {
        var ok = 0
        var errors: [String] = []
        for g in dupGroups {
            for id in g.itemIDs where id != g.keep {
                guard let i = idx(id) else { continue }
                let u = items[i].url
                do {
                    try FileManager.default.trashItem(at: u, resultingItemURL: nil)
                    items.remove(at: i)
                    ok += 1
                } catch { errors.append("\(u.lastPathComponent): \(error.localizedDescription)") }
            }
        }
        dupGroups = []
        if let s = selection, idx(s) == nil { selection = items.first?.id }
        var msg = L.t("Duplicati spostati nel Cestino: \(ok)", "Duplicates moved to Trash: \(ok)")
        if !errors.isEmpty { msg += "\n\n" + errors.prefix(10).joined(separator: "\n") }
        alertText = msg
    }

    func tree() -> [TreeCountry] {
        var map: [String: [String: [TreeFile]]] = [:]
        for it in items where it.isComplete {
            let parts = Organizer.relativePath(it).components(separatedBy: "/")
            if parts.count == 3 {
                map[parts[0], default: [:]][parts[1], default: []].append(TreeFile(name: parts[2], done: it.status == .done))
            } else if parts.count == 2 {
                map[parts[0], default: [:]]["", default: []].append(TreeFile(name: parts[1], done: it.status == .done))
            }
        }
        return map.keys.sorted().map { c in
            TreeCountry(name: c, cats: map[c]!.keys.sorted().map { k in
                TreeCat(name: k, files: map[c]![k]!.sorted { $0.name < $1.name })
            })
        }
    }
}
