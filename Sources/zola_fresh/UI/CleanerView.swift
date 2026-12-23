import SwiftUI
import AppKit

/// One flattened table row (precomputed from engine results).
fileprivate struct CleanRow: Identifiable, Hashable {
    let id: UUID
    let url: URL
    let name: String
    let moduleID: String
    let moduleName: String
    let parent: String
    let size: Int64
    let modifiedDate: Date?
    var modifiedSort: Date { modifiedDate ?? .distantPast }
}

struct CleanerView: View {
    let groups: Set<CleanerGroup>
    let title: String
    let subtitle: String

    @EnvironmentObject var engine: CleanEngine
    @EnvironmentObject var settings: AppSettings

    @State private var didScanHere = false
    @State private var didCleanHere = false
    @State private var confirmClean = false
    @State private var showBlocking = false
    @State private var blockingApps: [String] = []
    @State private var moduleSel: String? = CleanerView.allTag
    @State private var tableSel: Set<UUID> = []
    @State private var sortOrder: [KeyPathComparator<CleanRow>] = [KeyPathComparator(\CleanRow.size, order: .reverse)]
    @State private var search = ""
    @State private var showInspector = false
    /// false = CCleaner-style category summary, true = file-by-file table.
    @State private var showFiles = false
    @State private var summarySel: String?
    @State private var summarySort: [KeyPathComparator<SummaryRow>] = [KeyPathComparator(\SummaryRow.size, order: .reverse)]

    static let allTag = "__all"

    enum Stage: Equatable { case idle, scanning, results, cleaning, done }

    // MARK: Derived data

    private var orderedGroups: [CleanerGroup] {
        [CleanerGroup.creative, .system, .browsers, .apps, .developer].filter { groups.contains($0) }
    }
    private var viewModules: [CleanerModule] { orderedGroups.flatMap { engine.modules(in: $0) } }
    private var isMulti: Bool { groups.count != 1 }
    private var headerSymbol: String { isMulti ? "sparkles" : (groups.first?.icon ?? "sparkles") }
    private var headerTint: Color { isMulti ? KTTheme.accent : KTTheme.color(for: groups.first!) }

    private var stage: Stage {
        switch engine.phase {
        case .scanning: return .scanning
        case .cleaning: return .cleaning
        case .cleaned where didCleanHere: return .done
        default:
            let any = viewModules.contains { engine.results[$0.id] != nil }
            return (any || didScanHere) ? .results : .idle
        }
    }

    private var selectedModuleID: String? {
        guard let s = moduleSel, s != CleanerView.allTag else { return nil }
        return s
    }

    private var allRows: [CleanRow] {
        var out: [CleanRow] = []
        for m in viewModules {
            if let only = selectedModuleID, only != m.id { continue }
            guard let r = engine.results[m.id] else { continue }
            for it in r.items {
                out.append(CleanRow(id: it.id, url: it.url, name: it.name, moduleID: m.id, moduleName: m.name,
                                    parent: it.url.deletingLastPathComponent().path.abbreviatingHome,
                                    size: it.size, modifiedDate: it.modified))
            }
        }
        let q = search.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty {
            out = out.filter { $0.name.localizedCaseInsensitiveContains(q) || $0.parent.localizedCaseInsensitiveContains(q) }
        }
        return out.sorted(using: sortOrder)
    }

    private struct Stats { var bytes: Int64 = 0; var count = 0; var categories = 0; var totalCount = 0 }
    private var stats: Stats {
        var s = Stats()
        for m in viewModules {
            guard let r = engine.results[m.id] else { continue }
            var any = false
            for it in r.items {
                s.totalCount += 1
                if !engine.deselectedItems.contains(it.id) { s.bytes += it.size; s.count += 1; any = true }
            }
            if any { s.categories += 1 }
        }
        return s
    }

    private func itemBinding(_ id: UUID) -> Binding<Bool> {
        Binding(get: { !engine.deselectedItems.contains(id) },
                set: { on in
                    if on { engine.deselectedItems.remove(id) } else { engine.deselectedItems.insert(id) }
                })
    }

    private func items(for ids: Set<UUID>) -> [CleanItem] {
        var out: [CleanItem] = []
        for m in viewModules {
            for it in engine.results[m.id]?.items ?? [] where ids.contains(it.id) { out.append(it) }
        }
        return out
    }

    // MARK: Actions

    private func analyze() {
        guard !engine.isBusy else { return }
        didCleanHere = false
        didScanHere = true
        tableSel = []
        engine.scan(groups: groups)
    }

