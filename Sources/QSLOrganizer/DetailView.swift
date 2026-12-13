import SwiftUI
import AppKit

struct DetailView: View {
    @EnvironmentObject var model: AppModel
    let id: UUID
    @State private var dateText = ""

    func b<T>(_ kp: WritableKeyPath<QSLItem, T>, _ def: T) -> Binding<T> {
        Binding(get: { model.items.first(where: { $0.id == id })?[keyPath: kp] ?? def },
                set: { v in model.update(id) { $0[keyPath: kp] = v } })
    }

    var body: some View {
        if let i = model.idx(id) {
            let item = model.items[i]
            HSplitView {
                PreviewImage(url: item.url)
                    .tilt3D()
                    .padding(36)
                    .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
                    .background(AppBackground())
                    .onTapGesture(count: 2) { NSWorkspace.shared.open(item.url) }
                editor(item).frame(minWidth: 360, idealWidth: 400, maxWidth: 480)
                    .background(AppBackground())
            }
        }
    }

    struct CmpRow: Identifiable { let id: String; let ocr: String; let log: String; let state: Int }   // 0 uguale, 1 diverso, 2 manca

    func compareRows(_ it: QSLItem) -> [CmpRow] {
        let q = it.logQSO
        func st(_ a: String, _ b: String, _ eq: Bool) -> Int { (a.isEmpty || b.isEmpty) ? 2 : (eq ? 0 : 1) }
        let oc = it.ocrCall, lc = q?.call ?? ""
        let od = DateUtil.string(it.ocrDate), ld = DateUtil.string(q?.date)
        let ot = it.ocrTime, lt = q.map { DateUtil.hm.string(from: $0.date) } ?? ""
        var timeEq = false
        if let a = DateUtil.hm.date(from: ot), let b = DateUtil.hm.date(from: lt) {
            let d = abs(a.timeIntervalSince(b)); timeEq = min(d, 86400 - d) <= 5 * 60
        }
        let ob = it.ocrBand, lb = q?.band ?? ""
        let om = it.ocrMode, lm = q?.mode ?? ""
        return [
            CmpRow(id: L.t("Nominativo", "Callsign"), ocr: oc, log: lc,
                   state: st(oc, lc, LogStore.canon(Parser.baseCall(oc)) == LogStore.canon(Parser.baseCall(lc)))),
            CmpRow(id: L.t("Data", "Date"), ocr: od, log: ld, state: st(od, ld, od == ld)),
            CmpRow(id: L.t("Ora UTC", "Time UTC"), ocr: ot, log: lt, state: st(ot, lt, timeEq)),
            CmpRow(id: L.t("Banda", "Band"), ocr: ob, log: lb, state: st(ob, lb, ob == lb)),
            CmpRow(id: L.t("Modo", "Mode"), ocr: om, log: lm,
                   state: st(om, lm, om == lm || (Modes.isPhone(om) && Modes.isPhone(lm))))
        ]
    }

