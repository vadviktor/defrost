using Defrost.Core.Models;

namespace Defrost.Core.Services;

public enum SearchStorageFilter
{
    All,
    DeepArchive,
    RestoredReady,
    Standard
}

public sealed record FuzzySearchMatch(
    S3ObjectItem Item,
    int Score,
    IReadOnlyList<int> KeyMatchIndices,
    IReadOnlyList<int> DisplayNameMatchIndices);

public sealed class FuzzySearchEngine
{
    public IReadOnlyList<FuzzySearchMatch> Search(
        IEnumerable<S3ObjectItem> candidates,
        string? query,
        SearchStorageFilter filter = SearchStorageFilter.All)
    {
        var normalizedQuery = (query ?? string.Empty).Trim();
        var filtered = candidates
            .Where(item => !item.IsPrefix)
            .Where(item => MatchesFilter(item, filter));

        if (string.IsNullOrEmpty(normalizedQuery))
        {
            return filtered
                .Select(item => new FuzzySearchMatch(item, 0, Array.Empty<int>(), Array.Empty<int>()))
                .ToList();
        }

        var results = new List<FuzzySearchMatch>();
        foreach (var item in filtered)
        {
            if (!TryFuzzyMatch(item.Key, normalizedQuery, out var keyIndices, out var score))
            {
                continue;
            }

            // Compute highlight positions relative to DisplayName (the filename suffix of Key)
            var fileNameStart = item.Key.Length - item.DisplayName.Length;
            var displayIndices = new List<int>();
            foreach (var idx in keyIndices)
            {
                if (idx >= fileNameStart)
                {
                    displayIndices.Add(idx - fileNameStart);
                }
            }

            results.Add(new FuzzySearchMatch(item, score, keyIndices, displayIndices));
        }

        return results
            .OrderByDescending(m => m.Score)
            .ThenBy(m => m.Item.DisplayName, StringComparer.OrdinalIgnoreCase)
            .ToList();
    }

    public static bool MatchesFilter(S3ObjectItem item, SearchStorageFilter filter) => filter switch
    {
        SearchStorageFilter.All => true,
        SearchStorageFilter.DeepArchive => item.StorageClass is S3StorageClass.DeepArchive or S3StorageClass.Glacier,
        SearchStorageFilter.RestoredReady => item.RestoreInfo.State == RestoreState.Ready,
        SearchStorageFilter.Standard => item.StorageClass is S3StorageClass.Standard or S3StorageClass.StandardIa or S3StorageClass.OneZoneIa or S3StorageClass.IntelligentTiering or S3StorageClass.GlacierIr,
        _ => true
    };

    /// <summary>
    /// Case-insensitive subsequence matcher with bonuses for consecutive characters,
    /// path/word boundary matches, and filename matches.
    /// </summary>
    public static bool TryFuzzyMatch(
        string target,
        string query,
        out IReadOnlyList<int> matchedIndices,
        out int score)
    {
        matchedIndices = Array.Empty<int>();
        score = 0;

        if (string.IsNullOrEmpty(query))
        {
            return true;
        }

        if (string.IsNullOrEmpty(target) || query.Length > target.Length)
        {
            return false;
        }

        // First try contiguous substring match for optimal visual highlighting & score
        var exactIdx = target.IndexOf(query, StringComparison.OrdinalIgnoreCase);
        if (exactIdx >= 0)
        {
            var indices = new int[query.Length];
            for (var i = 0; i < query.Length; i++)
            {
                indices[i] = exactIdx + i;
            }

            matchedIndices = indices;
            score = 1000 + (query.Length * 20) - exactIdx;
            return true;
        }

        // Subsequence match preferring word boundaries and shorter spans
        var positions = new List<int>(query.Length);
        var qIdx = 0;
        var prevMatch = -2;
        var computedScore = 0;

        for (var tIdx = 0; tIdx < target.Length && qIdx < query.Length; tIdx++)
        {
            if (char.ToLowerInvariant(target[tIdx]) != char.ToLowerInvariant(query[qIdx]))
            {
                continue;
            }

            positions.Add(tIdx);
            computedScore += 10;

            if (tIdx == prevMatch + 1)
            {
                computedScore += 15; // consecutive run bonus
            }

            if (tIdx == 0 || target[tIdx - 1] is '/' or '-' or '_' or '.' or ' ')
            {
                computedScore += 12; // boundary bonus
            }

            prevMatch = tIdx;
            qIdx++;
        }

        if (qIdx != query.Length)
        {
            return false;
        }

        var span = positions[^1] - positions[0] + 1;
        computedScore -= Math.Max(0, span - query.Length);

        matchedIndices = positions;
        score = computedScore;
        return true;
    }
}
