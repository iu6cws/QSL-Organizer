import SwiftUI
import AppKit

struct DuplicatesView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var confirm = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "doc.on.doc").font(.title2)
                VStack(alignment: .leading) {
                    Text(L.t("Controllo duplicati", "Duplicate check")).font(.headline)
                    Text(L.t("File identici, oppure stesso nominativo, banda e modo con orario entro \(model.settings.dupMinutes) min",
                             "Identical files, or same callsign, band and mode within \(model.settings.dupMinutes) min"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if !model.dupGroups.isEmpty {
                HStack {
                    Text(L.t("\(model.dupGroups.count) gruppi · \(model.duplicatesToDelete) file da eliminare",
                             "\(model.dupGroups.count) groups · \(model.duplicatesToDelete) files to delete"))
                        .font(.title3.weight(.semibold))
                    Spacer()
                    Button(role: .destructive) { confirm = true } label: {
                        Label(L.t("Sposta nel Cestino i duplicati", "Move duplicates to Trash"), systemImage: "trash")
                    }
                    .buttonStyle(ColorButtonStyle(color: .red))
                }
            }
            if model.dupGroups.isEmpty {
                Spacer()
                HStack { Spacer(); Label(L.t("Nessun duplicato trovato", "No duplicates found"), systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.green).font(.title3); Spacer() }
                Text(L.t("Suggerimento: prima premi \"Analizza tutte\", così il controllo usa anche nominativo e orario del QSO.",
                         "Tip: run \"Analyze all\" first, so the check can also use callsign and QSO time."))
                    .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                Spacer()
            } else {
                Text(L.t("Clicca sulla QSL da tenere (verde). Le altre vanno nel Cestino.",
                         "Click the QSL to keep (green). The others go to the Trash."))
                    .font(.callout)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach($model.dupGroups) { $g in
                            Card(g.identical ? L.t("File identici", "Identical files") : L.t("Stesso QSO", "Same QSO")) {
                                ScrollView(.horizontal) {
                                    LazyHStack(alignment: .top, spacing: 12) {
                                        ForEach(g.itemIDs, id: \.self) { id in
                                            if let i = model.idx(id) {
                                                DupCard(item: model.items[i], keep: g.keep == id,
                                                        size: model.fileSize(model.items[i].url))
                                                    .onTapGesture { g.keep = id }
                                            }
                                        }
                                    }
                                    .padding(6)
                                }
                            }
                        }
                    }
                }
            }
            HStack {
                Text("Made with AI Claude by IU6CWS").font(.caption).foregroundStyle(.tertiary)
                Spacer()
                Button(L.t("Chiudi", "Close")) { dismiss() }
                Button(L.t("Sposta nel Cestino \(model.duplicatesToDelete) duplicati", "Move \(model.duplicatesToDelete) duplicates to Trash"),
                       role: .destructive) { confirm = true }
                    .buttonStyle(ColorButtonStyle(color: .red))
                    .disabled(model.duplicatesToDelete == 0)
            }
        }
        .padding(18)
        .background(AppBackground())
        .frame(minWidth: 900, idealWidth: 1000, minHeight: 680, idealHeight: 760)
        .confirmationDialog(L.t("Spostare \(model.duplicatesToDelete) file nel Cestino?", "Move \(model.duplicatesToDelete) files to the Trash?"),
                            isPresented: $confirm) {
            Button(L.t("Sposta nel Cestino", "Move to Trash"), role: .destructive) { model.trashDuplicates(); dismiss() }
            Button(L.t("Annulla", "Cancel"), role: .cancel) {}
        } message: {
            Text(L.t("Potrai recuperarli dal Cestino del Finder.", "You can restore them from the Finder Trash."))
        }
    }
}

struct DupCard: View {
    let item: QSLItem
    let keep: Bool
    let size: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            PreviewImage(url: item.url, maxPixel: 320)
                .frame(width: 200, height: 130)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            HStack(spacing: 4) {
                Image(systemName: keep ? "checkmark.circle.fill" : "trash")
                    .foregroundStyle(keep ? .green : .red)
                Text(keep ? L.t("Tieni", "Keep") : L.t("Cestino", "Trash")).font(.caption.bold())
            }
            Text(item.url.lastPathComponent).font(.caption).lineLimit(1).truncationMode(.middle)
            Text(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)).font(.caption2).foregroundStyle(.secondary)
            if !item.call.isEmpty {
                Text("\(item.call) \(item.band) \(item.mode)").font(.caption2.monospaced())
                Text(item.hasTime ? (item.date.map { DateUtil.ymdhm.string(from: $0) } ?? "") + " UTC" : DateUtil.string(item.date))
                    .font(.caption2.monospaced()).foregroundStyle(.secondary)
            }
        }
        .frame(width: 200)
        .padding(8)
        .glassCard(radius: 12)
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(keep ? Color.green : Color.red.opacity(0.5), lineWidth: keep ? 3 : 1))
        .scaleEffect(keep ? 1.0 : 0.96)
        .animation(.spring(response: 0.3, dampingFraction: 0.65), value: keep)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { NSWorkspace.shared.open(item.url) }
    }
}
