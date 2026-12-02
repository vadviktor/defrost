using Defrost.App.ViewModels;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Data;
using Microsoft.UI.Xaml.Media;

namespace Defrost.App.Converters;

public sealed class BadgeBackgroundConverter : IValueConverter
{
    public object Convert(object value, Type targetType, object parameter, string language)
    {
        var key = value is StatusBadgeKind kind ? kind switch
        {
            StatusBadgeKind.Glacier => "DefrostGlacierContainerBrush",
            StatusBadgeKind.Restoring => "DefrostWarningContainerBrush",
            StatusBadgeKind.Ready => "DefrostSuccessContainerBrush",
            _ => "DefrostSurfaceMidBrush"
        } : "DefrostSurfaceMidBrush";

        return Application.Current.Resources.TryGetValue(key, out var brush) ? brush : new SolidColorBrush();
    }

    public object ConvertBack(object value, Type targetType, object parameter, string language) =>
        throw new NotSupportedException();
}

public sealed class BadgeForegroundConverter : IValueConverter
{
    public object Convert(object value, Type targetType, object parameter, string language)
    {
        var key = value is StatusBadgeKind kind ? kind switch
        {
            StatusBadgeKind.Glacier => "DefrostOnGlacierContainerBrush",
            StatusBadgeKind.Restoring => "DefrostOnWarningContainerBrush",
            StatusBadgeKind.Ready => "DefrostOnSuccessContainerBrush",
            _ => "DefrostOnSurfaceMutedBrush"
        } : "DefrostOnSurfaceMutedBrush";

        return Application.Current.Resources.TryGetValue(key, out var brush) ? brush : new SolidColorBrush();
    }

    public object ConvertBack(object value, Type targetType, object parameter, string language) =>
        throw new NotSupportedException();
}

public sealed class NonEmptyStringToVisibilityConverter : IValueConverter
{
    public object Convert(object value, Type targetType, object parameter, string language) =>
        value is string s && !string.IsNullOrWhiteSpace(s) ? Visibility.Visible : Visibility.Collapsed;

    public object ConvertBack(object value, Type targetType, object parameter, string language) =>
        throw new NotSupportedException();
}

public sealed class BoolToVisibilityConverter : IValueConverter
{
    public object Convert(object value, Type targetType, object parameter, string language)
    {
        var flag = value is true;
        if (parameter is string p && p.Equals("Invert", StringComparison.OrdinalIgnoreCase))
        {
            flag = !flag;
        }

        return flag ? Visibility.Visible : Visibility.Collapsed;
    }

    public object ConvertBack(object value, Type targetType, object parameter, string language) =>
        throw new NotSupportedException();
}
