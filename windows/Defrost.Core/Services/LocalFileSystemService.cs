using Defrost.Core.Models;

namespace Defrost.Core.Services;

public sealed class LocalFileSystemService
{
    public string GetDefaultDirectory()
    {
        var userProfile = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        var downloads = Path.Combine(userProfile, "Downloads");
        if (Directory.Exists(downloads))
        {
            return downloads;
        }

        return Directory.Exists(userProfile) ? userProfile : @"C:\";
    }

    public Task<IReadOnlyList<LocalFileItem>> ListDirectoryAsync(string directoryPath, CancellationToken cancellationToken = default)
    {
        return Task.Run<IReadOnlyList<LocalFileItem>>(() =>
        {
            var items = new List<LocalFileItem>();
            if (string.IsNullOrWhiteSpace(directoryPath) || !Directory.Exists(directoryPath))
            {
                return items;
            }

            var dirInfo = new DirectoryInfo(directoryPath);
            IEnumerable<FileSystemInfo> entries;
            try
            {
                entries = dirInfo.EnumerateFileSystemInfos();
            }
            catch
            {
                return items;
            }

            foreach (var entry in entries)
            {
                cancellationToken.ThrowIfCancellationRequested();
                try
                {
                    if ((entry.Attributes & FileAttributes.System) != 0 && (entry.Attributes & FileAttributes.Hidden) != 0)
                    {
                        continue;
                    }

                    if (entry is DirectoryInfo subDir)
                    {
                        items.Add(new LocalFileItem(
                            subDir.FullName,
                            subDir.Name,
                            IsDirectory: true,
                            SizeBytes: 0,
                            LastModified: new DateTimeOffset(subDir.LastWriteTimeUtc, TimeSpan.Zero)));
                    }
                    else if (entry is FileInfo file)
                    {
                        items.Add(new LocalFileItem(
                            file.FullName,
                            file.Name,
                            IsDirectory: false,
                            SizeBytes: file.Length,
                            LastModified: new DateTimeOffset(file.LastWriteTimeUtc, TimeSpan.Zero)));
                    }
                }
                catch
                {
                    // Skip unreadable entries (e.g. locked junctions or restricted system files)
                }
            }

            return items
                .OrderByDescending(i => i.IsDirectory)
                .ThenBy(i => i.Name, StringComparer.OrdinalIgnoreCase)
                .ToList();
        }, cancellationToken);
    }

    public IReadOnlyList<(string Label, string FullPath)> GetBreadcrumbs(string directoryPath)
    {
        var crumbs = new List<(string, string)>();
        if (string.IsNullOrWhiteSpace(directoryPath))
        {
            return crumbs;
        }

        var full = Path.GetFullPath(directoryPath).TrimEnd(Path.DirectorySeparatorChar);
        var root = Path.GetPathRoot(full) ?? string.Empty;
        if (!string.IsNullOrEmpty(root))
        {
            crumbs.Add((root.TrimEnd(Path.DirectorySeparatorChar), root));
        }

        var remainder = full.Length > root.Length ? full[root.Length..] : string.Empty;
        var current = root;
        foreach (var part in remainder.Split(Path.DirectorySeparatorChar, StringSplitOptions.RemoveEmptyEntries))
        {
            current = Path.Combine(current, part);
            crumbs.Add((part, current));
        }

        return crumbs;
    }

    public string? GetParentDirectory(string directoryPath)
    {
        if (string.IsNullOrWhiteSpace(directoryPath))
        {
            return null;
        }

        return Directory.GetParent(directoryPath.TrimEnd(Path.DirectorySeparatorChar))?.FullName;
    }
}
