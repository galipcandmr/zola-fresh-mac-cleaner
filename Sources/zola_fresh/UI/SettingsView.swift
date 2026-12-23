import AppKit
import SwiftUI

struct SettingsView: View {
  var body: some View {
    TabView {
      GeneralSettingsTab().tabItem { Label("Genel", systemImage: "gearshape") }
      CleaningSettingsTab().tabItem { Label("Temizlik", systemImage: "trash") }
      ProtectedTab().tabItem { Label("Koruma", systemImage: "shield") }
      PermissionsSettingsTab().tabItem { Label("İzinler", systemImage: "lock.shield") }
      AboutSettingsTab().tabItem { Label("Hakkında", systemImage: "info.circle") }
    }
    .environmentObject(AppSettings.shared)
    .environmentObject(CleanEngine.shared)
    .frame(width: 520, height: 400)
  }
}

private struct GeneralSettingsTab: View {
  @EnvironmentObject var settings: AppSettings

  var body: some View {
    Form {
      Section {
        Toggle(
          "Oturum açıldığında başlat",
          isOn: Binding(get: { settings.launchAtLogin }, set: { settings.launchAtLogin = $0 }))
        Toggle("Dock'ta göster", isOn: $settings.showInDock)
      } footer: {
        Text("Dock'u kapatırsan Zola Fresh yalnızca menü çubuğunda çalışır.").foregroundStyle(
          .secondary)
      }
      Section {
        Picker("Otomatik analiz", selection: $settings.autoScanHours) {
          Text("Kapalı").tag(0)
          ForEach([1, 3, 6, 12, 24], id: \.self) { Text("\($0) saatte bir").tag($0) }
        }
        Stepper(value: $settings.reminderThresholdGB, in: 1...500) {
          LabeledContent("Hatırlatma eşiği") {
            Text("\(settings.reminderThresholdGB) GB").monospacedDigit()
          }
        }
      } footer: {
        Text(
          "Arka planda belirli aralıklarla analiz yapılır. Temizlenebilir alan eşiği aşarsa bildirim gönderilir."
        ).foregroundStyle(.secondary)
      }
    }
    .formStyle(.grouped)
  }
}

private struct CleaningSettingsTab: View {
  @EnvironmentObject var settings: AppSettings

  var body: some View {
    Form {
      Section {
        Toggle("Kalıcı olarak sil", isOn: $settings.permanentDelete)
      } footer: {
        Text(
          settings.permanentDelete
            ? "Dosyalar Çöp Kutusu'na uğramadan silinir ve geri alınamaz."
            : "Dosyalar Çöp Kutusu'na taşınır; gerekirse geri alabilirsin."
        )
        .foregroundStyle(
          settings.permanentDelete ? AnyShapeStyle(KTTheme.warning) : AnyShapeStyle(.secondary))
      }
      Section {
        Picker("Proje önizleme ve render yaşı", selection: $settings.creativeMinAgeDays) {
          Text("Tümü").tag(0)
          ForEach([3, 7, 14, 30], id: \.self) { Text("\($0) günden eski").tag($0) }
        }
      } footer: {
        Text(
          "Disklerdeki önizleme ve render klasörleri en az bu kadar süredir değişmediyse önerilir. Devam eden projeler korunur."
        ).foregroundStyle(.secondary)
      }
    }
    .formStyle(.grouped)
  }
}

private struct PermissionsSettingsTab: View {
  @State private var hasFDA = Permissions.hasFullDiskAccess

  var body: some View {
    Form {
      Section {
        LabeledContent("Tam Disk Erişimi") {
          HStack(spacing: 6) {
            Image(systemName: hasFDA ? "checkmark.circle.fill" : "xmark.circle.fill")
              .foregroundStyle(hasFDA ? KTTheme.success : KTTheme.warning)
            Text(hasFDA ? "Verildi" : "Verilmedi")
          }
        }
        HStack {
          Button("Ayarları Aç") { Permissions.openFullDiskAccessSettings() }
          Button("Durumu Yenile") { hasFDA = Permissions.hasFullDiskAccess }
        }
      } footer: {
        Text(
          "Safari, Mail ve bazı uygulama önbelleklerini görebilmek için Sistem Ayarları > Gizlilik ve Güvenlik > Tam Disk Erişimi bölümünden Zola Fresh'e izin ver."
        ).foregroundStyle(.secondary)
      }
    }
    .formStyle(.grouped)
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
    { _ in
      hasFDA = Permissions.hasFullDiskAccess
    }
  }
}

private struct AboutSettingsTab: View {
  @EnvironmentObject var engine: CleanEngine

  var body: some View {
    VStack(spacing: 6) {
      Image(nsImage: NSApp.applicationIconImage)
        .resizable().frame(width: 96, height: 96)
      Text("Zola Fresh").font(.title.weight(.semibold)).padding(.top, 4)
      let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
      Text("Sürüm \(v)").font(.callout).foregroundStyle(.secondary)
      Text("Açık kaynak · MIT").font(.callout).foregroundStyle(.secondary)
      Divider().frame(width: 220).padding(.vertical, 10)
      Text("Toplam işlenen alan").font(.caption).foregroundStyle(.secondary)
      Text(engine.lifetimeFreed.formattedBytes)
        .font(.ktDisplay(28, weight: .light))
        .contentTransition(.numericText())
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .padding()
  }
}

struct ProtectedTab: View {
  @State private var paths = UserDefaults.standard.stringArray(forKey: "protectedPaths") ?? []
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("Korunan dosya ve klasörler").font(.title2.bold())
      Text(
        "Temizlik araçları bu konumları ve onları içeren klasörleri kaldırmaz. Değişiklikten sonra tekrar tara."
      ).foregroundStyle(.secondary)
      List(paths, id: \.self) { path in
        HStack {
          Text(path).lineLimit(1).truncationMode(.middle).help(path)
          Spacer()
          Button {
            paths.removeAll { $0 == path }
          } label: {
            Image(systemName: "minus.circle")
          }.buttonStyle(.plain)
        }
      }
      Button("Koruma ekle…") {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.allowsMultipleSelection = true
        if p.runModal() == .OK {
          paths = Array(
            Set(paths + p.urls.map { $0.resolvingSymlinksInPath().standardizedFileURL.path })
          ).sorted()
        }
      }
    }.padding().onChange(of: paths) { _, value in
      UserDefaults.standard.set(value, forKey: "protectedPaths")
    }
  }
}
