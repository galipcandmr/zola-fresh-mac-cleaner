import SwiftUI

@MainActor final class AIReviewModel: ObservableObject {
  static let shared = AIReviewModel()
  @Published var items = [AIItem]()
  @Published var selected = Set<String>()
  @Published var busy = false
  @Published var state = "Tarama yalnızca dosya adlarını ve özelliklerini okur."
  @Published var days = 14
  @Published var locked = Set<AITool>()
  @Published var scanned = false
  func refresh() {
    locked = Set(AITool.allCases.filter { $0.running })
    selected.subtract(items.filter { locked.contains($0.tool) }.map(\.id))
  }
  var chosen: [AIItem] { items.filter { selected.contains($0.id) && !locked.contains($0.tool) } }
  func scan() {
    guard !busy else { return }
    busy = true
    selected = []
    items = []
    refresh()
    state = "Önbellek yapıları ve günlük tarihleri kontrol ediliyor…"
    let age = days
    Task {
      items = await Task.detached(priority: .utility) { AIItem.scan(days: age) }.value
      refresh()
      busy = false
      scanned = true
      state =
        items.isEmpty
        ? "Erişilebilen konumlarda uygun öğe yok."
        : "Açık uygulamaları ⌘Q ile kapat. Önbellekler yeniden oluşabilir."
    }
  }
  func clean() {
    guard !busy else { return }
    let list = chosen
    busy = true
    state = "Seçim yeniden kontrol ediliyor…"
    Task {
      let moved = await Task.detached(priority: .utility) {
        var ids = Set<String>()
        for item in list {
          do {
            try item.moveToTrash()
            ids.insert(item.id)
          } catch { continue }
        }
        return ids
      }.value
      items.removeAll { moved.contains($0.id) }
      selected = []
      busy = false
      refresh()
      state =
        "\(moved.count) öğe Çöp Kutusu’na taşındı. \(list.count-moved.count) öğe atlandı. Değişen veya kilitlenen öğeler için yeniden tara."
    }
  }
}
struct AIReview: View {
  @ObservedObject var model = AIReviewModel.shared
  @State private var confirm = false
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        VStack(alignment: .leading, spacing: 6) {
          Text("Yapay Zekâ Araçları").font(.system(size: 26, weight: .bold))
          Text("Claude   /   Antigravity   /   Codex").foregroundStyle(mist)
        }
        Spacer()
        if model.busy { ProgressView().controlSize(.small) }
        Button {
          model.scan()
        } label: {
          Label(model.scanned ? "Yeniden tara" : "Artıkları tara", systemImage: "magnifyingglass")
            .bold().padding(.horizontal, 17).frame(height: 39).foregroundStyle(.black).background(
              flow, in: RoundedRectangle(cornerRadius: 11))
        }.buttonStyle(.plain).disabled(model.busy)
      }
      VStack(alignment: .leading, spacing: 9) {
        Label(
          "Projeler, sohbetler, oturumlar ve ayarlar tarama dışında.",
          systemImage: "checkmark.shield.fill"
        ).foregroundStyle(sea).bold()
        Text(
          "Yalnızca tanınan web, kod ve grafik önbellekleri ile eski günlükler listelenir. Önbellekler temizlenirse bazı içerikler tekrar indirilebilir."
        ).foregroundStyle(mist).fixedSize(horizontal: false, vertical: true)
        HStack {
          Text("Günlük yaş sınırı")
          Picker("", selection: $model.days) {
            ForEach([7, 14, 30, 60], id: \.self) { n in Text("\(n) günden eski").tag(n) }
          }.labelsHidden().fixedSize().disabled(model.busy)
          Spacer()
          Text("Önbelleklerde yaş sınırı yok").foregroundStyle(mist).font(.callout)
        }
      }.ktPanel(padding: 15)
      ScrollView {
        LazyVStack(spacing: 12) {
          ForEach(AITool.allCases, id: \.self) { tool in card(tool) }
        }
      }
      Divider()
      HStack {
        VStack(alignment: .leading, spacing: 4) {
          Text(
            "\(model.chosen.count) seçili   ·   \(model.chosen.reduce(Int64(0)){$0+$1.bytes}.formattedBytes)"
          ).bold()
          Text(model.state).font(.callout).foregroundStyle(mist).fixedSize(
            horizontal: false, vertical: true)
        }
        Spacer()
        Button {
          confirm = true
        } label: {
          Label("Çöp Kutusu’na taşı…", systemImage: "trash")
        }.controlSize(.large).disabled(model.busy || model.chosen.isEmpty)
      }
    }.padding(24)
      .onAppear { model.refresh() }
      .onReceive(
        NSWorkspace.shared.notificationCenter.publisher(
          for: NSWorkspace.didLaunchApplicationNotification)
      ) { _ in model.refresh() }
      .onReceive(
        NSWorkspace.shared.notificationCenter.publisher(
          for: NSWorkspace.didTerminateApplicationNotification)
      ) { _ in model.refresh() }
      .onChange(of: model.days) { _, _ in if model.scanned { model.scan() } }
      .alert("Seçilen \(model.chosen.count) öğe Çöp Kutusu’na taşınsın mı?", isPresented: $confirm)
    {
      Button("Taşı", role: .destructive) { model.clean() }
      Button("İptal", role: .cancel) {}
    } message: {
      Text(
        "Günlükler sorun gidermede faydalı olabilir. Kalıcı silme ayarı burada uygulanmaz. Disk alanı Çöp Kutusu boşaltıldığında açılır."
      )
    }
  }
  func card(_ tool: AITool) -> some View {
    let rows = model.items.filter { $0.tool == tool }
    let locked = model.locked.contains(tool)
    return VStack(alignment: .leading, spacing: 10) {
      HStack {
        Image(systemName: locked ? "lock.fill" : "cpu").foregroundStyle(locked ? Color.orange : sea)
        Text(tool.display).font(.headline)
        if locked { Text("Açık • korumalı").font(.caption).foregroundStyle(.orange) }
        Spacer()
        if model.scanned && !model.busy {
          Text(rows.reduce(Int64(0)) { $0 + $1.bytes }.formattedBytes).bold().foregroundStyle(sea)
        }
      }
      ForEach(rows) { item in
        Divider()
        HStack(spacing: 10) {
          Toggle(
            "",
            isOn: Binding(
              get: { model.selected.contains(item.id) },
              set: { on in
                if on { model.selected.insert(item.id) } else { model.selected.remove(item.id) }
              })
          ).labelsHidden().disabled(locked || model.busy)
          VStack(alignment: .leading, spacing: 3) {
            Text(item.title).fontWeight(.medium)
            Text(item.url.path.replacingOccurrences(of: URL.home.path, with: "~")).font(.caption)
              .foregroundStyle(mist).lineLimit(1).truncationMode(.middle).help(item.url.path)
          }
          Spacer()
          Text(item.bytes.formattedBytes).monospacedDigit()
          Button {
            FileUtils.revealInFinder(item.url)
          } label: {
            Image(systemName: "folder")
          }.buttonStyle(.plain).help("Finder’da göster")
        }
      }
    }.ktPanel(padding: 16)
  }
}
