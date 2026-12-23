import SwiftUI
import AppKit

// MARK: - Types

enum SIDomain: CaseIterable, Identifiable {
    case userAgent, globalAgent, globalDaemon
    var id: Self { self }

    var title: String {
        switch self {
        case .userAgent: return "Kullanıcı Başlatıcıları (~/Library/LaunchAgents)"
        case .globalAgent: return "Sistem Başlatıcıları (/Library/LaunchAgents)"
        case .globalDaemon: return "Sistem Servisleri (/Library/LaunchDaemons)"
        }
    }

    var directory: URL {
        switch self {
        case .userAgent: return URL.library("LaunchAgents")
        case .globalAgent: return URL(fileURLWithPath: "/Library/LaunchAgents")
        case .globalDaemon: return URL(fileURLWithPath: "/Library/LaunchDaemons")
        }
    }
}

struct SIItem: Identifiable, Hashable {
    let plist: URL
    let label: String
    let program: String?
    let disabledKey: Bool
    let domain: SIDomain
    var loaded: Bool
    let broken: Bool
    var id: String { plist.path }
}

// MARK: - Model

@MainActor
final class StartupItemsModel: ObservableObject {
    @Published var items: [SIItem] = []
    @Published var loading = false
    @Published var busyID: String?
    @Published var message: String?

    func items(in d: SIDomain) -> [SIItem] {
        items.filter { $0.domain == d }.sorted { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending }
    }

    func load() {
        guard !loading else { return }
        loading = true
        Task {
            let result = await Task.detached(priority: .userInitiated) { StartupItemsModel.scan() }.value
            items = result
            loading = false
        }
    }

    nonisolated static func loadedLabels() -> Set<String> {
        let (_, out) = run("/bin/launchctl", ["list"])
        var set = Set<String>()
        for line in out.split(separator: "\n").dropFirst() {
            let cols = line.split(separator: "\t")
            if cols.count >= 3 { set.insert(String(cols[2])) }
        }
        return set
    }

    nonisolated static func scan() -> [SIItem] {
        let loaded = loadedLabels()
        var out: [SIItem] = []
        for d in SIDomain.allCases {
            for url in FileUtils.children(of: d.directory) where url.pathExtension == "plist" {
                guard let dict = NSDictionary(contentsOf: url) as? [String: Any] else { continue }
                let label = (dict["Label"] as? String) ?? url.deletingPathExtension().lastPathComponent
                var program = dict["Program"] as? String
                if program == nil, let args = dict["ProgramArguments"] as? [String] { program = args.first }
                let disabled = (dict["Disabled"] as? Bool) ?? false
                var broken = false
                if let p = program, p.hasPrefix("/") { broken = !FileManager.default.fileExists(atPath: p) }
                out.append(SIItem(plist: url, label: label, program: program, disabledKey: disabled,
                                  domain: d, loaded: loaded.contains(label), broken: broken))
            }
        }
        return out
    }

    nonisolated static func run(_ path: String, _ args: [String]) -> (Int32, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return (-1, error.localizedDescription) }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    }

    func setLoaded(_ item: SIItem, on: Bool) {
        guard item.domain == .userAgent, busyID == nil else { return }
        busyID = item.id
        message = nil
        let plist = item.plist.path
        let uid = getuid()
        Task {
            let (status, out) = await Task.detached(priority: .userInitiated) { () -> (Int32, String) in
                StartupItemsModel.run("/bin/launchctl", [on ? "bootstrap" : "bootout", "gui/\(uid)", plist])
            }.value
            if status != 0 {
                let t = out.trimmingCharacters(in: .whitespacesAndNewlines)
                message = "\(item.label): işlem başarısız (\(status)). \(t)"
            }
            let loaded = await Task.detached { StartupItemsModel.loadedLabels() }.value
            for i in items.indices { items[i].loaded = loaded.contains(items[i].label) }
            busyID = nil
        }
    }

    func delete(_ item: SIItem) async {
        guard item.domain == .userAgent, item.broken else { return }
        let plist = item.plist.path
        let uid = getuid()
        _ = await Task.detached { StartupItemsModel.run("/bin/launchctl", ["bootout", "gui/\(uid)", plist]) }.value
        let (_, fails) = await CleanEngine.shared.delete(urls: [item.plist])
        if fails == 0 {
            items.removeAll { $0.id == item.id }
            message = "\(item.label) silindi."
        } else {
            message = "\(item.label) silinemedi."
        }
    }
}

// MARK: - View

private extension SIItem {
    var programText: String { program ?? "" }
    var locationTitle: String {
        switch domain {
        case .userAgent: return "Kullanıcı"
        case .globalAgent: return "Sistem"
        case .globalDaemon: return "Sistem (Servis)"
        }
    }
    var statusTitle: String { broken ? "Bozuk" : (loaded ? "Çalışıyor" : "Yüklü değil") }
}

