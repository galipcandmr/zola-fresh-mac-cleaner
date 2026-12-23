import AppKit
import SwiftUI

enum SidebarItem: String, Hashable, CaseIterable {
  case ai, video, dashboard, smart, custom, creative, browsers, system, apps, developer
  case drives, diskUsage, largeFiles, uninstaller, startup

  var title: String {
    switch self {
    case .ai: return "Yapay Zekâ Araçları"
    case .video: return "Video sıkıştır"
    case .dashboard: return "Genel bakış"
    case .custom: return "Özel Temizlik"
    case .smart: return "Akıllı Temizlik"
    case .creative: return "Kurgu ve Tasarım"
    case .browsers: return "Tarayıcılar"
    case .system: return "Sistem"
    case .apps: return "Uygulamalar"
    case .developer: return "Geliştirici"
    case .drives: return "Kurgu Diskleri"
    case .diskUsage: return "Disk Analizi"
    case .largeFiles: return "Büyük ve Kopya Dosyalar"
    case .uninstaller: return "Uygulama Kaldırıcı"
    case .startup: return "Başlangıç Öğeleri"
    }
  }

  var icon: String {
    switch self {
    case .ai: return "cpu"
    case .video: return "film.stack.fill"
    case .dashboard: return "gauge.with.dots.needle.67percent"
    case .custom: return "slider.horizontal.3"
    case .smart: return "sparkles"
    case .creative: return "film.stack"
    case .browsers: return "globe"
    case .system: return "desktopcomputer"
    case .apps: return "square.grid.2x2"
    case .developer: return "hammer"
    case .drives: return "externaldrive"
    case .diskUsage: return "chart.pie"
    case .largeFiles: return "doc.on.doc"
    case .uninstaller: return "trash.square"
    case .startup: return "power.circle"
    }
  }

  var groups: Set<CleanerGroup>? {
    switch self {
    case .custom: return Set(CleanerGroup.allCases)
    case .creative: return [.creative]
    case .browsers: return [.browsers]
    case .system: return [.system]
    case .apps: return [.apps]
    case .developer: return [.developer]
    default: return nil
    }
  }

  var subtitle: String {
    switch self {
    case .custom: return "Tüm etkin modülleri tek seferde analiz et ve temizle."
    case .creative:
      return
        "Premiere, After Effects, Photoshop, Media Encoder ve diğer kurgu araçlarının önbellekleri."
    case .browsers: return "Tarayıcı önbellekleri, geçmiş ve çerezler."
    case .system: return "macOS sistem önbellekleri, günlükler ve geçici dosyalar."
    case .apps: return "Uygulama önbellekleri (Spotify, Slack, Discord vb.)."
    case .developer: return "Xcode, Homebrew, npm ve diğer geliştirici artıkları."
    default: return ""
    }
  }
}

@MainActor
final class NavigationModel: ObservableObject {
  static let shared = NavigationModel()
  @Published var selection: SidebarItem = .video
}

struct MainView: View {
  @EnvironmentObject var engine: CleanEngine
  @ObservedObject private var nav = NavigationModel.shared
  @State private var hasFDA = Permissions.hasFullDiskAccess
  @State private var fdaDismissed = false

