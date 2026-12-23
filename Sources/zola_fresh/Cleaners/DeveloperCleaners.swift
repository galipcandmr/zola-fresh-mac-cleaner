import Foundation

enum DeveloperCleaners {
    static var all: [CleanerModule] {
        [
            SystemPathModule(
                id: "dev.xcodeDerivedData",
                name: "Xcode DerivedData",
                detail: "Xcode derleme çıktıları ve indeks dosyaları",
                icon: "hammer",
                group: .developer,
                relatedBundleIDs: ["com.apple.dt.Xcode"],
                scanner: {
                    FileUtils.childItems(of: URL.library("Developer/Xcode/DerivedData"))
                }
            ),
            SystemPathModule(
                id: "dev.xcodeArchives",
                name: "Xcode Arşivleri",
                detail: "Xcode ile oluşturulmuş uygulama arşivleri (dağıtım için gerekli olabilir)",
                icon: "archivebox",
                group: .developer,
                enabledByDefault: false,
                risk: .caution,
                scanner: {
                    FileUtils.childItems(of: URL.library("Developer/Xcode/Archives"))
                }
            ),
            SystemPathModule(
                id: "dev.xcodeDeviceSupport",
                name: "Eski Cihaz Destek Dosyaları",
                detail: "90 günden eski iOS ve watchOS cihaz destek dosyaları",
                icon: "iphone",
                group: .developer,
                scanner: {
                    let dirs = [URL.library("Developer/Xcode/iOS DeviceSupport"),
                                URL.library("Developer/Xcode/watchOS DeviceSupport")]
                    return dirs.flatMap { FileUtils.childItems(of: $0, olderThanDays: 90) }
                }
            ),
            SystemPathModule(
                id: "dev.simulatorCaches",
                name: "Simülatör Önbellekleri",
                detail: "iOS simülatörlerinin önbellek klasörü",
                icon: "ipad.and.iphone",
                group: .developer,
                scanner: {
                    SystemPathModule.single(URL.library("Developer/CoreSimulator/Caches"))
                }
            ),
            SystemPathModule(
                id: "dev.xcodeCache",
                name: "Xcode Önbelleği",
                detail: "Xcode uygulama önbellek klasörü",
                icon: "internaldrive",
                group: .developer,
                scanner: {
                    SystemPathModule.single(URL.library("Caches/com.apple.dt.Xcode"))
                }
            ),
            SystemPathModule(
                id: "dev.homebrew",
                name: "Homebrew Önbelleği",
                detail: "Homebrew indirme önbelleği",
                icon: "mug",
                group: .developer,
                scanner: {
                    SystemPathModule.single(URL.library("Caches/Homebrew"))
                }
            ),
            SystemPathModule(
                id: "dev.npm",
                name: "npm Önbelleği",
                detail: "npm paket önbelleği (~/.npm/_cacache)",
                icon: "shippingbox",
                group: .developer,
                scanner: {
                    SystemPathModule.single(URL.home.appendingPathComponent(".npm/_cacache"))
                }
            ),
            SystemPathModule(
                id: "dev.yarn",
                name: "Yarn Önbelleği",
                detail: "Yarn paket önbelleği",
                icon: "shippingbox",
                group: .developer,
                scanner: {
                    SystemPathModule.single(URL.library("Caches/Yarn"))
                }
            ),
            SystemPathModule(
                id: "dev.pip",
                name: "pip Önbelleği",
                detail: "Python pip paket önbelleği",
                icon: "shippingbox",
                group: .developer,
                scanner: {
                    SystemPathModule.single(URL.library("Caches/pip"))
                }
            ),
            SystemPathModule(
                id: "dev.gradle",
                name: "Gradle Önbelleği",
                detail: "Gradle derleme ve bağımlılık önbelleği (~/.gradle/caches)",
                icon: "cube",
                group: .developer,
                enabledByDefault: false,
                scanner: {
                    SystemPathModule.single(URL.home.appendingPathComponent(".gradle/caches"))
                }
            ),
            SystemPathModule(
                id: "dev.cocoapods",
                name: "CocoaPods Önbelleği",
                detail: "CocoaPods paket önbelleği",
                icon: "cube.box",
                group: .developer,
                scanner: {
                    SystemPathModule.single(URL.library("Caches/CocoaPods"))
                }
            ),
        ]
    }
}
