import SwiftUI
import AppKit

// MARK: - Types

struct DUEntry: Identifiable, Hashable {
    let url: URL
    let isDir: Bool
    var id: String { url.path }
    var name: String { url.lastPathComponent }
}

// MARK: - Model

@MainActor
final class DiskUsageModel: ObservableObject {
    @Published var crumbs: [URL] = []
    @Published var entries: [DUEntry] = []
    @Published var sizes: [String: Int64] = [:]
    @Published var loading = false
    @Published var doneCount = 0
    @Published var volumes: [VolumeInfo] = []

    private var task: Task<Void, Never>?

    var current: URL? { crumbs.last }

    var sorted: [DUEntry] {
        entries.sorted { (sizes[$0.id] ?? -1) > (sizes[$1.id] ?? -1) }
    }

    var total: Int64 { sizes.values.reduce(0, +) }

    func refreshVolumes() { volumes = VolumeInfo.mounted() }

    func start(at url: URL) {
        crumbs = [url]
        load(url)
    }

    func enter(_ e: DUEntry) {
        guard e.isDir else { return }
        crumbs.append(e.url)
        load(e.url)
    }

    func jump(to index: Int) {
        guard crumbs.indices.contains(index), index != crumbs.count - 1 else { return }
        crumbs = Array(crumbs.prefix(index + 1))
        load(crumbs[index])
    }

    func up() { jump(to: crumbs.count - 2) }

    func chooseFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.allowsMultipleSelection = false
        p.prompt = "Seç"
        if p.runModal() == .OK, let u = p.url { start(at: u) }
    }

    func reload() { if let c = current { load(c) } }

    private func load(_ url: URL) {
        task?.cancel()
        entries = []
        sizes = [:]
        doneCount = 0
        loading = true
        task = Task {
            let kids: [DUEntry] = await Task.detached(priority: .userInitiated) {
                FileUtils.children(of: url).map { DUEntry(url: $0, isDir: FileUtils.isDirectory($0)) }
            }.value
            guard !Task.isCancelled else { return }
            entries = kids
            if kids.isEmpty { loading = false; return }
            await withTaskGroup(of: (String, Int64).self) { group in
                for k in kids {
                    group.addTask {
                        let s = await Task.detached(priority: .userInitiated) { FileUtils.size(of: k.url) }.value
                        return (k.id, s)
                    }
                }
                for await (id, s) in group {
                    if Task.isCancelled { group.cancelAll(); break }
                    sizes[id] = s
                    doneCount += 1
                }
            }
            if !Task.isCancelled { loading = false }
        }
    }
}

// MARK: - View

struct DiskUsageView: View {
    @StateObject private var model = DiskUsageModel()
    @State private var selection = Set<String>()

