import SwiftUI
import AppKit

struct ContentView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var settings = AppSettings.shared
    @State private var showSetup = false
    @State private var showTree = false
    @State private var confirmOrganize = false
    @State private var showDups = false

    var body: some View {
        VStack(spacing: 0) {
            actionBar
                .zIndex(1)
            mainSplit
        }
        .navigationTitle("QSL Organizer")
        .disabled(model.busy && model.items.isEmpty)
        .sheet(isPresented: $showSetup) { SetupView(isSheet: true).environmentObject(model).frame(width: 700, height: 780) }
        .sheet(isPresented: $showDups) { DuplicatesView().environmentObject(model) }
        .sheet(isPresented: $showTree) { TreePreview().environmentObject(model) }
        .confirmationDialog(
            settings.operation == .copy
                ? L.t("Copiare \(model.readyCount) QSL nella cartella organizzata?", "Copy \(model.readyCount) QSLs to the organized folder?")
                : L.t("Spostare \(model.readyCount) QSL nella cartella organizzata?", "Move \(model.readyCount) QSLs to the organized folder?"),
            isPresented: $confirmOrganize) {
            Button(L.t("Organizza", "Organize")) { model.organizeReady() }
            Button(L.t("Annulla", "Cancel"), role: .cancel) {}
        }
        .alert("QSL Organizer", isPresented: Binding(get: { model.alertText != nil }, set: { if !$0 { model.alertText = nil } })) {
            Button("OK") {}
        } message: { Text(model.alertText ?? "") }
        .onAppear {
            if settings.sourceFolder.isEmpty || settings.destFolder.isEmpty { showSetup = true }
            else if model.items.isEmpty { Task { await model.start() } }
        }
    }

    var mainSplit: some View {
        NavigationSplitView {
            List(selection: $model.selection) {
                ForEach(model.items) { item in
                    ItemRow(item: item).tag(item.id)
                }
            }
            .navigationSplitViewColumnWidth(min: 290, ideal: 350)
            .overlay {
                if model.items.isEmpty {
                    Text(settings.sourceFolder.isEmpty
                         ? L.t("Imposta le cartelle nel Setup", "Set the folders in Setup")
                         : L.t("Nessuna QSL nella cartella", "No QSLs in the folder"))
                        .foregroundStyle(.secondary)
                }
            }
            .safeAreaInset(edge: .bottom) { footer }
        } detail: {
            if let id = model.selection, model.idx(id) != nil {
                DetailView(id: id).id(id)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "rectangle.stack.badge.person.crop").font(.system(size: 48)).foregroundStyle(.secondary)
                    Text(L.t("Seleziona una QSL", "Select a QSL")).foregroundStyle(.secondary)
                }
            }
        }
    }

    var actionBar: some View {
        HStack(spacing: 8) {
            Button { model.scan() } label: { Label(L.t("Ricarica", "Reload"), systemImage: "arrow.clockwise") }
                .buttonStyle(ColorButtonStyle(color: .teal))
            Button { Task { await model.analyzeAll(force: true) } } label: {
                Label(L.t("Analizza tutte", "Analyze all"), systemImage: "text.viewfinder")
            }
            .buttonStyle(ColorButtonStyle(color: .blue))
            .disabled(model.busy || model.items.isEmpty)
            Button { Task { await model.findDuplicates(); showDups = true } } label: {
                Label(L.t("Duplicati", "Duplicates"), systemImage: "doc.on.doc.fill")
            }
            .buttonStyle(ColorButtonStyle(color: .orange))
            .disabled(model.busy || model.items.isEmpty)
            Button { showTree = true } label: { Label(L.t("Struttura", "Structure"), systemImage: "folder.fill") }
                .buttonStyle(ColorButtonStyle(color: .purple))
            Spacer()
            if model.busy {
                ProgressView(value: model.progress).frame(width: 140)
            }
            Button { confirmOrganize = true } label: {
                Label(L.t("Organizza pronte (\(model.readyCount))", "Organize ready (\(model.readyCount))"),
                      systemImage: "tray.and.arrow.down.fill")
            }
            .buttonStyle(ColorButtonStyle(color: .green))
            .disabled(model.readyCount == 0 || model.busy)
            CoffeeButton()
            Button { showSetup = true } label: { Label("Setup", systemImage: "gearshape.fill") }
                .buttonStyle(ColorButtonStyle(color: .gray))
        }
        .labelStyle(.titleAndIcon)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .padding(.bottom, 3)
        .background(.ultraThinMaterial)
        .overlay(alignment: .bottom) {
            LinearGradient(colors: [.blue.opacity(0.5), .purple.opacity(0.5), .pink.opacity(0.4)],
                           startPoint: .leading, endPoint: .trailing).frame(height: 1.5)
        }
        .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
    }

    var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            if model.busy { ProgressView(value: model.progress).progressViewStyle(.linear) }
            HStack {
                StatusOrb(color: .green, size: 12)
                Text("\(model.readyCount)").font(.system(.title3, design: .rounded).weight(.bold))
                Text("/ \(model.items.count) " + L.t("pronte", "ready")).font(.callout).foregroundStyle(.secondary)
                let doneCount = model.items.filter { $0.status == .done }.count
                if doneCount > 0 {
                    StatusOrb(color: .green, size: 10).padding(.leading, 6)
                    Text("\(doneCount) " + L.t("organizzate", "organized")).font(.caption.weight(.semibold)).foregroundStyle(.green)
                }
                Spacer()
                Text(settings.operation == .copy ? L.t("Copia", "Copy") : L.t("Sposta", "Move"))
                    .font(.caption).padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(settings.operation == .copy ? Color.blue.opacity(0.15) : Color.orange.opacity(0.2)))
            }
            if !model.lastAction.isEmpty {
                Text(model.lastAction).font(.caption.weight(.medium)).foregroundStyle(.green).lineLimit(1).truncationMode(.middle)
            }
            if model.autoDeleted > 0 {
                Label(L.t("Già organizzate, spostate nel Cestino: \(model.autoDeleted)", "Already organized, moved to Trash: \(model.autoDeleted)"),
                      systemImage: "trash.fill")
                    .font(.caption.weight(.medium)).foregroundStyle(.orange)
            }
            Text(model.logInfo).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            Text("Made with AI Claude by IU6CWS").font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(10)
        .glassCard(radius: 12)
        .padding(8)
    }
}

