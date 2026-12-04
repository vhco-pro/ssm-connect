using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;

namespace SSMConnect.App.Shell;

internal static class WindowLayout
{
    internal static TextBlock Heading(string text, bool page = false)
    {
        var heading = new TextBlock
        {
            Text = text,
            FontSize = page ? 28 : 18,
            FontWeight = FontWeights.SemiBold,
            TextWrapping = TextWrapping.Wrap,
            Margin = new Thickness(0, 0, 0, page ? 20 : 10),
        };
        AutomationProperties.SetHeadingLevel(heading, page ? AutomationHeadingLevel.Level1 : AutomationHeadingLevel.Level2);
        return heading;
    }

    internal static TextBlock SecondaryText(string text)
    {
        var label = new TextBlock { Text = text, TextWrapping = TextWrapping.Wrap };
        label.SetResourceReference(TextBlock.ForegroundProperty, "TextFillColorSecondaryBrush");
        return label;
    }

    internal static Border Card(UIElement content, double padding = 16)
    {
        var card = new Border
        {
            Child = content,
            Padding = new Thickness(padding),
            BorderThickness = new Thickness(1),
            CornerRadius = new CornerRadius(8),
            Margin = new Thickness(0, 0, 0, 12),
        };
        card.SetResourceReference(Border.BackgroundProperty, "CardBackgroundFillColorDefaultBrush");
        card.SetResourceReference(Border.BorderBrushProperty, "CardStrokeColorDefaultBrush");
        return card;
    }

    internal static Border Footer(UIElement content)
    {
        var footer = new Border
        {
            Child = content,
            BorderThickness = new Thickness(0, 1, 0, 0),
            Padding = new Thickness(24, 12, 24, 12),
        };
        footer.SetResourceReference(Border.BackgroundProperty, "LayerFillColorDefaultBrush");
        footer.SetResourceReference(Border.BorderBrushProperty, "DividerStrokeColorDefaultBrush");
        return footer;
    }
}
