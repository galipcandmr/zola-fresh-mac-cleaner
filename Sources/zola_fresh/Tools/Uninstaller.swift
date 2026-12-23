import SwiftUI
import AppKit
import CoreServices

// MARK: - Types

struct UninstApp: Identifiable, Hashable {
    let url: URL
    let name: String
    let altName: String?
    let bundleID: String?
    let version: String?
    var id: String { url.path }
}

struct UninstLeftover: Identifiable, Hashable {
    let url: URL
    let size: Int64
    var id: String { url.path }
}

enum UninstSort: String, CaseIterable, Identifiable {
    case name = "Ad"
    case size = "Boyut"
    var id: String { rawValue }
}

// MARK: - Model

@MainActor
final class UninstallerModel: ObservableObject {
    @Published var apps: [UninstApp] = []
    @Published var sizes: [String: Int64] = [:]
    @Published var lastUsed: [String: Date] = [:]
    @Published var search = ""
    @Published var sort: UninstSort = .name
    @Published var selectedID: String? {
        didSet { if oldValue != selectedID { selectionChanged() } }
    }
    @Published var leftovers: [UninstLeftover] = []
    @Published var checked: Set<String> = []
    @Published var loading = false
    @Published var searchingLeftovers = false
    @Published var working = false
    @Published var message: String?

    private var sizeTask: Task<Void, Never>?
    private var leftoverTask: Task<Void, Never>?

    var selectedApp: UninstApp? { apps.first { $0.id == selectedID } }

    var filtered: [UninstApp] {
        let q = search.trimmingCharacters(in: .whitespaces)
        var list = apps
        if !q.isEmpty {
            list = list.filter {
                $0.name.localizedCaseInsensitiveContains(q) || ($0.bundleID ?? "").localizedCaseInsensitiveContains(q)
            }
        }
        switch sort {
        case .name:
            return list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .size:
            return list.sorted { (sizes[$0.id] ?? -1) > (sizes[$1.id] ?? -1) }
        }
    }

    /// Reason why the app cannot be uninstalled right now (nil = fine).
    func blockedReason(_ app: UninstApp) -> String? {
        if let bid = app.bundleID, bid == Bundle.main.bundleIdentifier {
            return "Bu uygulamanın kendisi burada kaldırılamaz."
        }
        if app.url.path == Bundle.main.bundleURL.path {
            return "Bu uygulamanın kendisi burada kaldırılamaz."
        }
        if let bid = app.bundleID, FileUtils.isAppRunning(bundleID: bid) {
            return "\(app.name) şu anda çalışıyor. Kaldırmadan önce uygulamadan çıkış yapın."
        }
        return nil
    }

    var checkedURLs: [URL] {
        guard let app = selectedApp else { return [] }
        var urls: [URL] = []
        if checked.contains(app.id) { urls.append(app.url) }
        urls += leftovers.filter { checked.contains($0.id) }.map(\.url)
        return urls
    }

    var checkedSize: Int64 {
        guard let app = selectedApp else { return 0 }
        var total: Int64 = 0
        if checked.contains(app.id) { total += sizes[app.id] ?? 0 }
        total += leftovers.filter { checked.contains($0.id) }.reduce(0) { $0 + $1.size }
        return total
    }

    // MARK: Loading

    func load() {
        guard !loading, apps.isEmpty else { return }
        loading = true
        Task {
            let found = await Task.detached(priority: .userInitiated) { UninstallerModel.scanApps() }.value
            apps = found
            loading = false
            computeSizes(found)
        }
    }

    func reload() {
        sizeTask?.cancel()
        apps = []
        sizes = [:]
        lastUsed = [:]
        selectedID = nil
        load()
    }

    nonisolated static func scanApps() -> [UninstApp] {
        let roots = [URL(fileURLWithPath: "/Applications"),
                     URL.home.appendingPathComponent("Applications")]
        var out: [UninstApp] = []
        var seen = Set<String>()

        func add(_ url: URL) {
            let resolved = url.resolvingSymlinksInPath()
            if resolved.path.hasPrefix("/System") { return }
            guard seen.insert(resolved.path).inserted else { return }
            let bundle = Bundle(url: url)
            let info = bundle?.infoDictionary ?? [:]
            let bid = info["CFBundleIdentifier"] as? String
            if let bid, bid.hasPrefix("com.apple.") { return }
            let fileName = url.deletingPathExtension().lastPathComponent
            let alt = (info["CFBundleName"] as? String) ?? (info["CFBundleDisplayName"] as? String)
            let ver = info["CFBundleShortVersionString"] as? String
            out.append(UninstApp(url: url, name: fileName, altName: alt == fileName ? nil : alt, bundleID: bid, version: ver))
        }

        for root in roots {
            for child in FileUtils.children(of: root) {
                if child.pathExtension == "app" {
                    add(child)
                } else if FileUtils.isDirectory(child), !child.lastPathComponent.hasPrefix(".") {
                    for sub in FileUtils.children(of: child) where sub.pathExtension == "app" { add(sub) }
                }
            }
        }
        return out
    }