    var body: some View {
        VStack(spacing: 0) {
            if model.current == nil {
                ContentUnavailableView {
                    Label("Disk kullanımını incele", systemImage: "chart.pie")
                } description: {
                    Text("Bir klasör veya disk seçin; en çok yer kaplayan öğeleri boyutlarına göre sıralayalım.")
                } actions: {
                    Button("Ev Klasörü") { model.start(at: URL.home) }
                    Button("Klasör Seç…") { model.chooseFolder() }
                }
            } else {
                breadcrumbBar
                Divider()
                if model.entries.isEmpty && !model.loading {
                    ContentUnavailableView("Klasör boş", systemImage: "folder", description: Text("Bu konumda görüntülenecek öğe yok."))
                } else {
                    table
                }
                statusBar
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    Button { model.start(at: URL.home) } label: { Label("Ev Klasörü", systemImage: "house") }
                    if !model.volumes.isEmpty { Divider() }
                    ForEach(model.volumes) { v in
                        Button { model.start(at: v.url) } label: { Label(v.name, systemImage: v.icon) }
                    }
                    Divider()
                    Button { model.chooseFolder() } label: { Label("Klasör Seç…", systemImage: "folder.badge.plus") }
                } label: {
                    Label("Konum Seç…", systemImage: "externaldrive")
                }
                Button { model.reload() } label: { Label("Yenile", systemImage: "arrow.clockwise") }
                    .onReceive(NotificationCenter.default.publisher(for: .ktAnalyze)) { _ in model.reload() }
                    .disabled(model.current == nil)
                    .help("Yeniden hesapla (⌘R)")
            }
        }
        .onAppear { model.refreshVolumes() }
    }

    // MARK: Breadcrumb

    private var breadcrumbBar: some View {
        HStack(spacing: 10) {
            Button { model.up() } label: { Image(systemName: "chevron.left") }
                .disabled(model.crumbs.count < 2)
                .help("Üst klasör")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Array(model.crumbs.enumerated()), id: \.offset) { idx, url in
                        if idx > 0 { Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary) }
                        let last = idx == model.crumbs.count - 1
                        Button { model.jump(to: idx) } label: {
                            HStack(spacing: 5) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 16, height: 16)
                                Text(idx == 0 ? crumbTitle(url) : url.lastPathComponent)
                                    .fontWeight(last ? .semibold : .regular)
                                    .foregroundStyle(last ? .primary : .secondary)
                            }
                            .padding(.horizontal, 6).padding(.vertical, 3)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
    }

    private func crumbTitle(_ url: URL) -> String {
        if url.path == URL.home.path { return "Ev Klasörü" }
        return url.path == "/" ? "Macintosh HD" : (url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent)
    }

    // MARK: Table

    private var table: some View {
        let total = max(model.total, 1)
        return Table(model.sorted, selection: $selection) {
            TableColumn("Ad") { e in
                HStack(spacing: 8) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: e.url.path)).resizable().frame(width: 18, height: 18)
                    Text(e.name).lineLimit(1).truncationMode(.middle)
                    if e.isDir { Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary) }
                }
            }
            .width(min: 180, ideal: 300)
            TableColumn("Kullanım") { e in
                if let s = model.sizes[e.id] {
                    let f = Double(s) / Double(total)
                    HStack(spacing: 10) {
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(KTTheme.freeSpace)
                                Capsule().fill(KTTheme.accent)
                                    .frame(width: s > 0 ? max(3, g.size.width * CGFloat(f)) : 0)
                            }
                        }
                        .frame(height: 4)
                        Text(f.formatted(.percent.precision(.fractionLength(1))))
                            .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                            .frame(width: 52, alignment: .trailing)
                    }
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .width(min: 140, ideal: 240)
            TableColumn("Boyut") { e in
                Group {
                    if let s = model.sizes[e.id] { Text(s.formattedBytes) } else { Text("—").foregroundStyle(.tertiary) }
                }
                .font(.ktMono).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 80, ideal: 100)
        }
        .contextMenu(forSelectionType: String.self) { ids in
            let items = model.entries.filter { ids.contains($0.id) }
            if !items.isEmpty {
                if items.count == 1, let e = items.first, e.isDir {
                    Button("Aç") { model.enter(e) }
                    Divider()
                }
                Button("Finder'da Göster") { NSWorkspace.shared.activateFileViewerSelecting(items.map(\.url)) }
                Button("Yolu Kopyala") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(items.map { $0.url.path }.joined(separator: "\n"), forType: .string)
                }
            }
        } primaryAction: { ids in
            if let e = model.entries.first(where: { ids.contains($0.id) }) {
                if e.isDir { selection = []; model.enter(e) } else { FileUtils.revealInFinder(e.url) }
            }
        }
    }

    // MARK: Status

    private var statusBar: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 10) {
                if model.loading {
                    ProgressView(value: Double(model.doneCount), total: Double(max(model.entries.count, 1)))
                        .frame(width: 120)
                    Text("\(model.doneCount)/\(model.entries.count) öğe hesaplandı")
                } else {
                    Text("\(model.entries.count) öğe")
                }
                Spacer()
                Text("Toplam \(model.total.formattedBytes)").contentTransition(.numericText())
            }
            .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            .padding(.horizontal, 16).padding(.vertical, 8)
        }
        .background(.bar)
    }
}