struct StatusIcon: View {
    let status: ItemStatus
    var body: some View {
        switch status {
        case .analyzing: ProgressView().controlSize(.small).frame(width: 16, height: 16)
        case .ready: StatusOrb(color: .green)
        case .incomplete: StatusOrb(color: .orange)
        case .done: StatusOrb(color: .mint)
        case .error: StatusOrb(color: .red)
        default: StatusOrb(color: .gray, size: 11)
        }
    }
}

struct ItemRow: View {
    let item: QSLItem
    var done: Bool { item.status == .done }

    var body: some View {
        HStack(spacing: 8) {
            StatusIcon(status: item.displayStatus).frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.url.lastPathComponent).font(.callout.weight(done ? .semibold : .regular))
                        .lineLimit(1).truncationMode(.middle)
                    if done {
                        Text(L.t("✓ Organizzata", "✓ Organized"))
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Capsule().fill(LinearGradient(colors: [.green.mix(.white, 0.2), .green.mix(.black, 0.2)],
                                                                      startPoint: .top, endPoint: .bottom)))
                            .shadow(color: .green.opacity(0.4), radius: 2, y: 1)
                    }
                }
                Text(subtitle).font(.caption.monospaced())
                    .foregroundStyle(done ? AnyShapeStyle(Color.green.mix(.black, 0.25)) : AnyShapeStyle(.secondary))
                    .lineLimit(1).truncationMode(.middle)
            }
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 6)
        .background {
            if done {
                RoundedRectangle(cornerRadius: 8)
                    .fill(LinearGradient(colors: [.green.opacity(0.22), .green.opacity(0.10)], startPoint: .leading, endPoint: .trailing))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.green.opacity(0.55), lineWidth: 1))
            }
        }
    }

    var subtitle: String {
        if done { return item.message.isEmpty ? (item.isComplete ? "→ " + Organizer.relativePath(item) : "") : item.message }
        if item.isComplete { return Organizer.relativePath(item) }
        if !item.message.isEmpty { return item.message }
        return item.status == .pending ? L.t("da analizzare", "to analyze") : "—"
    }
}

struct PreviewImage: View {
    let url: URL
    var maxPixel: Int = 1400
    @State private var image: NSImage?

    init(url: URL, maxPixel: Int = 1400) {
        self.url = url
        self.maxPixel = maxPixel
        _image = State(initialValue: ImageCache.shared.get(url, maxPixel))
    }

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: maxPixel > 500 ? 10 : 6))
                    .overlay(RoundedRectangle(cornerRadius: maxPixel > 500 ? 10 : 6).strokeBorder(.white.opacity(0.35), lineWidth: 1))
            }
            else { ProgressView().controlSize(maxPixel > 500 ? .regular : .small) }
        }
        .task(id: url) {
            if let c = ImageCache.shared.get(url, maxPixel) { image = c; return }
            let u = url, mp = maxPixel
            let img = await Task.detached(priority: mp > 500 ? .userInitiated : .utility) { OCREngine.previewImage(u, maxPixel: mp) }.value
            if !Task.isCancelled { image = img }
        }
    }
}