    nonisolated static func lastUsedDate(_ url: URL) -> Date? {
        guard let item = MDItemCreateWithURL(nil, url as CFURL) else { return nil }
        return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
    }

    private func computeSizes(_ list: [UninstApp]) {
        sizeTask?.cancel()
        sizeTask = Task {
            for app in list {
                if Task.isCancelled { break }
                let u = app.url
                let (s, d) = await Task.detached(priority: .utility) {
                    (FileUtils.size(of: u), UninstallerModel.lastUsedDate(u))
                }.value
                sizes[app.id] = s
                if let d { lastUsed[app.id] = d }
            }
        }
    }

    // MARK: Leftovers

    private func selectionChanged() {
        leftoverTask?.cancel()
        leftovers = []
        message = nil
        guard let app = selectedApp else { checked = []; searchingLeftovers = false; return }
        checked = [app.id]
        searchingLeftovers = true
        let myID = app.id
        leftoverTask = Task {
            let found = await Task.detached(priority: .userInitiated) { UninstallerModel.findLeftovers(for: app) }.value
            guard !Task.isCancelled, selectedID == myID else { return }
            leftovers = found
            checked = Set([app.id] + found.map(\.id))
            searchingLeftovers = false
        }
    }

    nonisolated static func findLeftovers(for app: UninstApp) -> [UninstLeftover] {
        let fm = FileManager.default
        var names: [String] = []
        for n in [app.name, app.altName] {
            if let n, n.count >= 4, !names.contains(n) { names.append(n) }
        }
        let bid: String? = {
            guard let b = app.bundleID, b.count >= 4, b.contains("."), !b.hasPrefix("com.apple.") else { return nil }
            return b
        }()
        if bid == nil && names.isEmpty { return [] }

        var candidates: [URL] = []
        func add(_ sub: String, _ file: String) {
            candidates.append(URL.library(sub).appendingPathComponent(file))
        }

        if let bid {
            add("Application Support", bid)
            add("Caches", bid)
            add("Preferences", "\(bid).plist")
            add("Containers", bid)
            add("Saved Application State", "\(bid).savedState")
            add("Logs", bid)
            add("HTTPStorages", bid)
            add("HTTPStorages", "\(bid).binarycookies")
            add("WebKit", bid)
            add("Cookies", "\(bid).binarycookies")

            for child in FileUtils.children(of: URL.library("Group Containers")) {
                let n = child.lastPathComponent
                if n == bid || n.hasSuffix("." + bid) { candidates.append(child) }
            }
            // LaunchAgents whose file name or Label matches the bundle id
            for plist in FileUtils.children(of: URL.library("LaunchAgents")) where plist.pathExtension == "plist" {
                let base = plist.deletingPathExtension().lastPathComponent
                var match = base == bid || base.hasPrefix(bid + ".")
                if !match, let d = NSDictionary(contentsOf: plist), let label = d["Label"] as? String {
                    match = label == bid || label.hasPrefix(bid + ".")
                }
                if match { candidates.append(plist) }
            }
        }
        for n in names {
            add("Application Support", n)
            add("Caches", n)
            add("Logs", n)
        }

        var seen = Set<String>()
        var out: [UninstLeftover] = []
        for c in candidates {
            guard fm.fileExists(atPath: c.path), seen.insert(c.path).inserted else { continue }
            if c.path == app.url.path { continue }
            let s = FileUtils.size(of: c)
            out.append(UninstLeftover(url: c, size: s))
        }
        return out.sorted { $0.size > $1.size }
    }

    // MARK: Uninstall

