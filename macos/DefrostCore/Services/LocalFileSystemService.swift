import Foundation

public final class LocalFileSystemService: Sendable {
    public init() {}

    public func defaultDirectory() -> String {
        let home = NSHomeDirectory()
        let projects = (home as NSString).appendingPathComponent("Projects")
        if FileManager.default.fileExists(atPath: projects) {
            return projects
        }
        let downloads = (home as NSString).appendingPathComponent("Downloads")
        if FileManager.default.fileExists(atPath: downloads) {
            return downloads
        }
        return home
    }

    public func parentDirectory(of path: String) -> String? {
        let standardized = (path as NSString).standardizingPath
        guard standardized != "/" else { return nil }
        let parent = (standardized as NSString).deletingLastPathComponent
        return parent.isEmpty ? "/" : parent
    }

    public func breadcrumbs(for path: String) -> [BreadcrumbSegment] {
        let standardized = (path as NSString).standardizingPath
        let home = (NSHomeDirectory() as NSString).standardizingPath

        if standardized == home {
            return [BreadcrumbSegment(label: "~", targetPath: home)]
        }

        if standardized.hasPrefix(home + "/") {
            let relative = String(standardized.dropFirst(home.count + 1))
            var segments = [BreadcrumbSegment(label: "~", targetPath: home)]
            var running = home
            for part in relative.split(separator: "/") {
                running = (running as NSString).appendingPathComponent(String(part))
                segments.append(BreadcrumbSegment(label: String(part), targetPath: running))
            }
            return segments
        }

        var segments = [BreadcrumbSegment(label: "/", targetPath: "/")]
        var running = "/"
        for part in standardized.split(separator: "/") {
            running = (running as NSString).appendingPathComponent(String(part))
            segments.append(BreadcrumbSegment(label: String(part), targetPath: running))
        }
        return segments
    }

    public func listDirectory(at path: String, showHidden: Bool = false) async -> [LocalFileItem] {
        await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            let dirUrl = URL(fileURLWithPath: path, isDirectory: true)
            let keys: Set<URLResourceKey> = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey, .isHiddenKey]
            var options: FileManager.DirectoryEnumerationOptions = [.skipsPackageDescendants]
            if !showHidden {
                options.insert(.skipsHiddenFiles)
            }
            guard let urls = try? fm.contentsOfDirectory(at: dirUrl, includingPropertiesForKeys: Array(keys), options: options) else {
                return []
            }

            var items: [LocalFileItem] = []
            items.reserveCapacity(urls.count)
            for url in urls {
                let values = try? url.resourceValues(forKeys: keys)
                let isDir = values?.isDirectory ?? false
                let size = Int64(values?.fileSize ?? 0)
                let modified = values?.contentModificationDate ?? Date.distantPast
                items.append(
                    LocalFileItem(
                        fullPath: url.path,
                        name: url.lastPathComponent,
                        isDirectory: isDir,
                        sizeBytes: isDir ? 0 : size,
                        lastModified: modified
                    )
                )
            }

            return items.sorted { lhs, rhs in
                if lhs.isDirectory != rhs.isDirectory {
                    return lhs.isDirectory && !rhs.isDirectory
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
        }.value
    }
}
