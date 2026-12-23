import SwiftUI

struct Advisor: View {
  @EnvironmentObject var engine: CleanEngine
  @EnvironmentObject var nav: NavigationModel
  @ObservedObject var queue = Queue.shared
  @AppStorage("minimumAge") var days = 7
  @State private var source: URL?
  @State private var scanned = false
  var groups: [ModuleResult] {
    engine.results.values.filter { $0.totalSize > 0 }.sorted { $0.totalSize > $1.totalSize }
  }
  var videoGain: Int64 {
    queue.pending.reduce(Int64(0)) { $0 + max(0, $1.clip.stamp.bytes - $1.clip.estimate) }
  }
  func scan() {
    guard !engine.isBusy, !queue.busy else { return }
    scanned = true
    let ids = Set(
      engine.modules.filter { engine.isEnabled($0) || $0.id == "system.downloadsInstallers" }.map(
        \.id))
    engine.scan(onlyModuleIDs: ids, smartDays: days)
    if let source { queue.add([source]) }
  }
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        HStack {
          VStack(alignment: .leading, spacing: 5) {
            Text("Akıllı Temizlik").font(.system(size: 27, weight: .bold))
            Text("Önce en çok yer kaplayanları incele.").foregroundStyle(mist)
          }
          Spacer()
          if engine.isBusy || queue.busy {
            Button("Durdur") {
              if engine.isBusy { engine.cancel() }
              if queue.busy { queue.cancel() }
            }
          } else {
            Button(action: scan) {
              Label(scanned ? "Tekrar tara" : "Mac’i tara", systemImage: "sparkles").bold()
                .foregroundStyle(.black).padding(.horizontal, 20).frame(height: 40).background(
                  flow, in: RoundedRectangle(cornerRadius: 12))
            }.buttonStyle(.plain)
          }
        }
        VStack(alignment: .leading, spacing: 12) {
          HStack {
            Label("Yakın tarihli öğeleri koru", systemImage: "shield.lefthalf.filled")
            Spacer()
            Picker("", selection: $days) {
              ForEach([3, 7, 14, 30], id: \.self) { n in Text("Son \(n) gün").tag(n) }
            }.labelsHidden().fixedSize()
          }
          Divider()
          HStack {
            Label("Video klasörü", systemImage: "film.stack")
            Spacer()
            Button(source?.lastPathComponent ?? "Klasör ekle…") {
              let p = NSOpenPanel()
              p.canChooseDirectories = true
              p.canChooseFiles = false
              if p.runModal() == .OK {
                source = p.url
                scanned = false
              }
            }
            if source != nil {
              Button {
                source = nil
              } label: {
                Image(systemName: "xmark")
              }
            }
          }
          Text(
            "Tarama, yakın zamanda değişen öğeleri ve bilinen açık uygulamaların önbelleklerini seçmez. Eski kurulum paketleri incelemeye ayrılır."
          ).font(.callout).foregroundStyle(mist).fixedSize(horizontal: false, vertical: true)
        }.ktPanel(padding: 16).disabled(engine.isBusy || queue.busy)
        if case .scanning(let current, let fraction) = engine.phase {
          ProgressView(current, value: fraction)
        } else if queue.busy {
          ProgressView(queue.status)
        }
        HStack(spacing: 12) {
          metric("Temizlik seçimi", engine.selectedTotal(), "checkmark.shield", sea)
          metric("İncelemeye ayrılan", engine.totalFound - engine.selectedTotal(), "eye", .orange)
          metric("Video tahmini", videoGain, "film.stack", .cyan)
        }
        HStack {
          Text("Alan önerileri").font(.title2.bold())
          Spacer()
          if !engine.results.isEmpty { Button("Dosyaları incele") { nav.selection = .custom } }
        }
        if videoGain > 0 {
          link(
            "1080p kuyruğu", "\(queue.pending.count) video • Tahmini boyut farkı", "film.stack",
            videoGain, .video)
        }
        if !engine.isBusy {
          ForEach(groups.prefix(8)) { r in
            if let m = engine.module(id: r.id) {
              let selected = engine.selectedSize(for: r.id)
              link(
                m.name,
                "\(m.group.title)  ·  \(r.items.count) öğe  ·  \(selected.formattedBytes) seçili",
                m.icon, r.totalSize,
                SidebarItem.allCases.first { $0.groups == [m.group] } ?? .custom)
            }
          }
        }
        if groups.isEmpty && !engine.isBusy {
          Text(
            scanned
              ? "Erişilebilen kategorilerde öğe bulunamadı."
              : "Mac’i tara ile başla. Tarama dosyaları değiştirmez."
          ).foregroundStyle(mist)
        }
        link(
          "Büyük ve kopya dosyalar", "Aynı içeriğe sahip dosyaları karşılaştır", "doc.on.doc", 0,
          .largeFiles)
        link(
          "Kurgu diskleri", "Harici disklerde eski render ve önizlemeleri bul", "externaldrive", 0,
          .drives)
      }.padding(26)
    }.onReceive(NotificationCenter.default.publisher(for: .ktAnalyze)) { _ in scan() }
  }
  func metric(_ name: String, _ value: Int64, _ symbol: String, _ color: Color) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Label(name, systemImage: symbol).foregroundStyle(mist)
      Text(value.formattedBytes).font(.system(size: 24, weight: .bold)).foregroundStyle(color)
    }.frame(maxWidth: .infinity, alignment: .leading).ktPanel(padding: 16)
  }
  func link(_ name: String, _ note: String, _ icon: String, _ bytes: Int64, _ target: SidebarItem)
    -> some View
  {
    Button {
      nav.selection = target
    } label: {
      HStack(spacing: 14) {
        Image(systemName: icon).foregroundStyle(sea).font(.title2).frame(width: 30)
        VStack(alignment: .leading, spacing: 4) {
          Text(name).fontWeight(.semibold)
          Text(note).font(.callout).foregroundStyle(mist)
        }
        Spacer()
        if bytes > 0 { Text(bytes.formattedBytes).bold() }
        Image(systemName: "chevron.right").foregroundStyle(mist)
      }.ktPanel(padding: 13).ktRowHover()
    }.buttonStyle(.plain)
  }
}
