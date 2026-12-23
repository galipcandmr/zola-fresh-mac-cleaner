import SwiftUI
import AppKit

private extension CreativeFinding {
    var projectTitle: String { projectName ?? "Diğer" }
    var kindTitle: String { kind.title }
    var modifiedSort: Date { modified ?? .distantPast }
    var shortPath: String { (url.path as NSString).abbreviatingWithTildeInPath }
}

struct DrivesView: View {
    @StateObject private var scanner = CreativeDriveScanner()
    @ObservedObject private var settings = AppSettings.shared

    private enum Grouping: String, CaseIterable, Identifiable {
        case project = "Projeye Göre"
        case kind = "Türe Göre"
        var id: String { rawValue }
    }

    @State private var volumes: [VolumeInfo] = VolumeInfo.mounted()
    @State private var kindFilter: CreativeJunkKind?
    @State private var grouping: Grouping = .project
    @State private var sortOrder: [KeyPathComparator<CreativeFinding>] = [
        KeyPathComparator(\CreativeFinding.projectTitle), KeyPathComparator(\CreativeFinding.size, order: .reverse)
    ]
    @State private var tableSelection = Set<UUID>()
    @State private var showConfirm = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            KTPageHeader("Kurgu Diskleri",
                         subtitle: "Harici disklerdeki Premiere Pro ve After Effects önizleme ve önbellek dosyaları",
                         symbol: "externaldrive.fill",
                         tint: KTTheme.color(for: .creative))
            volumesPanel
            if scanner.isScanning {
                scanningRow
            } else if let r = scanner.lastResult {
                resultLine(r)
            }
            if scanner.hasScanned { results }
            else { Spacer(minLength: 0) }
        }
        .padding(KTTheme.pagePadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !scanner.findings.isEmpty { statusBar }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { rescan() } label: { Label("Yeniden Tara", systemImage: "arrow.clockwise") }
                    .onReceive(NotificationCenter.default.publisher(for: .ktAnalyze)) { _ in rescan() }
                    .help("Son taranan konumu yeniden tara (⌘R)")
                    .disabled(scanner.scannedRoot == nil || scanner.isScanning || scanner.isDeleting)
            }
        }
        .animation(KTTheme.motion, value: scanner.isScanning)
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)) { _ in refresh() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)) { _ in refresh() }
        .confirmationDialog("Seçilenler temizlensin mi?", isPresented: $showConfirm, titleVisibility: .visible) {
            Button(settings.permanentDelete ? "Kalıcı Olarak Sil" : "Çöp Kutusu'na Taşı", role: .destructive) {
                Task { await scanner.deleteSelected() }
            }
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text(confirmMessage)
        }
    }

    private var confirmMessage: String {
        let n = scanner.selectedFindings.count
        let size = scanner.selectedSize.formattedBytes
        if settings.permanentDelete {
            return "\(n) öğe · \(size) kalıcı olarak silinecek. Bu işlem geri alınamaz."
        }
        return "\(n) öğe · \(size) Çöp Kutusu'na taşınacak. Harici diskte Çöp Kutusu boşaltılana kadar yer açılmaz."
    }

    // MARK: Volumes

    private var volumesPanel: some View {
        VStack(spacing: 0) {
            ForEach(volumes) { v in
                volumeRow(v)
                Divider().padding(.leading, 62)
            }
            folderRow
        }
        .ktPanel(padding: 0)
    }

    private func volumeRow(_ v: VolumeInfo) -> some View {
        HStack(spacing: 14) {
            KTSymbolTile(systemName: v.icon, color: v.isBoot || v.isInternal ? .gray : KTTheme.color(for: .creative), size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(v.name).fontWeight(.medium).lineLimit(1)
                Text(v.isBoot ? "Dahili · ana klasör taranır" : (v.isInternal ? "Dahili" : "Harici"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            .frame(minWidth: 140, alignment: .leading)
            Spacer(minLength: 12)
            KTUsageBar(fraction: v.usedFraction, height: 5).frame(width: 150)
            Text("\(v.available.formattedBytes) boş / \(v.total.formattedBytes)")
                .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                .frame(minWidth: 150, alignment: .trailing)
            Button("Tara") { scanner.scan(root: scanRoot(for: v)) }
                .disabled(scanner.isScanning || scanner.isDeleting)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
    }

    private var folderRow: some View {
        HStack(spacing: 14) {
            KTSymbolTile(systemName: "folder.badge.plus", color: .gray, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text("Klasör Seç…").fontWeight(.medium)
                Text("Belirli bir proje klasörünü tara").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Seç…") { chooseFolder() }
                .disabled(scanner.isScanning || scanner.isDeleting)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
    }

    private func scanRoot(for v: VolumeInfo) -> URL { v.isBoot ? URL.home : v.url }

    private func refresh() { volumes = VolumeInfo.mounted() }

    private func rescan() {
        refresh()
        if let r = scanner.scannedRoot { scanner.scan(root: r) }
    }

    private func chooseFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.allowsMultipleSelection = false
        p.prompt = "Tara"
        p.message = "Taranacak klasörü veya diski seçin"
        if p.runModal() == .OK, let url = p.url { scanner.scan(root: url) }
    }

    // MARK: Status rows

    private var scanningRow: some View {
        HStack(spacing: 12) {
            ProgressView().controlSize(.small)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(scanner.scannedVolume ?? "Konum") taranıyor…").fontWeight(.medium)
                Text(scanner.currentPath)
                    .font(.caption.monospaced()).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            Button("İptal") { scanner.cancel() }
                .keyboardShortcut(.cancelAction)
        }
        .ktPanel(padding: 14)
        .transition(.opacity)
    }

    private func resultLine(_ r: (freed: Int64, failures: Int)) -> some View {
        HStack(spacing: 8) {
            Image(systemName: r.failures == 0 ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(r.failures == 0 ? KTTheme.success : KTTheme.warning)
            Text("\(r.freed.formattedBytes) temizlendi").fontWeight(.medium)
            if r.failures > 0 { Text("· \(r.failures) öğe silinemedi").foregroundStyle(.secondary) }
            if !settings.permanentDelete {
                Text("· Harici diskte Çöp Kutusu boşaltılana kadar yer açılmaz.").foregroundStyle(.secondary)
            }
            Spacer()
        }
        .font(.callout)
        .transition(.opacity)
    }

    // MARK: Results

    private var visibleFindings: [CreativeFinding] {
        let list = kindFilter.map { k in scanner.findings.filter { $0.kind == k } } ?? scanner.findings
        return list.sorted(using: sortOrder)
    }

    @ViewBuilder
    private var results: some View {
        if scanner.findings.isEmpty {
            ContentUnavailableView {
                Label("Kurgu önbelleği bulunamadı", systemImage: "checkmark.circle")
            } description: {
                Text("\(scanner.scannedVolume ?? "Bu konum") içinde temizlenecek önizleme veya önbellek dosyası yok.")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            summaryStrip
            controlsRow
            table
        }
    }

    private var summaryStrip: some View {
        let projects = Set(scanner.findings.map(\.projectTitle)).count
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(scanner.totalSize.formattedBytes)
                .font(.ktDisplay(40)).contentTransition(.numericText())
            Text("bulundu").font(.title3).foregroundStyle(.secondary)
            Spacer()
            Text("\(scanner.findings.count) öğe · \(projects) proje · \(scanner.scannedVolume ?? "")")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    private var controlsRow: some View {
        HStack(spacing: 12) {
            Picker("Gruplama", selection: $grouping) {
                ForEach(Grouping.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 240)
            .onChange(of: grouping) { _, g in
                sortOrder = g == .project
                    ? [KeyPathComparator(\CreativeFinding.projectTitle), KeyPathComparator(\CreativeFinding.size, order: .reverse)]
                    : [KeyPathComparator(\CreativeFinding.kindTitle), KeyPathComparator(\CreativeFinding.size, order: .reverse)]
            }
            Picker("Tür", selection: $kindFilter) {
                Text("Tüm Türler (\(scanner.findings.count))").tag(CreativeJunkKind?.none)
                Divider()
                ForEach(CreativeJunkKind.allCases.filter { scanner.count(of: $0) > 0 }) { k in
                    Text("\(k.title) (\(scanner.count(of: k)))").tag(CreativeJunkKind?.some(k))
                }
            }
            .pickerStyle(.menu).frame(maxWidth: 300)
            Spacer()
            Button("Tümünü Seç") { scanner.setSelected(visibleFindings, true) }
            Button("Seçimi Temizle") { scanner.setSelected(scanner.findings, false) }
                .disabled(scanner.selection.isEmpty)
        }
        .controlSize(.regular)
    }

    private var table: some View {
        Table(visibleFindings, selection: $tableSelection, sortOrder: $sortOrder) {
            TableColumn("") { f in
                KTCheckbox(isOn: scanner.selection.contains(f.id)) { scanner.toggle(f) }
            }
            .width(24)
            TableColumn("Proje", value: \.projectTitle) { f in
                Text(f.projectTitle).lineLimit(1).truncationMode(.middle)
            }
            .width(min: 110, ideal: 170)
            TableColumn("Tür", value: \.kindTitle) { f in
                HStack(spacing: 6) {
                    Image(systemName: f.kind.icon).foregroundStyle(.secondary).frame(width: 16)
                    Text(f.kind.title).lineLimit(1)
                    if f.kind.risk == .caution { KTCautionBadge() }
                }
                .help(f.kind.detail)
            }
            .width(min: 150, ideal: 230)
            TableColumn("Konum", value: \.shortPath) { f in
                Text(f.fileURLs.isEmpty ? f.shortPath : "\(f.displayName) · \(f.shortPath)")
                    .font(.callout).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
                    .help(f.url.path)
            }
            .width(min: 140, ideal: 260)
            TableColumn("Son Değişiklik", value: \.modifiedSort) { f in
                HStack(spacing: 6) {
                    Text(f.modified.map { $0.formatted(date: .abbreviated, time: .omitted) } ?? "—")
                        .foregroundStyle(.secondary)
                    if f.isRecent {
                        Text("Yeni").foregroundStyle(KTTheme.warning).fontWeight(.medium)
                            .help("Son \(settings.creativeMinAgeDays) gün içinde kullanıldı")
                    }
                }
                .font(.callout)
            }
            .width(min: 110, ideal: 150)
            TableColumn("Boyut", value: \.size) { f in
                Text(f.size.formattedBytes).font(.ktMono).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 70, ideal: 90)
        }
        .contextMenu(forSelectionType: UUID.self) { ids in
            let items = scanner.findings.filter { ids.contains($0.id) }
            if !items.isEmpty {
                let allOn = items.allSatisfy { scanner.selection.contains($0.id) }
                Button(allOn ? "Seçimi Kaldır" : "Seç") { scanner.setSelected(items, !allOn) }
                Divider()
                Button("Finder'da Göster") {
                    NSWorkspace.shared.activateFileViewerSelecting(items.map { $0.fileURLs.first ?? $0.url })
                }
                Button("Yolu Kopyala") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(items.map { $0.url.path }.joined(separator: "\n"), forType: .string)
                }
            }
        } primaryAction: { ids in
            let items = scanner.findings.filter { ids.contains($0.id) }
            if !items.isEmpty {
                NSWorkspace.shared.activateFileViewerSelecting(items.map { $0.fileURLs.first ?? $0.url })
            }
        }
        .frame(minHeight: 220)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(KTTheme.hairline.opacity(0.7), lineWidth: 0.5))
    }

    // MARK: Status bar

    private var statusBar: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 12) {
                Text("\(scanner.selectedFindings.count) öğe · \(scanner.selectedSize.formattedBytes) seçili")
                    .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                Spacer()
                if scanner.isDeleting { ProgressView().controlSize(.small) }
                Button { showConfirm = true } label: { Text("Seçilenleri Temizle") }
                    .buttonStyle(.borderedProminent)
                    .onReceive(NotificationCenter.default.publisher(for: .ktClean)) { _ in showConfirm = true }
                    .disabled(scanner.selection.isEmpty || scanner.isDeleting || scanner.isScanning)
            }
            .padding(.horizontal, KTTheme.pagePadding).padding(.vertical, 10)
        }
        .background(.bar)
    }
}