    func uninstall() async {
        guard let app = selectedApp, blockedReason(app) == nil, !working else { return }
        let urls = checkedURLs
        guard !urls.isEmpty else { return }
        working = true
        var sz: [URL: Int64] = [:]
        if let s = sizes[app.id] { sz[app.url] = s }
        for l in leftovers { sz[l.url] = l.size }
        let (freed, fails) = await CleanEngine.shared.delete(urls: urls, sizes: sz)
        working = false
        var msg = "\(freed.formattedBytes) boşaltıldı."
        if fails > 0 { msg += " \(fails) öğe silinemedi (izin gerekebilir)." }
        if !FileUtils.exists(app.url) {
            apps.removeAll { $0.id == app.id }
            selectedID = nil
        } else {
            selectionChanged()
        }
        message = msg
    }
}

// MARK: - View

private func leftoverCategory(_ url: URL) -> String {
    let p = url.path
    if p.contains("/Application Support/") { return "Uygulama Desteği" }
    if p.contains("/Caches/") { return "Önbellek" }
    if p.contains("/Preferences/") { return "Tercihler" }
    if p.contains("/Group Containers/") || p.contains("/Containers/") { return "Kapsayıcılar" }
    if p.contains("/Logs/") { return "Günlükler" }
    if p.contains("/Saved Application State/") { return "Kayıtlı Durum" }
    if p.contains("/LaunchAgents/") { return "Başlatıcılar" }
    return "Diğer"
}

struct UninstallerView: View {
    @StateObject private var model = UninstallerModel()
    @ObservedObject private var settings = AppSettings.shared
    @State private var confirm = false

