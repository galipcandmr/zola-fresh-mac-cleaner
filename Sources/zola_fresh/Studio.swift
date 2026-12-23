import AVFoundation
import SwiftUI

func clockText(_ t: Double) -> String {
  let n = Int(max(0, min(t, 99_999_999)))
  return n >= 3600
    ? String(format: "%d:%02d:%02d", n / 3600, n / 60 % 60, n % 60)
    : String(format: "%02d:%02d", n / 60, n % 60)
}
struct Studio: View {
  @ObservedObject var q = Queue.shared
  @State var hover = false
  @State var log = false
  @State var trash = Set<URL>()
  @State var confirmTrash = false
  var body: some View {
    VStack(spacing: 22) {
      HStack {
        VStack(alignment: .leading, spacing: 6) {
          Text("Video sıkıştır").font(.system(size: 27, weight: .bold))
          Text("4K  →  1080p     /     HEVC     /     VideoToolbox").fontWeight(.medium)
            .foregroundStyle(mist)
        }
        Spacer()
        Label("Yerel işlem", systemImage: "lock.fill").font(.caption.bold()).foregroundStyle(sea)
          .ktPanel(padding: 9, radius: 20)
      }
      HStack(spacing: 16) {
        queue
        settings.frame(width: 280)
      }
      footer
    }.padding(25).buttonStyle(.plain)
      .sheet(isPresented: $log) {
        VStack(alignment: .leading) {
          HStack {
            Text("İşlem notları").font(.title2.bold())
            Spacer()
            Button("Kapat") { log = false }
          }
          List(q.notes.indices, id: \.self) { i in Text(q.notes[i]).textSelection(.enabled) }
        }.padding().frame(width: 600, height: 400)
      }
      .alert(
        "Seçilen \(trash.count) orijinal Çöp Kutusu’na taşınsın mı?", isPresented: $confirmTrash
      ) {
        Button("Taşı", role: .destructive) { q.trash(trash) }
        Button("Vazgeç", role: .cancel) {}
      } message: {
        Text(
          "Önce çıktıları izle. 1080p kopyalar kurgu projelerindeki kaynakların yerini almaz. Yer, Çöp Kutusu boşaltıldığında açılır."
        )
      }
  }
  var queue: some View {
    VStack(spacing: 16) {
      HStack {
        Text("Video kuyruğu").font(.title3.bold())
        Text("\(q.jobs.count)").fontWeight(.bold).foregroundStyle(sea).padding(.horizontal, 7)
          .padding(.vertical, 3).background(sea.opacity(0.1), in: Capsule())
        Spacer()
        if !q.jobs.isEmpty || !q.notes.isEmpty {
          Button {
            q.exportReport()
          } label: {
            Image(systemName: "square.and.arrow.up")
          }.help("Kuyruk raporunu JSON olarak kaydet").disabled(q.busy)
          Button("Sıfırla") {
            q.jobs = []
            q.notes = []
            q.status = ""
          }.foregroundStyle(mist).disabled(q.busy)
        }
        Button {
          q.choose()
        } label: {
          Label("Ekle", systemImage: "plus").fontWeight(.bold).foregroundStyle(sea).ktPanel(
            padding: 8, radius: 9)
        }.disabled(q.busy).keyboardShortcut("o")
      }
      if q.jobs.isEmpty {
        Button {
          q.choose()
        } label: {
          VStack(spacing: 12) {
            ZStack {
              ForEach(0..<3) { i in
                Circle().stroke(sea.opacity(0.23 - Double(i) * 0.065)).frame(
                  width: CGFloat(84 + 26 * i))
              }
              RoundedRectangle(cornerRadius: 19).fill(flow).frame(width: 62, height: 62).shadow(
                color: sea.opacity(0.22), radius: 22)
              Image(systemName: "film.stack.fill").font(.system(size: 27)).foregroundStyle(
                Color.black.opacity(0.73))
            }.padding(.bottom, 6)
            Text(q.busy ? "Videolar taranıyor…" : "Video veya klasör bırak").font(
              .system(size: 19, weight: .bold))
            Text("Alt klasörler de taranır. Orijinaller korunur.").foregroundStyle(mist)
            Text("Dosya seç").fontWeight(.bold).foregroundStyle(sea).padding(.horizontal, 19)
              .padding(.vertical, 10).background(sea.opacity(0.10), in: Capsule()).padding(.top, 8)
          }.frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
        }.disabled(q.busy)
          .background(sea.opacity(hover ? 0.11 : 0.018), in: RoundedRectangle(cornerRadius: 16))
          .overlay(
            RoundedRectangle(cornerRadius: 16).strokeBorder(
              sea.opacity(hover ? 1 : 0.26), style: StrokeStyle(lineWidth: 1, dash: [6, 6])))
      } else {
        ScrollView {
          LazyVStack(spacing: 9) {
            ForEach($q.jobs) { $j in
              let rowID = j.id
              JobRow(job: $j, progress: q.active[j.id], busy: q.busy) {
                trash = [rowID]
                confirmTrash = true
              } remove: {
                q.jobs.removeAll { $0.id == rowID }
              }
            }
          }.padding(1)
        }.overlay(RoundedRectangle(cornerRadius: 14).stroke(hover ? sea : .clear))
      }
      HStack {
        if !q.notes.isEmpty {
          Button("\(q.notes.count) not ›") { log = true }.foregroundStyle(.orange)
        }
        if !q.jobs.isEmpty {
          Button("Tümünü seç") { for i in q.jobs.indices { q.jobs[i].selected = true } }.disabled(
            q.busy)
          Button("Seçimi kaldır") { for i in q.jobs.indices { q.jobs[i].selected = false } }
            .disabled(q.busy)
        } else {
          Text("MOV   ·   MP4   ·   MKV   ·   MXF")
        }
        Spacer()
        Text("\(q.pending.count) seçili   ·   \(q.jobs.filter{$0.result != nil}.count) hazır")
          .foregroundStyle(sea)
      }.font(.callout.weight(.medium)).foregroundStyle(mist)
    }.ktPanel(padding: 18, radius: 19)
      .dropDestination(for: URL.self) { urls, _ in
        guard !q.busy else { return false }
        q.add(urls)
        return true
      } isTargeted: {
        hover = $0
      }
  }
  func mode(_ fast: Bool, _ title: String, _ icon: String) -> some View {
    let on = q.fast == fast
    return Button {
      q.fast = fast
    } label: {
      Label(title, systemImage: icon).fontWeight(.semibold).frame(maxWidth: .infinity).frame(
        height: 38
      ).foregroundStyle(on ? sea : mist)
        .background(
          (on ? sea : Color.white).opacity(on ? 0.10 : 0.04), in: RoundedRectangle(cornerRadius: 10)
        )
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(on ? sea.opacity(0.5) : .clear))
    }
  }
  var settings: some View {
    VStack(alignment: .leading, spacing: 14) {
      Label("İşlem ayarları", systemImage: "slider.horizontal.3").font(.title3.bold())
      HStack {
        mode(true, "Hızlı", "bolt.fill")
        mode(false, "Klasik", "diamond.fill")
      }
      Text(q.fast ? "Hız öncelikli HEVC kodlama" : "Zola Compress 2.3 kalite ayarı")
        .foregroundStyle(mist)
      Divider()
      spec("Ölçekleme", "Lanczos")
      spec("Bit hızı", "30–45 Mbps")
      spec("Ses ve FPS", "Kaynakla aynı")
      Divider()
      HStack {
        Text("Performans")
        Spacer()
        Picker("", selection: $q.single) {
          Text("Otomatik").tag(false)
          Text("Tek video").tag(true)
        }.labelsHidden().fixedSize()
      }
      Label("\(q.ram) GB  ·  \(q.cores) çekirdek  ·  En çok \(q.lanes) video", systemImage: "cpu")
        .foregroundStyle(sea).font(.callout)
      Toggle("Tam doğrulama", isOn: $q.full).toggleStyle(.switch).controlSize(.small)
      Text(
        q.full
          ? "Çıktının tüm kareleri okunur."
          : "Süre, kare, ses, renk ve örnek sahneler kontrol edilir."
      ).font(.callout).foregroundStyle(mist).fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
      Text("Kayıt konumu").fontWeight(.medium).foregroundStyle(mist)
      HStack {
        Button {
          q.choose(true)
        } label: {
          HStack {
            Image(systemName: "folder").foregroundStyle(sea)
            Text(q.folder?.lastPathComponent ?? "Videonun yanına").lineLimit(1)
            Spacer()
            Image(systemName: "chevron.right")
          }.ktPanel(padding: 11, radius: 9)
        }.help(q.folder?.path ?? "Başka klasör seç")
        if q.folder != nil {
          Button {
            q.folder = nil
          } label: {
            Image(systemName: "arrow.uturn.backward")
          }
        }
      }
    }.ktPanel(padding: 18, radius: 19).disabled(q.busy)
  }
  func spec(_ label: String, _ value: String) -> some View {
    HStack {
      Text(label).foregroundStyle(mist)
      Spacer()
      Text(value).fontWeight(.semibold)
    }
  }
  var footer: some View {
    HStack(spacing: 14) {
      VStack(alignment: .leading, spacing: 5) {
        if !q.active.isEmpty {
          let elapsed = Date().timeIntervalSince(q.began)
          let done =
            q.completedSeconds
            + q.jobs.reduce(0) { $0 + ($1.clip.seconds * (q.active[$1.id] ?? 0)) }
          Text(q.status).bold()
          Text(
            done > 0 && elapsed > 0.6
              ? String(
                format: "%.1f×   ·   Yaklaşık %@ kaldı", done / elapsed,
                clockText((q.totalSeconds - done) * elapsed / done)) : "Hız ölçülüyor…"
          ).foregroundStyle(sea)
        } else if !q.pending.isEmpty {
          let size = q.pending.reduce(Int64(0)) { $0 + $1.clip.stamp.bytes }
          let estimate = q.pending.reduce(Int64(0)) { $0 + $1.clip.estimate }
          Text("\(size.formattedBytes)   →   ~\(estimate.formattedBytes)").fontWeight(.bold)
          Text("Tahmini fark   \((size-estimate).formattedBytes)").foregroundStyle(mist)
        } else if !q.candidates.isEmpty {
          Text(
            "Boyut farkı   \(q.candidates.reduce(Int64(0)){$0+($1.result?.gain ?? 0)}.formattedBytes)"
          ).foregroundStyle(sea).bold()
          Text("Orijinaller hâlâ diskte.").foregroundStyle(mist)
        } else {
          Label(
            q.status.isEmpty ? "Orijinallerin üzerine yazılmaz" : q.status,
            systemImage: "checkmark.shield"
          ).foregroundStyle(mist)
        }
      }.monospacedDigit()
      Spacer()
      if !q.candidates.isEmpty && !q.busy {
        Button("Tüm uygun orijinalleri taşı…") {
          trash = Set(q.candidates.map { $0.id })
          confirmTrash = true
        }.foregroundStyle(mist)
      }
      let enabled = q.busy || !q.pending.isEmpty
      Button {
        if q.busy { q.cancel() } else { q.start() }
      } label: {
        Label(q.busy ? "Durdur" : "Sıkıştır", systemImage: q.busy ? "stop.fill" : "play.fill").font(
          .system(size: 15, weight: .bold)
        ).frame(width: 202, height: 46).foregroundStyle(Color.black.opacity(0.82)).background(
          flow, in: RoundedRectangle(cornerRadius: 13))
      }.disabled(!enabled).opacity(enabled ? 1 : 0.56)
    }.frame(height: 48)
  }
}
struct JobRow: View {
  @Binding var job: Job
  let progress: Double?, busy: Bool, trash: () -> Void, remove: () -> Void
  @State var thumb: NSImage?
  var body: some View {
    let v = job.clip
    HStack(spacing: 12) {
      if job.result == nil { Toggle("", isOn: $job.selected).labelsHidden().disabled(busy) }
      Group {
        if let thumb {
          Image(nsImage: thumb).resizable().scaledToFill()
        } else {
          Image(systemName: "film")
        }
      }.frame(width: 58, height: 68).background(.black.opacity(0.25)).clipShape(
        RoundedRectangle(cornerRadius: 8))
      VStack(alignment: .leading, spacing: 6) {
        Text(v.url.lastPathComponent).bold().lineLimit(1).truncationMode(.middle).help(v.url.path)
        Text(
          "\(clockText(v.seconds))  ·  \(v.w)×\(v.h)  ·  \(String(format:"%.2f",v.fps)) fps  ·  \(v.ten ? 10:8) bit"
        ).foregroundStyle(mist).font(.caption)
        if let p = progress {
          HStack {
            ProgressView(value: p)
            Text(p >= 0.95 ? "Kontrol" : "%\(Int(p*100))").font(.caption)
          }
        } else if let a = job.result {
          Text(
            "\(v.stamp.bytes.formattedBytes) → \(a.output.stamp.bytes.formattedBytes)  ·  \(job.trashed ? "Kaynak Çöp’te":"Doğrulandı")"
          ).foregroundStyle(sea)
        } else if !job.message.isEmpty {
          Text(job.message).foregroundStyle(.orange).lineLimit(2).help(job.message)
        } else {
          Text("\(v.stamp.bytes.formattedBytes) → ~\(v.estimate.formattedBytes)  ·  \(v.rate) Mbps")
            .foregroundStyle(v.estimate >= v.stamp.bytes ? Color.orange : sea)
        }
      }
      Spacer(minLength: 0)
      if let a = job.result {
        Button {
          NSWorkspace.shared.open(a.output.url)
        } label: {
          Image(systemName: "play.circle.fill")
        }.help("Çıktıyı izle")
        if !job.trashed && a.gain > 0 {
          Button(action: trash) { Image(systemName: "trash") }.disabled(busy).help(
            "Orijinali Çöp Kutusu’na taşı")
        }
      }
      Button {
        NSWorkspace.shared.activateFileViewerSelecting([job.result?.output.url ?? v.url])
      } label: {
        Image(systemName: "folder")
      }.help("Finder’da göster")
      Button(action: remove) { Image(systemName: "xmark") }.disabled(busy).help("Kuyruktan çıkar")
    }.ktPanel(padding: 12, radius: 13)
      .task(id: v.url) {
        guard thumb == nil else { return }
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: v.url))
        gen.maximumSize = CGSize(width: 160, height: 160)
        gen.appliesPreferredTrackTransform = true
        if let frame = try? await gen.image(at: .zero) {
          thumb = NSImage(cgImage: frame.image, size: .zero)
        }
      }
  }
}
