import SwiftUI
import AppKit
import CryptoKit

// MARK: - Types

enum LFCategory: String, CaseIterable, Identifiable {
    case video = "Video"
    case audio = "Ses"
    case image = "Görsel"
    case archive = "Arşiv"
    case diskImage = "Disk İmajı"
    case other = "Diğer"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .video: return "film.fill"
        case .audio: return "waveform"
        case .image: return "photo.fill"
        case .archive: return "archivebox.fill"
        case .diskImage: return "opticaldiscdrive.fill"
        case .other: return "doc.fill"
        }
    }

    static func of(ext: String) -> LFCategory {
        switch ext.lowercased() {
        case "mov", "mp4", "m4v", "mxf", "r3d", "braw", "prores", "avi", "mkv", "webm", "mts", "m2ts",
             "ari", "arx", "crm", "mpg", "mpeg", "wmv", "flv", "vob", "dnxhd", "cine", "mjpeg", "3gp":
            return .video
        case "wav", "aif", "aiff", "mp3", "m4a", "flac", "aac", "ogg", "caf", "wma", "bwf":
            return .audio
        case "jpg", "jpeg", "png", "tif", "tiff", "psd", "psb", "heic", "raw", "cr2", "cr3", "arw", "nef",
             "exr", "dpx", "ai", "indd", "gif", "bmp", "dng", "orf", "rw2":
            return .image
        case "zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz", "zst", "pkg":
            return .archive
        case "dmg", "iso", "img", "sparseimage", "toast", "vmdk", "vdi", "qcow2", "vhd", "cdr":
            return .diskImage
        default:
            return .other
        }
    }
}

struct LFFile: Identifiable, Hashable {
    let url: URL
    let size: Int64        // allocated bytes
    let logical: Int64     // logical bytes
    let modified: Date?
    let category: LFCategory

    var id: String { url.path }
    var name: String { url.lastPathComponent }
    var folder: String { (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath }
    var modifiedSort: Date { modified ?? .distantPast }
}

struct LFDupGroup: Identifiable {
    let files: [LFFile]    // sorted oldest first
    var id: String { files.first?.id ?? UUID().uuidString }
    var logical: Int64 { files.first?.logical ?? 0 }
    var wasted: Int64 { files.dropFirst().reduce(0) { $0 + $1.size } }
}

enum LFMinSize: Int64, CaseIterable, Identifiable {
    case mb100 = 104_857_600
    case mb500 = 524_288_000
    case gb1 = 1_073_741_824
    case gb5 = 5_368_709_120
    var id: Int64 { rawValue }
    var title: String {
        switch self {
        case .mb100: return "100 MB"
        case .mb500: return "500 MB"
        case .gb1: return "1 GB"
        case .gb5: return "5 GB"
        }
    }
}

enum LFMode: String, CaseIterable, Identifiable {
    case large = "Büyük Dosyalar"
    case duplicates = "Kopya Dosyalar"
    var id: String { rawValue }
}

// MARK: - Model

@MainActor
final class LargeFilesModel: ObservableObject {
    @Published var root: URL = URL.home
    @Published var minSize: LFMinSize = .gb1
    @Published var mode: LFMode = .large
    @Published var category: LFCategory? = nil

    @Published var files: [LFFile] = []
    @Published var checked: Set<String> = []

    @Published var scanning = false
    @Published var scannedCount = 0
    @Published var currentPath = ""
    @Published var didScan = false

    @Published var dupGroups: [LFDupGroup] = []
    @Published var dupChecked: Set<String> = []
    @Published var findingDups = false
    @Published var dupsComputed = false
    @Published var dupStatus = ""

    @Published var deleting = false
    @Published var message: String?
    @Published var volumes: [VolumeInfo] = []

    private var scanTask: Task<Void, Never>?
    private var dupTask: Task<Void, Never>?

    var rootTitle: String {
        if root.path == URL.home.path { return "Ev Klasörü" }
        if let v = volumes.first(where: { $0.url.path == root.path }) { return v.name }
        return root.lastPathComponent.isEmpty ? root.path : root.lastPathComponent
    }

    var visibleFiles: [LFFile] {
        guard let c = category else { return files }
        return files.filter { $0.category == c }
    }

    func count(for c: LFCategory) -> Int { files.filter { $0.category == c }.count }

    var selectedFiles: [LFFile] {
        switch mode {
        case .large:
            return files.filter { checked.contains($0.id) }
        case .duplicates:
            return dupGroups.flatMap(\.files).filter { dupChecked.contains($0.id) }
        }
    }