    private func requestClean() {
        guard !engine.isBusy, stats.count > 0 else { return }
        blockingApps = engine.runningBlockingApps()
        if blockingApps.isEmpty { confirmClean = true } else { showBlocking = true }
    }

    private func setSelected(_ ids: Set<UUID>, _ on: Bool) {
        for id in ids { if on { engine.deselectedItems.remove(id) } else { engine.deselectedItems.insert(id) } }
    }

    private func copyPaths(_ items: [CleanItem]) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(items.map { $0.url.path }.joined(separator: "\n"), forType: .string)
    }

    // MARK: Body

    var body: some View {
        let st = stats
        VStack(spacing: 0) {
            KTPageHeader(title, subtitle: subtitle, symbol: headerSymbol, tint: headerTint)
                .padding(.horizontal, KTTheme.pagePadding)
                .padding(.vertical, 18)
            Divider()
            HStack(spacing: 0) {
                categoryList.frame(width: 260)
                Divider()
                center(st).frame(minWidth: 520, maxWidth: .infinity, maxHeight: .infinity)
            }
            statusBar(st)
        }
        .searchable(text: $search, placement: .toolbar, prompt: "Ara")
        .inspector(isPresented: $showInspector) {
            inspector.inspectorColumnWidth(min: 240, ideal: 280, max: 360)
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { analyze() } label: { Label("Analiz Et", systemImage: "magnifyingglass") }
                    .disabled(engine.isBusy)
                    .help("Analiz Et (⌘R)")
                Button { requestClean() } label: { Label("Temizle", systemImage: "trash") }
                    .disabled(engine.isBusy || st.count == 0)
                    .help("Seçilenleri temizle (⌘⌫)")
                Button { showInspector.toggle() } label: { Label("Denetçi", systemImage: "sidebar.right") }
                    .help("Denetçiyi göster/gizle")
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .ktAnalyze)) { _ in analyze() }
        .onReceive(NotificationCenter.default.publisher(for: .ktClean)) { _ in requestClean() }
        .animation(KTTheme.motion, value: stage)
        .alert("Şu uygulamaları kapatmanız önerilir: \(blockingApps.joined(separator: ", "))", isPresented: $showBlocking) {
            Button("Yine de Devam Et") { confirmClean = true }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text("Açık uygulamalar kullandığı dosyaların atlanmasına neden olabilir.")
        }
        .alert("\(st.bytes.formattedBytes) (\(st.count) öğe) " + (settings.permanentDelete ? "kalıcı olarak silinsin mi?" : "Çöp Kutusu'na taşınsın mı?"),
               isPresented: $confirmClean) {
            Button(settings.permanentDelete ? "Kalıcı Olarak Sil" : "Çöp Kutusu'na Taşı", role: .destructive) {
                didCleanHere = true
                engine.clean(groups: groups)
            }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text("\(st.categories) kategori etkilenecek. " + (settings.permanentDelete
                 ? "Bu işlem geri alınamaz."
                 : "Dosyaları Çöp Kutusu'ndan geri alabilirsin."))
        }
    }

    // MARK: Left pane

    private var categoryList: some View {
        VStack(spacing: 0) {
            List(selection: $moduleSel) {
                Label("Tümü", systemImage: "square.stack.3d.up")
                    .tag(Optional(CleanerView.allTag))
                ForEach(orderedGroups) { g in
                    Section(g.title) {
                        ForEach(engine.modules(in: g), id: \.id) { m in
                            moduleRow(m).tag(Optional(m.id))
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            Divider()
            HStack {
                Text("\(viewModules.filter { engine.isEnabled($0) }.count) / \(viewModules.count) kategori")
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                Spacer()
                Menu("Seçim") {
                    Button("Tümünü Seç") { for m in viewModules { engine.setEnabled(m, true) } }
                    Button("Hiçbirini Seçme") { for m in viewModules { engine.setEnabled(m, false) } }
                    Button("Varsayılanlar") { for m in viewModules { engine.setEnabled(m, m.enabledByDefault) } }
                }
                .menuStyle(.borderlessButton).fixedSize()
                .disabled(engine.isBusy)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
    }

    private func moduleRow(_ m: CleanerModule) -> some View {
        let enabled = Binding(get: { engine.isEnabled(m) }, set: { engine.setEnabled(m, $0) })
        let scanning: Bool = { if case .scanning = engine.phase { return true } else { return false } }()
        let result = engine.results[m.id]
        return HStack(spacing: 6) {
            Toggle(isOn: enabled) {
                HStack(spacing: 7) {
                    KTSymbolTile(systemName: m.icon, color: KTTheme.color(for: m.group), size: 20)
                    Text(m.name).lineLimit(1)
                }
            }
            .toggleStyle(.checkbox)
            .disabled(engine.isBusy)
            if m.risk == .caution { KTCautionBadge() }
            Spacer(minLength: 4)
            if scanning && result == nil && engine.isEnabled(m) {
                ProgressView().controlSize(.small).scaleEffect(0.7).frame(width: 14, height: 14)
            } else if let result {
                if scanning {
                    Image(systemName: "checkmark").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                } else if m.id == "system.trash" && result.items.isEmpty && !Permissions.hasFullDiskAccess {
                    Button("İzin gerekli") { Permissions.openFullDiskAccessSettings() }
                        .buttonStyle(.link).font(.caption)
                        .help("Çöp Kutusu'nu ölçmek için Zola Fresh'e Tam Disk Erişimi ver.")
                } else {
                    KTSizeBadge(bytes: engine.selectedSize(for: result.moduleID))
                }
            }
        }
        .help(m.detail)
        .contextMenu {
            if result != nil {
                Button("Tüm Öğeleri Seç") { engine.setAllItems(of: m.id, selected: true) }
                Button("Tüm Seçimi Kaldır") { engine.setAllItems(of: m.id, selected: false) }
            }
        }
    }

    // MARK: Center

    @ViewBuilder
    private func center(_ st: Stats) -> some View {
        switch stage {
        case .idle:
            ContentUnavailableView {
                Label("Analiz edilmedi", systemImage: "magnifyingglass")
            } description: {
                Text("Seçili kategorilerdeki gereksiz dosyalar listelenecek. Hiçbir şey onayın olmadan silinmez.")
            } actions: {
                Button("Analiz Et") { analyze() }
                    .buttonStyle(KTPrimaryButtonStyle(large: true))
                    .disabled(!viewModules.contains { engine.isEnabled($0) })
            }
        case .scanning:
            progressPane(label: scanLabel, fraction: scanFraction,
                         foundText: foundSoFar.formattedBytes, cancellable: true)
        case .cleaning:
            progressPane(label: "Temizleniyor…", fraction: cleanFraction, foundText: nil, cancellable: true)
        case .results:
            resultsPane(st)
        case .done:
            donePane
        }
    }

    private var scanLabel: String {
        if case .scanning(let cur, _) = engine.phase, !cur.isEmpty { return "\(cur) taranıyor…" }
        return "Taranıyor…"
    }
    private var scanFraction: Double { if case .scanning(_, let f) = engine.phase { return f }; return 0 }
    private var cleanFraction: Double { if case .cleaning(_, let f) = engine.phase { return f }; return 0 }
    private var foundSoFar: Int64 { viewModules.reduce(0) { $0 + (engine.results[$1.id]?.totalSize ?? 0) } }

    private func progressPane(label: String, fraction: Double, foundText: String?, cancellable: Bool) -> some View {
        VStack(spacing: 16) {
            if let foundText {
                Text(foundText).font(.ktDisplay(36)).contentTransition(.numericText())
                    .animation(KTTheme.motion, value: foundText)
            }
            ProgressView(value: fraction).progressViewStyle(.linear).frame(width: 320)
            Text(label).font(.callout).foregroundStyle(.secondary)
            if cancellable {
                Button("İptal") { engine.cancel() }
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(KTSoftButtonStyle())
            }
        }
    }

    private var donePane: some View {
        var freed: Int64 = 0, failures = 0
        if case .cleaned(let f, let n) = engine.phase { freed = f; failures = n }
        return VStack(spacing: 12) {
            Image(systemName: "checkmark.circle").font(.system(size: 44, weight: .light)).foregroundStyle(KTTheme.success)
            Text("\(freed.formattedBytes) işlendi").font(.ktDisplay(36))
            if failures > 0 {
                Text("\(failures) öğe silinemedi (kullanımda olabilir).").font(.callout).foregroundStyle(.secondary)
            }
            Button("Yeniden Analiz Et") { analyze() }
                .buttonStyle(KTSoftButtonStyle()).padding(.top, 8)
        }
    }

    private func resultsPane(_ st: Stats) -> some View {
        VStack(spacing: 0) {
            if st.totalCount == 0 {
                ContentUnavailableView("Temiz", systemImage: "checkmark.circle",
                                       description: Text("Bu kategorilerde temizlenecek bir şey bulunamadı."))
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(st.bytes.formattedBytes).font(.ktDisplay(34)).contentTransition(.numericText()).lineLimit(1).fixedSize()
                    Text("geri kazanılabilir").font(.title3).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                    Spacer()
                    Text("\(st.totalCount) öğe · \(st.categories) kategori").font(.callout).foregroundStyle(.secondary).monospacedDigit().lineLimit(1).fixedSize()
                    Picker("Görünüm", selection: $showFiles) {
                        Text("Özet").tag(false)
                        Text("Dosyalar").tag(true)
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                .padding(.horizontal, KTTheme.pagePadding).padding(.vertical, 14)
                .animation(KTTheme.motion, value: st.bytes)
                Divider()
                if showFiles || selectedModuleID != nil || !search.isEmpty {
                    itemTable
                } else {
                    summaryTable
                }
            }
        }
    }

    struct SummaryRow: Identifiable {
        let id: String
        let name: String
        let groupName: String
        let icon: String
        let color: Color
        let count: Int
        let size: Int64
        let caution: Bool
    }

    private var summaryRows: [SummaryRow] {
        viewModules.compactMap { m in
            guard let r = engine.results[m.id], !r.items.isEmpty else { return nil }
            let count = r.items.filter { !engine.deselectedItems.contains($0.id) }.count
            return SummaryRow(id: m.id, name: m.name, groupName: m.group.title, icon: m.icon,
                              color: KTTheme.color(for: m.group), count: count,
                              size: engine.selectedSize(for: m.id), caution: m.risk == .caution)
        }
        .sorted(using: summarySort)
    }

    /// CCleaner-style results: one row per category with size and file count.
    private var summaryTable: some View {
        Table(summaryRows, selection: $summarySel, sortOrder: $summarySort) {
            TableColumn("") { (row: SummaryRow) in
                KTCheckbox(isOn: row.count > 0, mixed: row.count > 0 && row.count < (engine.results[row.id]?.items.count ?? 0)) {
                    engine.setAllItems(of: row.id, selected: row.count == 0)
                }
            }.width(24)
            TableColumn("Kategori", value: \.name) { (row: SummaryRow) in
                HStack(spacing: 8) {
                    KTSymbolTile(systemName: row.icon, color: row.color, size: 20)
                    Text(row.name).lineLimit(1)
                    if row.caution { KTCautionBadge() }
                }
            }.width(min: 180, ideal: 240)
            TableColumn("Boyut", value: \.size) { (row: SummaryRow) in
                Text(row.size.formattedBytes).font(.ktMono)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }.width(min: 80, ideal: 100)
            TableColumn("Grup", value: \.groupName) { (row: SummaryRow) in
                Text(row.groupName).foregroundStyle(.secondary)
            }.width(min: 80, ideal: 105)
            TableColumn("Dosya", value: \.count) { (row: SummaryRow) in
                Text("\(row.count)").font(.ktMono).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }.width(min: 60, ideal: 70)
        }
        .contextMenu(forSelectionType: String.self) { ids in
            if let id = ids.first {
                Button("Dosyaları Göster") { moduleSel = id }
                Divider()
                Button("Tümünü Seç") { engine.setAllItems(of: id, selected: true) }
                Button("Hiçbirini Seçme") { engine.setAllItems(of: id, selected: false) }
            }
        } primaryAction: { ids in
            if let id = ids.first { moduleSel = id }
        }
    }

    private var itemTable: some View {
        let rows = allRows
        return Table(rows, selection: $tableSel, sortOrder: $sortOrder) {
            TableColumn("") { (row: CleanRow) in
                Toggle("", isOn: itemBinding(row.id)).toggleStyle(.checkbox).labelsHidden()
            }.width(24)
            TableColumn("Ad", value: \.name) { (row: CleanRow) in
                HStack(spacing: 6) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: row.url.path)).resizable().frame(width: 16, height: 16)
                    Text(row.name).lineLimit(1).truncationMode(.middle)
                }
            }.width(min: 140, ideal: 190)
            TableColumn("Boyut", value: \.size) { (row: CleanRow) in
                Text(row.size.formattedBytes).font(.ktMono).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }.width(min: 70, ideal: 80)
            TableColumn("Kategori", value: \.moduleName) { (row: CleanRow) in
                Text(row.moduleName).foregroundStyle(.secondary).lineLimit(1)
            }.width(min: 80, ideal: 110)
            TableColumn("Konum", value: \.parent) { (row: CleanRow) in
                Text(row.parent).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }.width(min: 90, ideal: 130)
            TableColumn("Değiştirilme", value: \.modifiedSort) { (row: CleanRow) in
                if let d = row.modifiedDate {
                    Text(d, format: .dateTime.day().month(.abbreviated).year()).foregroundStyle(.secondary)
                } else { Text("—").foregroundStyle(.tertiary) }
            }.width(min: 70, ideal: 85)
        }
        .contextMenu(forSelectionType: UUID.self) { ids in
            if !ids.isEmpty {
                let its = items(for: ids)
                Button("Finder'da Göster") { its.forEach { FileUtils.revealInFinder($0.url) } }
                Button("Yolu Kopyala") { copyPaths(its) }
                Divider()
                Button("Seç") { setSelected(ids, true) }
                Button("Seçimi Kaldır") { setSelected(ids, false) }
            }
        }
    }

    // MARK: Inspector

    @ViewBuilder
    private var inspector: some View {
        let picked = items(for: tableSel)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if picked.count == 1, let it = picked.first {
                    itemInspector(it)
                } else if picked.count > 1 {
                    Text("\(picked.count) öğe seçili").font(.headline)
                    Text(picked.reduce(Int64(0)) { $0 + $1.size }.formattedBytes).font(.ktDisplay(28))
                    Text("Toplam boyut").font(.caption).foregroundStyle(.secondary)
                } else if let id = selectedModuleID, let m = engine.module(id: id) {
                    moduleInspector(m)
                } else {
                    ContentUnavailableView("Seçim yok", systemImage: "sidebar.right",
                                           description: Text("Ayrıntıları görmek için bir kategori veya öğe seç."))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
    }

    private func itemInspector(_ it: CleanItem) -> some View {
        let m = engine.module(id: viewModules.first { engine.results[$0.id]?.items.contains(where: { $0.id == it.id }) == true }?.id ?? "")
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: it.url.path)).resizable().frame(width: 36, height: 36)
                Text(it.name).font(.headline).lineLimit(2).textSelection(.enabled)
            }
            labeled("Yol") { Text(it.url.path).font(.callout).textSelection(.enabled) }
            labeled("Boyut") { Text(it.size.formattedBytes).font(.callout.monospacedDigit()) }
            if let d = it.modified {
                labeled("Değiştirilme") { Text(d.formatted(date: .long, time: .shortened)).font(.callout) }
            }
            if let n = it.note { labeled("Not") { Text(n).font(.callout) } }
            if let m {
                labeled("Kategori") { Text(m.name).font(.callout) }
                Text(m.detail).font(.callout).foregroundStyle(.secondary)
                riskNote(m)
            }
            Button("Finder'da Göster") { FileUtils.revealInFinder(it.url) }.buttonStyle(KTSoftButtonStyle())
        }
    }

    private func moduleInspector(_ m: CleanerModule) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                KTSymbolTile(systemName: m.icon, color: KTTheme.color(for: m.group), size: 36)
                Text(m.name).font(.headline)
            }
            Text(m.detail).font(.callout).foregroundStyle(.secondary)
            if engine.results[m.id] != nil {
                labeled("Seçili") { Text(engine.selectedSize(for: m.id).formattedBytes).font(.callout.monospacedDigit()) }
                labeled("Bulunan") {
                    Text("\(engine.results[m.id]?.items.count ?? 0) öğe · \((engine.results[m.id]?.totalSize ?? 0).formattedBytes)")
                        .font(.callout.monospacedDigit())
                }
            }
            riskNote(m)
        }
    }

    @ViewBuilder
    private func riskNote(_ m: CleanerModule) -> some View {
        if m.risk == .caution {
            Label("Bu kategori tarayıcı geçmişi gibi geri alınamaz veriler içerir", systemImage: "exclamationmark.triangle.fill")
                .font(.caption).foregroundStyle(KTTheme.warning)
        }
    }

    private func labeled<V: View>(_ label: String, @ViewBuilder _ content: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            content()
        }
    }

    // MARK: Status bar

    private func statusBar(_ st: Stats) -> some View {
        HStack(spacing: 12) {
            Text(st.totalCount > 0 ? "\(st.count) öğe · \(st.bytes.formattedBytes) seçili" : "Öğe yok")
                .font(.callout).monospacedDigit().foregroundStyle(.secondary)
            Spacer()
            Text("Son analiz: \(ktRelativeDate(engine.lastScanDate))").font(.caption).foregroundStyle(.tertiary)
            Spacer()
            Text(settings.permanentDelete ? "Kalıcı olarak silinir" : "Çöp Kutusu'na taşınır")
                .font(.caption).foregroundStyle(.secondary)
            Button("Temizle") { requestClean() }
                .buttonStyle(KTPrimaryButtonStyle())
                .disabled(engine.isBusy || st.count == 0)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

private extension String {
    var abbreviatingHome: String { (self as NSString).abbreviatingWithTildeInPath }
}
