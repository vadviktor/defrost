using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Documents;
using Microsoft.UI.Xaml.Media;

namespace Defrost.App.Controls;

/// <summary>
/// Attached helper that renders a string inside a TextBlock with character-level
/// fuzzy match highlights (matching Stitch Screen 3: Fuzzy Search & Path Filter).
/// </summary>
public static class HighlightedPathHelper
{
    public static readonly DependencyProperty SourceTextProperty =
        DependencyProperty.RegisterAttached(
            "SourceText",
            typeof(string),
            typeof(HighlightedPathHelper),
            new PropertyMetadata(string.Empty, OnHighlightChanged));

    public static readonly DependencyProperty MatchIndicesProperty =
        DependencyProperty.RegisterAttached(
            "MatchIndices",
            typeof(IReadOnlyList<int>),
            typeof(HighlightedPathHelper),
            new PropertyMetadata(null, OnHighlightChanged));

    public static string GetSourceText(DependencyObject obj) => (string)obj.GetValue(SourceTextProperty);
    public static void SetSourceText(DependencyObject obj, string value) => obj.SetValue(SourceTextProperty, value);

    public static IReadOnlyList<int>? GetMatchIndices(DependencyObject obj) => (IReadOnlyList<int>?)obj.GetValue(MatchIndicesProperty);
    public static void SetMatchIndices(DependencyObject obj, IReadOnlyList<int>? value) => obj.SetValue(MatchIndicesProperty, value);

    private static void OnHighlightChanged(DependencyObject d, DependencyPropertyChangedEventArgs e)
    {
        if (d is not TextBlock tb)
        {
            return;
        }

        tb.Inlines.Clear();
        var text = GetSourceText(tb) ?? string.Empty;
        if (text.Length == 0)
        {
            return;
        }

        var indices = GetMatchIndices(tb);
        if (indices is null || indices.Count == 0)
        {
            tb.Inlines.Add(new Run { Text = text });
            return;
        }

        var highlightSet = new HashSet<int>(indices);
        var highlightBrush = Application.Current.Resources.TryGetValue("DefrostPrimaryBrush", out var brushObj)
            ? brushObj as Brush
            : null;

        var start = 0;
        while (start < text.Length)
        {
            var isMatched = highlightSet.Contains(start);
            var end = start + 1;
            while (end < text.Length && highlightSet.Contains(end) == isMatched)
            {
                end++;
            }

            var run = new Run { Text = text[start..end] };
            if (isMatched)
            {
                run.FontWeight = FontWeights.Bold;
                if (highlightBrush is not null)
                {
                    run.Foreground = highlightBrush;
                }
            }

            tb.Inlines.Add(run);
            start = end;
        }
    }
}