struct StartupItemsView: View {
    @StateObject private var model = StartupItemsModel()
    @ObservedObject private var settings = AppSettings.shared
    @State private var pendingDelete: SIItem?
    @State private var selection = Set<String>()
    @State private var sortOrder: [KeyPathComparator<SIItem>] = [KeyPathComparator(\SIItem.label)]

    private var rows: [SIItem] { model.items.sorted(using: sortOrder) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            loginItemsPanel
            if let m = model.message {
                Label(m, systemImage: "info.circle").font(.callout).foregroundStyle(.secondary)
            }
            if model.loading && model.items.isEmpty {
                ProgressView("Başlangıç öğeleri okunuyor…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.items.isEmpty {
                ContentUnavailableView("Başlangıç öğesi yok", systemImage: "power", description: Text("Arka planda başlayan bir başlatıcı bulunamadı."))
            } else {
                table
            }
        }
        .padding(KTTheme.pagePadding)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { model.load() } label: { Label("Yenile", systemImage: "arrow.clockwise") }
                    .onReceive(NotificationCenter.default.publisher(for: .ktAnalyze)) { _ in model.load() }
                    .help("Listeyi yenile (⌘R)")
                    .disabled(model.loading)
            }
        }
        .task { model.load() }
        .confirmationDialog("Bozuk öğe silinsin mi?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible, presenting: pendingDelete) { item in
            Button(settings.permanentDelete ? "Kalıcı Olarak Sil" : "Çöp Kutusu'na Taşı", role: .destructive) {
                Task { await model.delete(item) }
            }
            Button("Vazgeç", role: .cancel) {}
        } message: { item in
            Text("\(item.plist.lastPathComponent) · 1 öğe. " + (settings.permanentDelete
                 ? "Kalıcı olarak silinecek ve geri alınamaz."
                 : "Çöp Kutusu'na taşınacak."))
        }
    }

    private var loginItemsPanel: some View {
        HStack(spacing: 12) {
            Image(systemName: "info.circle.fill").font(.title3).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text("Oturum açma öğeleri Sistem Ayarları'ndan yönetilir").fontWeight(.medium)
                Text("Bu listede yalnızca arka plan başlatıcıları gösterilir. Yalnızca kullanıcı başlatıcıları değiştirilebilir.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Giriş Öğeleri Ayarları…") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
        .ktPanel(padding: 14)
    }

    private var table: some View {
        Table(rows, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("Etkin") { item in
                if item.domain == .userAgent {
                    if model.busyID == item.id {
                        ProgressView().controlSize(.small)
                    } else {
                        Toggle("Etkin", isOn: Binding(get: { item.loaded }, set: { model.setLoaded(item, on: $0) }))
                            .labelsHidden().toggleStyle(.switch).controlSize(.small)
                    }
                } else {
                    Image(systemName: "lock").foregroundStyle(.tertiary).help("Salt okunur")
                }
            }
            .width(50)
            TableColumn("Ad", value: \.label) { item in
                HStack(spacing: 6) {
                    Text(item.label).lineLimit(1).truncationMode(.middle)
                    if item.disabledKey { Text("Devre dışı").font(.caption).foregroundStyle(.tertiary) }
                }
            }
            .width(min: 160, ideal: 260)
            TableColumn("Program", value: \.programText) { item in
                Text(item.program ?? "Belirtilmemiş")
                    .font(.callout).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
                    .help(item.program ?? "")
            }
            .width(min: 160, ideal: 320)
            TableColumn("Konum", value: \.locationTitle) { item in
                Text(item.locationTitle).foregroundStyle(.secondary).help(item.plist.deletingLastPathComponent().path)
            }
            .width(min: 90, ideal: 110)
            TableColumn("Durum", value: \.statusTitle) { item in
                Text(item.statusTitle)
                    .foregroundStyle(item.broken ? AnyShapeStyle(KTTheme.warning) : AnyShapeStyle(.secondary))
                    .fontWeight(item.broken ? .medium : .regular)
            }
            .width(min: 80, ideal: 100)
        }
        .contextMenu(forSelectionType: String.self) { ids in
            let items = model.items.filter { ids.contains($0.id) }
            if !items.isEmpty {
                Button("Finder'da Göster") { NSWorkspace.shared.activateFileViewerSelecting(items.map(\.plist)) }
                Button("Yolu Kopyala") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(items.map { $0.plist.path }.joined(separator: "\n"), forType: .string)
                }
                if items.count == 1, let it = items.first, it.broken, it.domain == .userAgent {
                    Divider()
                    Button("Sil…", role: .destructive) { pendingDelete = it }
                }
            }
        } primaryAction: { ids in
            if let it = model.items.first(where: { ids.contains($0.id) }) { FileUtils.revealInFinder(it.plist) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(KTTheme.hairline.opacity(0.7), lineWidth: 0.5))
    }
}
