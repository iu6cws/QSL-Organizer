import SwiftUI
import AppKit

enum Panels {
    @MainActor static func choose(folder: Bool, start: String) -> String? {
        let p = NSOpenPanel()
        p.canChooseDirectories = folder
        p.canChooseFiles = !folder
        p.canCreateDirectories = folder
        p.allowsMultipleSelection = false
        if !start.isEmpty {
            let u = URL(fileURLWithPath: start)
            p.directoryURL = folder ? u : u.deletingLastPathComponent()
        }
        return p.runModal() == .OK ? p.url?.path : nil
    }
}

struct PathRow: View {
    let title: String
    @Binding var path: String
    let folder: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
            HStack {
                TextField("", text: $path).textFieldStyle(.roundedBorder).font(.system(.caption, design: .monospaced))
                Button(L.t("Scegli…", "Choose…")) { if let p = Panels.choose(folder: folder, start: path) { path = p } }
            }
        }
    }
}

struct SetupView: View {
    var isSheet = true
    var cacheInfo: String {
        let f = DateFormatter(); f.dateStyle = .short; f.timeStyle = .short
        let q = LogCache.age("qrz").map { "QRZ " + f.string(from: $0) } ?? ""
        let l = LogCache.age("lotw").map { "LoTW " + f.string(from: $0) } ?? ""
        let e = LogCache.age("eqsl").map { "eQSL " + f.string(from: $0) } ?? ""
        let t = [q, l, e].filter { !$0.isEmpty }.joined(separator: " · ")
        return t.isEmpty ? L.t("Download alla prossima apertura (poi aggiornato ogni 24 ore)", "Downloaded on next load (then refreshed every 24 hours)")
                         : L.t("Ultimo download: ", "Last download: ") + t
    }
    @EnvironmentObject var model: AppModel
    @ObservedObject var s = AppSettings.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section(L.t("Cartelle", "Folders")) {
                    PathRow(title: L.t("Cartella con le QSL ricevute da sistemare", "Folder with received QSLs to sort"),
                            path: $s.sourceFolder, folder: true)
                    PathRow(title: L.t("Cartella dove salvare le QSL organizzate", "Folder for the organized QSLs"),
                            path: $s.destFolder, folder: true)
                    Toggle(isOn: $s.autoDeleteExisting) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L.t("Elimina dalla cartella controllata le QSL già presenti in quella organizzata",
                                     "Delete from the checked folder the QSLs already in the organized folder"))
                            Text(L.t("Stesso file o stessi dati (nominativo, data, banda, modo). Vanno nel Cestino.",
                                     "Same file or same data (callsign, date, band, mode). They go to the Trash."))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Picker(L.t("Operazione", "Operation"), selection: $s.operation) {
                        Text(L.t("Copia (originali intatti)", "Copy (keep originals)")).tag(FileOperation.copy)
                        Text(L.t("Sposta", "Move")).tag(FileOperation.move)
                    }
                    .pickerStyle(.segmented)
                }
                Section(L.t("Stazione", "Station")) {
                    TextField(L.t("Mio nominativo (ignorato sulle QSL)", "My callsign (ignored on QSLs)"), text: $s.ownCall)
                }
                Section(L.t("Log per completare data, banda e modo (si possono usare insieme)",
                            "Logs used to fill date, band and mode (can be combined)")) {
                    Toggle("MacLoggerDX", isOn: $s.useMLDX)
                    if s.useMLDX {
                        PathRow(title: L.t("Database MacLoggerDX (.sql) – vuoto = automatico", "MacLoggerDX database (.sql) – empty = automatic"),
                                path: $s.mldxPath, folder: false)
                        Button(L.t("Trova automaticamente", "Auto-detect")) { if let p = MLDXReader.autodetect() { s.mldxPath = p } }
                    }
                    Toggle("QRZ.com Logbook", isOn: $s.useQRZ)
                    if s.useQRZ {
                        SecureField(L.t("Chiave API del logbook QRZ", "QRZ logbook API key"), text: $s.qrzKey)
                        Text(L.t("La trovi su QRZ.com → Logbook → Settings → API Key (serve l'abbonamento XML). Salvata nel Portachiavi.",
                                 "Find it on QRZ.com → Logbook → Settings → API Key (XML subscription required). Stored in Keychain."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Toggle("LoTW (ARRL Logbook of the World)", isOn: $s.useLoTW)
                    if s.useLoTW {
                        TextField(L.t("Utente LoTW", "LoTW user"), text: $s.lotwUser)
                        SecureField(L.t("Password del sito LoTW", "LoTW website password"), text: $s.lotwPassword)
                        Text(L.t("Password del sito lotw.arrl.org (non quella del certificato TQSL). Salvata nel Portachiavi.",
                                 "Password of the lotw.arrl.org website (not the TQSL certificate one). Stored in Keychain."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Toggle("eQSL.cc", isOn: $s.useEQSL)
                    if s.useEQSL {
                        TextField(L.t("Utente eQSL", "eQSL user"), text: $s.eqslUser)
                        SecureField(L.t("Password eQSL", "eQSL password"), text: $s.eqslPassword)
                        TextField(L.t("QTH Nickname (facoltativo, se hai più profili)", "QTH Nickname (optional, if you have several)"),
                                  text: $s.eqslNickname)
                        Text(L.t("Scarica la inbox: le eQSL ricevute. Password salvata nel Portachiavi.",
                                 "Downloads the inbox: the eQSLs you received. Password stored in Keychain."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if s.useQRZ || s.useLoTW || s.useEQSL {
                        HStack {
                            Text(cacheInfo).font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Button(L.t("Scarica di nuovo ora", "Download again now")) { Task { await model.refreshDownloads() } }
                        }
                    }
                    Toggle(L.t("File ADIF", "ADIF file"), isOn: $s.useADIF)
                    if s.useADIF {
                        PathRow(title: L.t("File ADIF (.adi / .adif)", "ADIF file (.adi / .adif)"), path: $s.adifPath, folder: false)
                    }
                    PathRow(title: L.t("cty.dat (opzionale, nomi paesi DXCC completi)", "cty.dat (optional, full DXCC country names)"),
                            path: $s.ctyPath, folder: false)
                }
                Section(L.t("Nomi cartelle e file", "Folder and file names")) {
                    TextField(L.t("Cartella fonia", "Phone folder"), text: $s.phoneFolder)
                    TextField(L.t("Cartella CW", "CW folder"), text: $s.cwFolder)
                    TextField(L.t("Cartella digitali", "Digital folder"), text: $s.digiFolder)
                    TextField(L.t("Cartella diplomi", "Awards folder"), text: $s.awardFolder)
                    Toggle(L.t("Aggiungi il modo al nome per i modi digitali", "Append mode to the name for digital modes"), isOn: $s.appendDigiMode)
                    LabeledContent(L.t("Esempio", "Example")) {
                        Text("Italy/\(s.digiFolder)/IU0XYZ_2026-12-11_20m\(s.appendDigiMode ? "_FT8" : "").png")
                            .font(.system(.callout, design: .monospaced))
                    }
                    LabeledContent(L.t("Diploma", "Award")) {
                        Text("\(s.awardFolder)/Worked All Europe_2026-11-30.jpg")
                            .font(.system(.callout, design: .monospaced))
                    }
                }
                Section(L.t("Duplicati", "Duplicates")) {
                    Stepper(value: $s.dupMinutes, in: 0...30) {
                        Text(L.t("Stesso QSO se l'orario differisce al massimo di \(s.dupMinutes) min",
                                 "Same QSO if time differs by at most \(s.dupMinutes) min"))
                    }
                    Text(L.t("I file con contenuto identico sono sempre duplicati.", "Files with identical content are always duplicates."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section(L.t("Lingua", "Language")) {
                    Toggle("English", isOn: $s.english)
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background(AppBackground())

            HStack {
                Text("Made with AI Claude by IU6CWS").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if isSheet { Button(L.t("Chiudi", "Close")) { dismiss() } }
                Button {
                    if isSheet { dismiss() }
                    Task { await model.start() }
                } label: { Label(L.t("Salva e carica", "Save and load"), systemImage: "checkmark.circle.fill") }
                .buttonStyle(ColorButtonStyle(color: .green))
                .keyboardShortcut(.defaultAction)
                .disabled(s.sourceFolder.isEmpty || s.destFolder.isEmpty)
            }
            .padding(14)
        }
    }
}

struct TreePreview: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    func row(_ text: String, _ icon: String, _ color: Color, _ level: Int, done: Bool = false) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).foregroundStyle(color)
            Text(text)
            if done { Image(systemName: "checkmark").foregroundStyle(.green).font(.caption) }
        }
        .padding(.leading, CGFloat(level) * 22)
    }

    var body: some View {
        let tree = model.tree()
        let root = URL(fileURLWithPath: model.settings.destFolder).lastPathComponent
        VStack(alignment: .leading, spacing: 10) {
            Text(L.t("Struttura della cartella organizzata", "Organized folder structure")).font(.headline)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    row(root + "/", "folder.fill", .yellow, 0)
                    ForEach(tree, id: \.name) { c in
                        row(c.name + "/", "folder.fill", .yellow, 1)
                        ForEach(c.cats, id: \.name) { cat in
                            if !cat.name.isEmpty { row(cat.name + "/", "folder.fill", .yellow, 2) }
                            ForEach(cat.files, id: \.name) { f in
                                row(f.name, f.name.hasSuffix(".pdf") ? "doc.richtext" : "photo", .green, cat.name.isEmpty ? 2 : 3, done: f.done)
                            }
                        }
                    }
                    if tree.isEmpty { Text(L.t("Nessuna QSL pronta", "No QSLs ready")).foregroundStyle(.secondary).padding(.top) }
                }
                .font(.system(.body, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Text(L.t("✓ = già salvata", "✓ = already saved")).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(L.t("Apri cartella", "Open folder")) {
                    NSWorkspace.shared.open(URL(fileURLWithPath: model.settings.destFolder))
                }
                .disabled(model.settings.destFolder.isEmpty)
                Button("OK") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .background(AppBackground())
        .frame(width: 640, height: 540)
    }
}
