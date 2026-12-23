import Foundation

/// A mounted disk (internal SSD, external HDD/SSD, USB stick...).
struct VolumeInfo: Identifiable, Hashable {
    let url: URL
    let name: String
    let total: Int64
    let available: Int64
    let isInternal: Bool
    let isRemovable: Bool
    let isBoot: Bool

    var id: String { url.path }
    var used: Int64 { max(0, total - available) }
    var usedFraction: Double { total > 0 ? Double(used) / Double(total) : 0 }
    var icon: String { isBoot ? "internaldrive.fill" : (isRemovable ? "externaldrive.fill.badge.minus" : "externaldrive.fill") }

    static func mounted() -> [VolumeInfo] {
        let keys: [URLResourceKey] = [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
                                      .volumeAvailableCapacityKey, .volumeIsInternalKey, .volumeIsRemovableKey,
                                      .volumeIsRootFileSystemKey, .volumeIsBrowsableKey, .volumeIsLocalKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        return urls.compactMap { url in
            guard let v = try? url.resourceValues(forKeys: Set(keys)), v.volumeIsBrowsable != false else { return nil }
            // hide system helper volumes like /System/Volumes/Data duplicates
            if url.path.hasPrefix("/System/Volumes") { return nil }
            let avail = v.volumeAvailableCapacityForImportantUsage.map { Int64($0) } ?? Int64(v.volumeAvailableCapacity ?? 0)
            return VolumeInfo(url: url,
                              name: v.volumeName ?? url.lastPathComponent,
                              total: Int64(v.volumeTotalCapacity ?? 0),
                              available: avail,
                              isInternal: v.volumeIsInternal ?? false,
                              isRemovable: v.volumeIsRemovable ?? false,
                              isBoot: v.volumeIsRootFileSystem ?? (url.path == "/"))
        }
        .filter { $0.total > 0 }
        .sorted { ($0.isBoot ? 0 : 1, $0.name) < ($1.isBoot ? 0 : 1, $1.name) }
    }

    static var boot: VolumeInfo? { mounted().first(where: { $0.isBoot }) }
}