  var body: some View {
    HStack(spacing: 0) {
      Rail(selection: $nav.selection)
      Divider().opacity(0.55)
      VStack(spacing: 0) {
        if nav.selection != .video && nav.selection != .ai && !hasFDA && !fdaDismissed { fdaNotice }
        detail.frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .frame(minWidth: 1090, minHeight: 700)
    .background(
      LinearGradient(
        colors: [
          Color(red: 0.055, green: 0.15, blue: 0.22), Color(red: 0.026, green: 0.044, blue: 0.096),
          Color(red: 0.085, green: 0.11, blue: 0.23),
        ], startPoint: .topLeading, endPoint: .bottomTrailing
      ).ignoresSafeArea()
    )
    .preferredColorScheme(.dark).tint(sea)
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
    { _ in
      hasFDA = Permissions.hasFullDiskAccess
    }
    .environmentObject(nav)
  }

  private var fdaNotice: some View {
    HStack(spacing: 10) {
      Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(KTTheme.warning)
      Text("Tam Disk Erişimi verilmedi; bazı önbellekler görünmeyebilir.")
        .font(.callout).lineLimit(1)
      Spacer(minLength: 8)
      Button("Ayarları Aç") { Permissions.openFullDiskAccessSettings() }
        .controlSize(.small)
      Button {
        fdaDismissed = true
      } label: {
        Image(systemName: "xmark")
      }
      .buttonStyle(.plain).foregroundStyle(.secondary)
      .help("Bu oturumda gizle")
    }
    .ktPanel(padding: 10, radius: 10)
    .padding(.horizontal, KTTheme.pagePadding).padding(.top, 10)
  }

  @ViewBuilder
  private var detail: some View {
    let item = nav.selection
    if let groups = item.groups {
      CleanerView(groups: groups, title: item.title, subtitle: item.subtitle)
        .id(item)
    } else {
      switch item {
      case .ai: AIReview()
      case .smart: Advisor()
      case .video: Studio()
      case .dashboard: DashboardView()
      case .drives: DrivesView()
      case .diskUsage: DiskUsageView()
      case .largeFiles: LargeFilesView()
      case .uninstaller: UninstallerView()
      case .startup: StartupItemsView()
      default: EmptyView()
      }
    }
  }
}

let sea = Color(red: 0.14, green: 0.91, blue: 0.89)
let mist = Color(red: 0.61, green: 0.71, blue: 0.82)
let flow = LinearGradient(
  colors: [sea, Color(red: 0.23, green: 0.68, blue: 1)], startPoint: .leading, endPoint: .trailing)
struct Rail: View {
  @Binding var selection: SidebarItem
  @State var disk = VolumeInfo.boot
  @ObservedObject var q = Queue.shared
  func section(_ name: String, _ items: [SidebarItem]) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(name).font(.system(size: 10, weight: .bold)).tracking(1.6).foregroundStyle(mist).padding(
        .leading, 11
      ).padding(.bottom, 4)
      ForEach(items, id: \.self) { item in
        let on = selection == item
        Button {
          selection = item
        } label: {
          HStack(spacing: 10) {
            Image(systemName: item.icon).frame(width: 18)
            Text(item == .largeFiles ? "Büyük ve kopya dosyalar" : item.title).font(
              .system(size: 13, weight: .medium)).lineLimit(1).minimumScaleFactor(0.86)
            Spacer(minLength: 0)
            if item == .video && q.busy { Circle().fill(sea).frame(width: 6, height: 6) }
          }.foregroundStyle(on ? sea : Color.white.opacity(0.83)).padding(.horizontal, 10).frame(
            height: 29
          ).contentShape(Rectangle())
            .background(
              on ? sea.opacity(0.115) : Color.clear, in: RoundedRectangle(cornerRadius: 9)
            ).ktRowHover()
        }.buttonStyle(.plain)
      }
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 10) {
        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 44, height: 44)
        (Text("Zola ").foregroundColor(.white) + Text("Fresh").foregroundColor(sea)).font(
          .system(size: 21, weight: .heavy))
      }.padding(.bottom, 5)
      section("ÇALIŞMA ALANI", [.video, .dashboard])
      section("TEMİZLİK", [.smart, .ai, .custom, .creative, .browsers, .system, .apps, .developer])
      section("ARAÇLAR", [.drives, .diskUsage, .largeFiles, .uninstaller, .startup])
      Spacer(minLength: 1)
      if let disk {
        VStack(alignment: .leading, spacing: 7) {
          HStack {
            Label(disk.name, systemImage: "internaldrive")
            Spacer()
            SettingsLink { Image(systemName: "gearshape") }.buttonStyle(.plain)
          }.fontWeight(.semibold)
          GeometryReader { g in
            Capsule().fill(.white.opacity(0.1)).overlay(alignment: .leading) {
              Capsule().fill(flow).frame(width: g.size.width * disk.usedFraction)
            }
          }.frame(height: 5)
          Text("\(disk.available.formattedBytes) boş  /  \(disk.total.formattedBytes)").font(
            .caption
          ).foregroundStyle(mist)
        }.padding(.horizontal, 10)
      }
    }.padding(.horizontal, 13).padding(.top, 18).padding(.bottom, 19).frame(width: 224).background(
      .black.opacity(0.13)
    )
    .onReceive(Timer.publish(every: 15, on: .main, in: .common).autoconnect()) { _ in
      disk = VolumeInfo.boot
    }
  }
}
