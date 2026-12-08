using Microsoft.Win32;

namespace SSMConnect.App.Shell;

/// <summary>
/// Starting the shell at sign-in, through the current user's Run key: per user, no elevation, and
/// removed with the value. The key name is injectable for tests.
/// </summary>
public sealed class StartupRegistration(string valueName = "SSM Connect", string keyPath = @"Software\Microsoft\Windows\CurrentVersion\Run")
{
    public bool IsEnabled
    {
        get
        {
            using var key = Registry.CurrentUser.OpenSubKey(keyPath);
            return key?.GetValue(valueName) is string;
        }
    }

    /// <summary>
    /// The argument the Run value passes, so a start at sign-in is not taken for the user opening
    /// SSM Connect: only an explicit launch restores remembered editor access (remote-vscode §16).
    /// </summary>
    public const string SignInArgument = "--login";

    public static bool IsSignInLaunch(IReadOnlyList<string> arguments) =>
        arguments.Any(argument => string.Equals(argument, SignInArgument, StringComparison.OrdinalIgnoreCase));

    public void SetEnabled(bool enabled, string executablePath)
    {
        using var key = Registry.CurrentUser.CreateSubKey(keyPath);
        if (enabled) key.SetValue(valueName, Command(executablePath));
        else key.DeleteValue(valueName, throwOnMissingValue: false);
    }

    /// <summary>
    /// Adds the sign-in argument to a Run value an earlier build wrote without it. Only the argument
    /// is added: the stored path stays, so another copy of SSM Connect does not take the entry over,
    /// and a start at sign-in that is off stays off.
    /// </summary>
    public void Refresh()
    {
        using var key = Registry.CurrentUser.OpenSubKey(keyPath, writable: true);
        if (key?.GetValue(valueName) is string current && !IsSignInLaunch(current.Split(' ', StringSplitOptions.RemoveEmptyEntries)))
            key.SetValue(valueName, $"{current.TrimEnd()} {SignInArgument}");
    }

    static string Command(string executablePath) => $"\"{executablePath}\" {SignInArgument}";
}
