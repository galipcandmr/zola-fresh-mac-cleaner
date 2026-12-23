import SwiftUI
import AppKit

struct MenuBarView: View {
    @EnvironmentObject var engine: CleanEngine
    @EnvironmentObject var settings: AppSettings
    @Environment(\.openWindow) private var openWindow
    @State private var boot: VolumeInfo? = VolumeInfo.boot
    @State private var externals: [VolumeInfo] = VolumeInfo.mounted().filter { !$0.isBoot }
    @State private var scope: Scope? = nil
    @State private var confirming = false

    enum Scope {
        case quick, creative
        var groups: Set<CleanerGroup> { self == .quick ? Set(CleanerGroup.allCases) : [.creative] }
    }

    var body: some View {
        VStack(spacing: 10) {
            header
            actions
            if !externals.isEmpty { volumesSection }
            footer
        }
        .padding(12)
        .frame(width: 320)
        .animation(KTTheme.motion, value: engine.phase)
        .animation(KTTheme.motion, value: confirming)
        .onAppear { refresh() }
        .onChange(of: engine.phase) { _, p in
            if case .cleaned = p { refresh() }
        }
    }

    private func refresh() {
        boot = VolumeInfo.boot
        externals = VolumeInfo.mounted().filter { !$0.isBoot }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Zola Fresh").font(.headline)
                Spacer()
                Text(boot?.name ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            if let boot {
                Text(boot.available.formattedBytes)
                    .font(.ktDisplay(34, weight: .light))
                    .contentTransition(.numericText())
                KTUsageBar(fraction: boot.usedFraction, height: 6)
                Text("\(boot.available.formattedBytes) boş / \(boot.total.formattedBytes)")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .ktGlass()
    }

    // MARK: Actions

    private var actions: some View {
        VStack(spacing: 0) {
            actionRow(.quick, symbol: "bolt.fill", color: KTTheme.accent, title: "Hızlı Temizlik",
                      idleSubtitle: "Tüm modülleri analiz et")
            Divider().padding(.leading, 52)
            actionRow(.creative, symbol: "film.stack", color: KTTheme.color(for: .creative), title: "Kurgu Önbellekleri",
                      idleSubtitle: "Premiere, After Effects, Photoshop")
            statusBlock
        }
        .padding(.vertical, 4)
        .ktGlass()
    }

    private func actionRow(_ s: Scope, symbol: String, color: Color, title: String, idleSubtitle: String) -> some View {
        let active = scope == s
        let scanned = active && engine.phase == .scanned
        let total = engine.selectedTotal(groups: s.groups)
        return HStack(spacing: 10) {
            KTSymbolTile(systemName: symbol, color: color, size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.callout.weight(.medium))
                Text(scanned ? (total > 0 ? "\(total.formattedBytes) bulundu" : "Temizlenecek bir şey yok") : idleSubtitle)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 6)
            if scanned && total > 0 && !confirming {
                Button("Temizle") { confirming = true }
                    .controlSize(.small).buttonStyle(.borderedProminent)
            } else if !active {
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .contentShape(Rectangle())
        .ktRowHover()
        .onTapGesture { if !engine.isBusy && !active { start(s) } }
        .opacity(scope != nil && !active ? 0.5 : 1)
    }

    private func start(_ s: Scope) {
        scope = s
        confirming = false
        engine.scan(groups: s.groups)
    }

    @ViewBuilder
    private var statusBlock: some View {
        switch engine.phase {
        case .scanning(let cur, let f), .cleaning(let cur, let f):
            let scanning: Bool = { if case .scanning = engine.phase { return true } else { return false } }()
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(scanning ? "Analiz ediliyor…" : "Temizleniyor…").font(.caption.weight(.medium))
                    Spacer()
                    Button("İptal") { engine.cancel(); scope = nil }.controlSize(.small)
                }
                ProgressView(value: f)
                Text(cur).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
        case .cleaned(let freed, let failures) where scope != nil:
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(KTTheme.success)
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(freed.formattedBytes) işlendi").font(.callout.weight(.medium))
                    if failures > 0 { Text("\(failures) öğe silinemedi").font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                Button("Tamam") { scope = nil; engine.reset() }.controlSize(.small)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
        case .scanned where scope != nil && confirming:
            confirmRow
        case .scanned where scope != nil && engine.selectedTotal(groups: scope!.groups) == 0:
            HStack {
                Spacer()
                Button("Tamam") { scope = nil; engine.reset() }.controlSize(.small)
            }
            .padding(.horizontal, 12).padding(.bottom, 6)
        default:
            EmptyView()
        }
    }

    private var confirmRow: some View {
        let groups = scope?.groups ?? []
        let total = engine.selectedTotal(groups: groups)
        let apps = engine.runningBlockingApps()
        return VStack(alignment: .leading, spacing: 8) {
            Divider()
            Text("\(total.formattedBytes) " + (settings.permanentDelete ? "kalıcı olarak silinecek." : "Çöp Kutusu'na taşınacak."))
                .font(.callout)
            if !apps.isEmpty {
                Label("Açık uygulamalar: \(apps.joined(separator: ", "))", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(KTTheme.warning)
            }
            HStack {
                Spacer()
                Button("Vazgeç") { confirming = false }.controlSize(.small)
                Button("Temizle") { confirming = false; engine.clean(groups: groups) }
                    .controlSize(.small).buttonStyle(.borderedProminent)
            }
        }
        .padding(.horizontal, 12).padding(.bottom, 8)
    }

    // MARK: Volumes

    private var volumesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(externals) { v in
                HStack(spacing: 8) {
                    Image(systemName: "externaldrive.fill").foregroundStyle(.secondary).frame(width: 18)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(v.name).font(.caption.weight(.medium)).lineLimit(1)
                            Spacer()
                            Text("\(v.available.formattedBytes) boş")
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        KTUsageBar(fraction: v.usedFraction, height: 4)
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .ktGlass()
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: 6) {
            Divider()
            HStack(spacing: 0) {
                Button("Zola Fresh'i Aç") {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                Spacer()
                SettingsLink { Text("Ayarlar") }
                    .simultaneousGesture(TapGesture().onEnded { NSApp.activate(ignoringOtherApps: true) })
                Spacer().frame(width: 14)
                Button("Çık") { NSApp.terminate(nil) }
            }
            .buttonStyle(.plain)
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
        }
    }
}