    func compareCard(_ it: QSLItem) -> some View {
        Card(L.t("Confronto QSL ↔ Log", "QSL ↔ Log comparison")) {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                GridRow {
                    Text("")
                    Text(L.t("QSL (OCR)", "QSL (OCR)")).font(.caption.bold()).foregroundStyle(.secondary)
                    Text("Log").font(.caption.bold()).foregroundStyle(.secondary)
                    Text("")
                }
                ForEach(compareRows(it)) { r in
                    GridRow {
                        Text(r.id).font(.callout)
                        Text(r.ocr.isEmpty ? "—" : r.ocr).font(.callout.monospaced())
                            .foregroundStyle(r.ocr.isEmpty ? .tertiary : .primary)
                        Text(r.log.isEmpty ? "—" : r.log).font(.callout.monospaced())
                            .foregroundStyle(r.log.isEmpty ? .tertiary : .primary)
                        Image(systemName: r.state == 0 ? "checkmark.circle.fill" : (r.state == 1 ? "exclamationmark.triangle.fill" : "circle.dashed"))
                            .foregroundStyle(r.state == 0 ? Color.green : (r.state == 1 ? Color.orange : Color.secondary))
                    }
                }
            }
            if it.logQSO == nil {
                Text(L.t("Nessun QSO del log corrisponde con certezza: scegline uno dall'elenco qui sotto o correggi i dati.",
                         "No log QSO matches for sure: pick one from the list below or fix the data."))
                    .font(.caption).foregroundStyle(.orange)
            }
        }
    }

    func editor(_ item: QSLItem) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    StatusIcon(status: item.displayStatus)
                    Text(item.url.lastPathComponent).font(.headline).lineLimit(2).textSelection(.enabled)
                }
                if !item.message.isEmpty {
                    Label(item.message, systemImage: item.fromLog ? "book.closed" : "info.circle")
                        .font(.callout).foregroundStyle(.secondary)
                }

                Picker("", selection: Binding(get: { item.kind }, set: { model.setKind($0, for: id) })) {
                    Text("QSL").tag(ItemKind.qsl)
                    Text(L.t("Diploma", "Award")).tag(ItemKind.award)
                }
                .pickerStyle(.segmented).labelsHidden().controlSize(.large)

                if item.kind == .award {
                    Card(L.t("Dati diploma", "Award data")) {
                        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 9) {
                            GridRow {
                                Text(L.t("Nome diploma", "Award name"))
                                TextField("Worked All Europe", text: b(\.awardName, ""))
                            }
                            GridRow {
                                Text(L.t("Data (facolt.)", "Date (optional)"))
                                TextField(L.t("AAAA-MM-GG", "YYYY-MM-DD"), text: $dateText)
                            }
                        }
                        .padding(6)
                    }
                } else {
                Card(L.t("Dati QSL", "QSL data")) {
                    Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 9) {
                        GridRow {
                            Text(L.t("Nominativo", "Callsign"))
                            HStack(spacing: 4) {
                                TextField("IK6ABC", text: b(\.call, "")).onSubmit { model.callEdited(id) }
                                Button { model.callEdited(id) } label: { Image(systemName: "magnifyingglass") }
                                    .help(L.t("Cerca nel log", "Look up in log"))
                                if item.callCandidates.count > 1 {
                                    Menu {
                                        ForEach(Array(item.callCandidates.prefix(12)), id: \.self) { c in
                                            Button(c) { model.update(id) { $0.call = c }; model.callEdited(id) }
                                        }
                                    } label: { Image(systemName: "chevron.down") }
                                    .menuStyle(.borderlessButton).frame(width: 28)
                                    .help(L.t("Altri nominativi letti sulla QSL", "Other callsigns read on the QSL"))
                                }
                            }
                        }
                        GridRow {
                            Text(L.t("Paese", "Country"))
                            HStack(spacing: 4) {
                                TextField("Italy", text: b(\.country, ""))
                                Button { model.countryFromPrefix(id) } label: { Image(systemName: "globe") }
                                    .help(L.t("Paese dal prefisso", "Country from prefix"))
                            }
                        }
                        GridRow {
                            Text(L.t("Data (UTC)", "Date (UTC)"))
                            TextField(L.t("AAAA-MM-GG", "YYYY-MM-DD"), text: $dateText)
                        }
                        GridRow {
                            Text(L.t("Banda", "Band"))
                            Picker("", selection: b(\.band, "")) {
                                Text("—").tag("")
                                ForEach(Bands.all, id: \.self) { Text($0).tag($0) }
                            }.labelsHidden()
                        }
                        GridRow {
                            Text(L.t("Modo", "Mode"))
                            HStack(spacing: 4) {
                                TextField("FT8", text: b(\.mode, ""))
                                Menu {
                                    ForEach(Modes.common, id: \.self) { m in Button(m) { model.update(id) { $0.mode = m } } }
                                } label: { Image(systemName: "chevron.down") }
                                .menuStyle(.borderlessButton).frame(width: 28)
                            }
                        }
                    }
                    .padding(6)
                }

                if item.kind == .qsl && (item.logQSO != nil || !item.ocrCall.isEmpty || item.ocrDate != nil) {
                    compareCard(item)
                }

                if !item.logMatches.isEmpty {
                    Card(L.t("QSO nel log con \(item.call)", "Log QSOs with \(item.call)")) {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(item.logMatches.prefix(25))) { q in
                                HStack {
                                    Text(DateUtil.string(q.date)).monospaced()
                                    Text(q.band).frame(width: 52, alignment: .leading)
                                    Text(q.mode).frame(width: 64, alignment: .leading)
                                    Spacer()
                                    Button(L.t("Usa", "Use")) { model.useMatch(q, for: id) }.controlSize(.small)
                                }
                                .font(.callout)
                            }
                        }
                        .padding(4)
                    }
                }
                }

                Card(L.t("Destinazione", "Destination")) {
                    Text(item.isComplete ? Organizer.relativePath(item) : L.t("Completa i campi mancanti", "Fill in the missing fields"))
                        .font(.system(.callout, design: .monospaced))
                        .foregroundStyle(item.isComplete ? .primary : .secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(4)
                }

                HStack {
                    Button { Task { await model.analyze(id) } } label: {
                        Label(L.t("Rianalizza", "Re-analyze"), systemImage: "text.viewfinder")
                    }
                    .buttonStyle(ColorButtonStyle(color: .blue))
                    Button { model.deleteManually(id) } label: {
                        Label(L.t("Cancella", "Delete"), systemImage: "trash.fill")
                    }
                    .buttonStyle(ColorButtonStyle(color: .red))
                    .keyboardShortcut(.delete, modifiers: .command)
                    .help(L.t("Sposta questa QSL nel Cestino (⌘⌫)", "Move this QSL to the Trash (⌘⌫)"))
                    Spacer()
                    Button { model.organizeOne(id) } label: {
                        Label(L.t("Organizza questa", "Organize this one"), systemImage: "tray.and.arrow.down.fill")
                    }
                        .buttonStyle(ColorButtonStyle(color: .green))
                        .disabled(!item.isComplete || item.status == .done)
                }

                DisclosureGroup(L.t("Testo letto sulla QSL (OCR)", "Text read on the QSL (OCR)")) {
                    Text(item.ocrText.isEmpty ? "—" : item.ocrText)
                        .font(.caption.monospaced()).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(16)
            .task(id: DateUtil.string(item.date)) { dateText = DateUtil.string(item.date) }
            .onChange(of: dateText) { _, v in
                if let d = DateUtil.parseYMD(v) {
                    if DateUtil.string(d) != DateUtil.string(model.items.first(where: { $0.id == id })?.date) { model.update(id) { $0.date = d; $0.hasTime = false } }
                } else if v.trimmed.isEmpty { model.update(id) { $0.date = nil } }
            }
        }
    }
}