    var body: some View {
        HSplitView {
            listPane.frame(minWidth: 260, idealWidth: 320, maxWidth: 420)
            detailPane.frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
        }
        .searchable(text: $model.search, placement: .toolbar, prompt: "Uygulama ara")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    Picker("Sırala", selection: $model.sort) {
                        ForEach(UninstSort.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label("Sırala", systemImage: "arrow.up.arrow.down")
                }
                .help("Sırala")
                Button { model.reload() } label: { Label("Yenile", systemImage: "arrow.clockwise") }
                    .onReceive(NotificationCenter.default.publisher(for: .ktAnalyze)) { _ in model.reload() }
                    .help("Uygulama listesini yenile (⌘R)")
                    .disabled(model.loading)
            }
        }
        .task { model.load() }
        .confirmationDialog(confirmTitle, isPresented: $confirm, titleVisibility: .visible) {
            Button(settings.permanentDelete ? "Kalıcı Olarak Sil" : "Çöp Kutusu'na Taşı", role: .destructive) {
                Task { await model.uninstall() }
            }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            let n = model.checkedURLs.count
            let s = model.checkedSize.formattedBytes
            Text(settings.permanentDelete
                 ? "\(n) öğe · \(s) kalıcı olarak silinecek. Bu işlem geri alınamaz."
                 : "\(n) öğe · \(s) Çöp Kutusu'na taşınacak.")
        }
    }

    private var confirmTitle: String { "\(model.selectedApp?.name ?? "Uygulama") kaldırılsın mı?" }

    // MARK: Left

    @ViewBuilder
    private var listPane: some View {
        if model.loading {
            ProgressView("Uygulamalar taranıyor…").frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.filtered.isEmpty {
            if model.search.isEmpty {
                ContentUnavailableView("Uygulama bulunamadı", systemImage: "app.dashed")
            } else {
                ContentUnavailableView.search(text: model.search)
            }
        } else {
            List(model.filtered, selection: $model.selectedID) { app in
                HStack(spacing: 10) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                        .resizable().frame(width: 24, height: 24)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(app.name).lineLimit(1)
                        if let v = app.version { Text(v).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    Spacer(minLength: 6)
                    if let s = model.sizes[app.id] {
                        Text(s.formattedBytes).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                    } else {
                        ProgressView().controlSize(.mini)
                    }
                }
                .tag(app.id)
                .contextMenu {
                    Button("Finder'da Göster") { FileUtils.revealInFinder(app.url) }
                    Button("Yolu Kopyala") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(app.url.path, forType: .string)
                    }
                }
            }
            .listStyle(.inset)
        }
    }

    // MARK: Right

    @ViewBuilder
    private var detailPane: some View {
        if let app = model.selectedApp {
            VStack(alignment: .leading, spacing: 16) {
                header(app)
                if let reason = model.blockedReason(app) {
                    Label(reason, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout).foregroundStyle(KTTheme.warning)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(KTTheme.warning.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                if let m = model.message {
                    Label(m, systemImage: "checkmark.circle.fill")
                        .font(.callout).foregroundStyle(.secondary)
                        .symbolRenderingMode(.multicolor)
                }
                KTSectionHeader("Kaldırılacak Öğeler") {
                    if model.searchingLeftovers { ProgressView().controlSize(.small) }
                }
                itemList(app)
                footer(app)
            }
            .padding(KTTheme.pagePadding)
            .id(app.id)
        } else {
            ContentUnavailableView("Bir uygulama seçin", systemImage: "trash.square",
                                   description: Text("Uygulama ve artık dosyaları birlikte kaldırılır."))
        }
    }

    private func header(_ app: UninstApp) -> some View {
        HStack(alignment: .center, spacing: 16) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                .resizable().frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 3) {
                Text(app.name).font(.title2.weight(.semibold))
                if let v = app.version { Text("Sürüm \(v)").font(.callout).foregroundStyle(.secondary) }
                if let b = app.bundleID { Text(b).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
                HStack(spacing: 10) {
                    if let s = model.sizes[app.id] { Text(s.formattedBytes).monospacedDigit() }
                    if let d = model.lastUsed[app.id] {
                        Text("Son kullanım: \(d.formatted(date: .abbreviated, time: .omitted))")
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Finder'da Göster") { FileUtils.revealInFinder(app.url) }
        }
    }

    private func checkBinding(_ id: String) -> Binding<Bool> {
        Binding(get: { model.checked.contains(id) },
                set: { on in if on { model.checked.insert(id) } else { model.checked.remove(id) } })
    }

    private func itemRow(id: String, icon: NSImage?, symbol: String, title: String, subtitle: String, size: Int64, url: URL) -> some View {
        HStack(spacing: 10) {
            Toggle(title, isOn: checkBinding(id)).toggleStyle(.checkbox).labelsHidden()
            if let icon { Image(nsImage: icon).resizable().frame(width: 18, height: 18) }
            else { Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 18) }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).lineLimit(1).truncationMode(.middle)
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            Text(size.formattedBytes).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
        }
        .contextMenu {
            Button("Finder'da Göster") { FileUtils.revealInFinder(url) }
            Button("Yolu Kopyala") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(url.path, forType: .string)
            }
        }
    }

    private func itemList(_ app: UninstApp) -> some View {
        let grouped = Dictionary(grouping: model.leftovers) { leftoverCategory($0.url) }
        let titles = grouped.keys.sorted { (grouped[$0]!.reduce(0) { $0 + $1.size }) > (grouped[$1]!.reduce(0) { $0 + $1.size }) }
        return List {
            Section("Uygulama") {
                itemRow(id: app.id, icon: NSWorkspace.shared.icon(forFile: app.url.path), symbol: "app",
                        title: app.url.lastPathComponent, subtitle: app.url.deletingLastPathComponent().path,
                        size: model.sizes[app.id] ?? 0, url: app.url)
            }
            if !model.searchingLeftovers && model.leftovers.isEmpty {
                Section("Artık Dosyalar") {
                    Text("Artık dosya bulunamadı.").foregroundStyle(.secondary)
                }
            }
            ForEach(titles, id: \.self) { t in
                Section(t) {
                    ForEach(grouped[t] ?? []) { l in
                        itemRow(id: l.id, icon: nil, symbol: FileUtils.isDirectory(l.url) ? "folder" : "doc",
                                title: l.url.lastPathComponent,
                                subtitle: l.url.deletingLastPathComponent().path.replacingOccurrences(of: URL.home.path, with: "~"),
                                size: l.size, url: l.url)
                    }
                }
            }
        }
        .listStyle(.inset(alternatesRowBackgrounds: true))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(KTTheme.hairline.opacity(0.7), lineWidth: 0.5))
    }

    private func footer(_ app: UninstApp) -> some View {
        HStack(spacing: 12) {
            Text("\(model.checkedURLs.count) öğe · \(model.checkedSize.formattedBytes) seçili")
                .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                .contentTransition(.numericText())
            Spacer()
            if model.working { ProgressView().controlSize(.small) }
            Button(role: .destructive) { confirm = true } label: { Text("Kaldır…") }
                .buttonStyle(.borderedProminent).tint(KTTheme.danger)
                .onReceive(NotificationCenter.default.publisher(for: .ktClean)) { _ in confirm = true }
                .disabled(model.blockedReason(app) != nil || model.checkedURLs.isEmpty || model.working)
        }
    }
}