    func refreshVolumes() { volumes = VolumeInfo.mounted() }

    func chooseFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.allowsMultipleSelection = false
        p.prompt = "Seç"
        if p.runModal() == .OK, let u = p.url { root = u }
    }

    // MARK: Scan

    func startScan() {
        guard !scanning else { return }
        files = []
        checked = []
        dupGroups = []
        dupChecked = []
        dupsComputed = false
        scannedCount = 0
        currentPath = root.path
        message = nil
        scanning = true
        didScan = true
        let root = self.root
        let minBytes = minSize.rawValue
        scanTask = Task.detached(priority: .userInitiated) { [weak self] in
            LargeFilesModel.walk(root: root, minBytes: minBytes, isCancelled: { Task.isCancelled }) { batch, url, n in
                let path = url.path
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.apply(batch, path: path, count: n) }
                }
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.finishScan() }
            }
        }
    }

    func cancelScan() {
        scanTask?.cancel()
        dupTask?.cancel()
    }

    private func apply(_ batch: [LFFile], path: String, count: Int) {
        files.append(contentsOf: batch)
        scannedCount = count
        currentPath = path
    }

    private func finishScan() {
        scanning = false
        currentPath = ""
        files.sort { $0.size > $1.size }
        if mode == .duplicates { findDuplicates() }
    }

    nonisolated static func walk(root: URL,
                                 minBytes: Int64,
                                 isCancelled: () -> Bool,
                                 emit: ([LFFile], URL, Int) -> Void) {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .totalFileAllocatedSizeKey,
                                      .fileAllocatedSizeKey, .fileSizeKey, .contentModificationDateKey]
        guard let en = FileManager.default.enumerator(at: root,
                                                      includingPropertiesForKeys: keys,
                                                      options: [.skipsPackageDescendants, .skipsHiddenFiles],
                                                      errorHandler: { _, _ in true }) else { return }
        let libPath = URL.library().path
        let skipTop: Set<String> = ["System", "Library", "private", "usr", "bin", "sbin", "cores", "dev", "Volumes", "opt", "etc", "var", "tmp"]
        let rootIsSlash = root.path == "/"
        var buffer: [LFFile] = []
        var scanned = 0
        var last = Date()
        var lastURL = root
        while let obj = en.nextObject() {
            if isCancelled() { break }
            guard let url = obj as? URL else { continue }
            scanned += 1
            lastURL = url
            if scanned & 63 == 0, Date().timeIntervalSince(last) > 0.25 {
                emit(buffer, url, scanned)
                buffer.removeAll(keepingCapacity: true)
                last = Date()
            }
            guard let rv = try? url.resourceValues(forKeys: Set(keys)) else { continue }
            if rv.isDirectory == true {
                if url.path == libPath { en.skipDescendants(); continue }
                if rootIsSlash && en.level == 1 && skipTop.contains(url.lastPathComponent) { en.skipDescendants() }
                continue
            }
            guard rv.isRegularFile == true else { continue }
            let size = Int64(rv.totalFileAllocatedSize ?? rv.fileAllocatedSize ?? 0)
            guard size >= minBytes else { continue }
            let logical = Int64(rv.fileSize ?? Int(size))
            buffer.append(LFFile(url: url, size: size, logical: logical,
                                 modified: rv.contentModificationDate,
                                 category: LFCategory.of(ext: url.pathExtension)))
        }
        emit(buffer, lastURL, scanned)
    }

    // MARK: Duplicates

    func findDuplicates() {
        guard !findingDups, !scanning, !files.isEmpty else { return }
        findingDups = true
        dupStatus = "Aynı boyutlu dosyalar karşılaştırılıyor…"
        let input = files
        dupTask = Task.detached(priority: .userInitiated) { [weak self] in
            let groups = LargeFilesModel.computeDuplicates(input, isCancelled: { Task.isCancelled }) { text in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.dupStatus = text }
                }
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.finishDups(groups) }
            }
        }
    }

    private func finishDups(_ groups: [LFDupGroup]) {
        dupGroups = groups
        dupChecked = Set(groups.flatMap { $0.files.dropFirst().map(\.id) })   // keep the oldest
        findingDups = false
        dupsComputed = true
        dupStatus = ""
    }

    nonisolated static let chunk = 1_048_576

    nonisolated static func computeDuplicates(_ files: [LFFile],
                                              isCancelled: () -> Bool,
                                              progress: (String) -> Void) -> [LFDupGroup] {
        var bySize: [Int64: [LFFile]] = [:]
        for f in files { bySize[f.logical, default: []].append(f) }
        let candidates = bySize.values.filter { $0.count > 1 }
        var groups: [LFDupGroup] = []
        var done = 0
        for list in candidates {
            if isCancelled() { break }
            done += 1
            progress("Doğrulanıyor: \(done)/\(candidates.count)")
            var byPartial: [String: [LFFile]] = [:]
            for f in list {
                if let h = partialHash(f.url, size: f.logical) { byPartial[h, default: []].append(f) }
            }
            for (_, l2) in byPartial where l2.count > 1 {
                if (l2.first?.logical ?? 0) <= Int64(chunk * 2) {
                    groups.append(LFDupGroup(files: l2.sorted { $0.modifiedSort < $1.modifiedSort }))
                    continue
                }
                var byFull: [String: [LFFile]] = [:]
                for f in l2 {
                    if isCancelled() { break }
                    if let h = fullHash(f.url, isCancelled: isCancelled) { byFull[h, default: []].append(f) }
                }
                for (_, l3) in byFull where l3.count > 1 {
                    groups.append(LFDupGroup(files: l3.sorted { $0.modifiedSort < $1.modifiedSort }))
                }
            }
        }
        return groups.sorted { $0.wasted > $1.wasted }
    }

    nonisolated static func partialHash(_ url: URL, size: Int64) -> String? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        var hasher = SHA256()
        guard let head = try? h.read(upToCount: chunk) else { return nil }
        hasher.update(data: head)
        if size > Int64(chunk) {
            let off = UInt64(max(Int64(chunk), size - Int64(chunk)))
            do { try h.seek(toOffset: off) } catch { return nil }
            guard let tail = try? h.read(upToCount: chunk) else { return nil }
            hasher.update(data: tail)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    nonisolated static func fullHash(_ url: URL, isCancelled: () -> Bool) -> String? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        var hasher = SHA256()
        while true {
            if isCancelled() { return nil }
            let data: Data? = autoreleasepool { try? h.read(upToCount: 4 * chunk) }
            guard let d = data else { return nil }
            if d.isEmpty { break }
            hasher.update(data: d)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Toggle a copy in a duplicate group; the last remaining unticked copy can't be ticked.
    func setDup(_ file: LFFile, group: LFDupGroup, on: Bool) {
        if on {
            let others = group.files.filter { $0.id != file.id }
            if others.allSatisfy({ dupChecked.contains($0.id) }) { return }
            dupChecked.insert(file.id)
        } else {
            dupChecked.remove(file.id)
        }
    }

    // MARK: Delete

    func deleteSelected() async {
        let targets = selectedFiles
        guard !targets.isEmpty, !deleting else { return }
        deleting = true
        var sizes: [URL: Int64] = [:]
        for f in targets { sizes[f.url] = f.size }
        let (freed, fails) = await CleanEngine.shared.delete(urls: targets.map(\.url), sizes: sizes)
        let gone = Set(targets.filter { !FileUtils.exists($0.url) }.map(\.id))
        files.removeAll { gone.contains($0.id) }
        checked.subtract(gone)
        dupChecked.subtract(gone)
        dupGroups = dupGroups.compactMap { g in
            let rest = g.files.filter { !gone.contains($0.id) }
            return rest.count > 1 ? LFDupGroup(files: rest) : nil
        }
        deleting = false
        var msg = "\(freed.formattedBytes) boşaltıldı."
        if fails > 0 { msg += " \(fails) dosya silinemedi." }
        message = msg
    }
}

// MARK: - View

private extension LFFile {
    var categoryTitle: String { category.rawValue }
}

struct LargeFilesView: View {
    @StateObject private var model = LargeFilesModel()
    @ObservedObject private var settings = AppSettings.shared
    @State private var confirm = false
    @State private var tableSelection = Set<String>()
    @State private var sortOrder: [KeyPathComparator<LFFile>] = [KeyPathComparator(\LFFile.size, order: .reverse)]

    var body: some View {
        VStack(spacing: 0) {
            if model.scanning { progressBar; Divider() }
            else if model.didScan { summaryBar; Divider() }
            content
            if model.didScan { statusBar }
        }
        .toolbar { toolbarContent }
        .onAppear { model.refreshVolumes() }
        .onChange(of: model.mode) { _, new in
            if new == .duplicates, model.didScan, !model.dupsComputed, !model.scanning { model.findDuplicates() }
        }
        .confirmationDialog("Seçili dosyalar temizlensin mi?", isPresented: $confirm, titleVisibility: .visible) {
            Button(settings.permanentDelete ? "Kalıcı Olarak Sil" : "Çöp Kutusu'na Taşı", role: .destructive) {
                Task { await model.deleteSelected() }
            }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            let sel = model.selectedFiles
            let s = sel.reduce(Int64(0)) { $0 + $1.size }.formattedBytes
            Text(settings.permanentDelete
                 ? "\(sel.count) dosya · \(s) kalıcı olarak silinecek. Bu işlem geri alınamaz."
                 : "\(sel.count) dosya · \(s) Çöp Kutusu'na taşınacak.")
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            Picker("Mod", selection: $model.mode) {
                ForEach(LFMode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 260)
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Menu {
                Button { model.root = URL.home } label: { Label("Ev Klasörü", systemImage: "house") }
                if !model.volumes.isEmpty { Divider() }
                ForEach(model.volumes) { v in
                    Button { model.root = v.url } label: { Label(v.name, systemImage: v.icon) }
                }
                Divider()
                Button { model.chooseFolder() } label: { Label("Klasör Seç…", systemImage: "folder.badge.plus") }
            } label: {
                Label(model.rootTitle, systemImage: "folder")
            }
            .disabled(model.scanning)
            .help("Taranacak konum")

            Picker("En küçük boyut", selection: $model.minSize) {
                ForEach(LFMinSize.allCases) { Text("≥ \($0.title)").tag($0) }
            }
            .pickerStyle(.menu)
            .disabled(model.scanning)
            .help("En küçük dosya boyutu")

            if model.mode == .large {
                Picker("Tür", selection: $model.category) {
                    Text("Tüm Türler").tag(LFCategory?.none)
                    Divider()
                    ForEach(LFCategory.allCases) { c in
                        Text("\(c.rawValue) (\(model.count(for: c)))").tag(LFCategory?.some(c))
                    }
                }
                .pickerStyle(.menu)
                .help("Türe göre filtrele")
            }

            if model.scanning || model.findingDups {
                Button { model.cancelScan() } label: { Label("İptal", systemImage: "xmark.circle") }
                    .keyboardShortcut(.cancelAction)
            } else {
                Button { model.startScan() } label: { Label("Tara", systemImage: "magnifyingglass") }
                    .onReceive(NotificationCenter.default.publisher(for: .ktAnalyze)) { _ in model.startScan() }
                    .help("Taramayı başlat (⌘R)")
            }
        }
    }

    // MARK: Bars

    private var progressBar: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text("\(model.files.count) dosya bulundu · \(model.scannedCount) öğe tarandı").monospacedDigit()
            Text(model.currentPath).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
        }
        .font(.callout)
        .padding(.horizontal, 16).padding(.vertical, 8)
    }

    private var summaryBar: some View {
        HStack {
            Text("\(model.root.path) içinde \(model.minSize.title) üzeri \(model.files.count) dosya")
                .font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            Spacer()
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
    }

    private var statusBar: some View {
        let sel = model.selectedFiles
        let total = sel.reduce(Int64(0)) { $0 + $1.size }
        return VStack(spacing: 0) {
            Divider()
            HStack(spacing: 12) {
                if let m = model.message {
                    Label(m, systemImage: "checkmark.circle.fill").font(.callout).foregroundStyle(.secondary)
                        .symbolRenderingMode(.multicolor)
                }
                Spacer()
                Text("\(sel.count) dosya · \(total.formattedBytes) seçili")
                    .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                if model.deleting { ProgressView().controlSize(.small) }
                Button("Temizle") { confirm = true }
                    .buttonStyle(.borderedProminent)
                    .onReceive(NotificationCenter.default.publisher(for: .ktClean)) { _ in confirm = true }
                    .disabled(sel.isEmpty || model.deleting || model.scanning)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
        }
        .background(.bar)
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if !model.didScan {
            ContentUnavailableView {
                Label("Büyük dosyaları bul", systemImage: "doc.text.magnifyingglass")
            } description: {
                Text("Konum ve en küçük boyutu araç çubuğundan seçip taramayı başlatın.")
            } actions: {
                Button("Tara") { model.startScan() }.buttonStyle(.borderedProminent)
            }
        } else {
            switch model.mode {
            case .large: largeTable
            case .duplicates: duplicatesList
            }
        }
    }

    private var rows: [LFFile] { model.visibleFiles.sorted(using: sortOrder) }

    @ViewBuilder
    private var largeTable: some View {
        let list = rows
        if list.isEmpty {
            if model.scanning {
                ProgressView("Taranıyor…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView("Dosya bulunamadı", systemImage: "doc", description: Text("Bu ölçütlere uyan büyük dosya yok."))
            }
        } else {
            Table(list, selection: $tableSelection, sortOrder: $sortOrder) {
                TableColumn("") { f in
                    Toggle("Seç", isOn: Binding(get: { model.checked.contains(f.id) }, set: { on in
                        if on { model.checked.insert(f.id) } else { model.checked.remove(f.id) }
                    }))
                    .toggleStyle(.checkbox).labelsHidden()
                }
                .width(24)
                TableColumn("Ad", value: \.name) { f in
                    HStack(spacing: 8) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: f.url.path)).resizable().frame(width: 18, height: 18)
                        Text(f.name).lineLimit(1).truncationMode(.middle)
                    }
                }
                .width(min: 180, ideal: 300)
                TableColumn("Tür", value: \.categoryTitle) { f in
                    Text(f.category.rawValue).foregroundStyle(.secondary)
                }
                .width(min: 70, ideal: 90)
                TableColumn("Konum", value: \.folder) { f in
                    Text(f.folder).font(.callout).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.head).help(f.url.path)
                }
                .width(min: 140, ideal: 260)
                TableColumn("Değiştirilme", value: \.modifiedSort) { f in
                    Text(f.modified?.formatted(date: .abbreviated, time: .omitted) ?? "—")
                        .font(.callout).foregroundStyle(.secondary)
                }
                .width(min: 100, ideal: 120)
                TableColumn("Boyut", value: \.size) { f in
                    Text(f.size.formattedBytes).font(.ktMono).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .width(min: 70, ideal: 90)
            }
            .contextMenu(forSelectionType: String.self) { ids in
                let items = model.files.filter { ids.contains($0.id) }
                if !items.isEmpty {
                    let allOn = items.allSatisfy { model.checked.contains($0.id) }
                    Button(allOn ? "Seçimi Kaldır" : "Seç") {
                        for f in items { if allOn { model.checked.remove(f.id) } else { model.checked.insert(f.id) } }
                    }
                    Divider()
                    Button("Finder'da Göster") { NSWorkspace.shared.activateFileViewerSelecting(items.map(\.url)) }
                    Button("Yolu Kopyala") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(items.map { $0.url.path }.joined(separator: "\n"), forType: .string)
                    }
                }
            } primaryAction: { ids in
                let items = model.files.filter { ids.contains($0.id) }
                if !items.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(items.map(\.url)) }
            }
        }
    }

    @ViewBuilder
    private var duplicatesList: some View {
        if model.scanning {
            ProgressView("Önce tarama bitmeli…").frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.findingDups {
            ProgressView(model.dupStatus.isEmpty ? "Kopyalar aranıyor…" : model.dupStatus)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.dupGroups.isEmpty {
            ContentUnavailableView("Kopya dosya bulunamadı", systemImage: "doc.on.doc",
                                   description: Text("Bulunan büyük dosyalar arasında aynı içeriğe sahip olan yok."))
        } else {
            List {
                ForEach(model.dupGroups) { g in
                    Section {
                        ForEach(Array(g.files.enumerated()), id: \.element.id) { idx, f in
                            dupRow(f, group: g, original: idx == 0)
                        }
                    } header: {
                        HStack {
                            Text("\(g.files.count) kopya · \(g.wasted.formattedBytes)").fontWeight(.semibold)
                            Spacer()
                            Text("her biri \(g.logical.formattedBytes)").foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
        }
    }

    private func dupRow(_ f: LFFile, group g: LFDupGroup, original: Bool) -> some View {
        HStack(spacing: 10) {
            Toggle("Seç", isOn: Binding(get: { model.dupChecked.contains(f.id) },
                                        set: { model.setDup(f, group: g, on: $0) }))
                .toggleStyle(.checkbox).labelsHidden()
            Image(nsImage: NSWorkspace.shared.icon(forFile: f.url.path)).resizable().frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(f.name).lineLimit(1).truncationMode(.middle)
                    if original {
                        Text("Orijinal").font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Capsule().fill(Color.primary.opacity(0.08)))
                            .help("En eski kopya")
                    }
                }
                Text(f.folder).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
            }
            Spacer()
            Text(f.modified?.formatted(date: .abbreviated, time: .omitted) ?? "—")
                .font(.callout).foregroundStyle(.secondary)
            Text(f.size.formattedBytes).font(.ktMono).foregroundStyle(.secondary).frame(width: 80, alignment: .trailing)
        }
        .contextMenu {
            Button("Finder'da Göster") { FileUtils.revealInFinder(f.url) }
            Button("Yolu Kopyala") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(f.url.path, forType: .string)
            }
        }
    }
}
