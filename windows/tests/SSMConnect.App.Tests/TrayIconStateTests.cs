using Xunit;

namespace SSMConnect.App.Tests;

public sealed class TrayIconStateTests
{
    [Theory]
    [InlineData("connected", 0x2EA043, true, "Connected")]
    [InlineData("error", 0xD13438, true, "Connection failed")]
    [InlineData("disconnected", 0x8B8B8B, true, "Disconnected")]
    [InlineData("tunneling", 0xE09B13, false, "tunneling…")]
    public void DesktopHelperStatesProduceTheExpectedGlyphAndTooltip(
        string state, int rgb, bool filled, string tooltip)
    {
        using var bitmap = TrayIcons.For(state).ToBitmap();
        var screenInterior = bitmap.GetPixel(12, 12);
        var glyph = screenInterior.A == 0 ? bitmap.GetPixel(3, 12) : screenInterior;

        Assert.Equal(rgb, glyph.ToArgb() & 0xFFFFFF);
        Assert.Equal(filled ? 255 : 0, (int)screenInterior.A);
        Assert.Equal(tooltip, TrayIcons.Tooltip(state));
    }
}
