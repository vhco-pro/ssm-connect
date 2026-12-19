using System.IO;
using System.Text.Json.Nodes;
using System.Windows;
using System.Windows.Automation.Peers;
using System.Windows.Automation.Provider;
using System.Windows.Controls;
using SSMConnect.App.Helper;
using SSMConnect.App.Shell;
using Xunit;

namespace SSMConnect.App.Tests;

/// <summary>
/// A UI drive-through of the WPF shell (T20, AC-11, AC-14): every tray menu item and settings
/// button reaches the helper as its command, and the helper's requests reach Windows through the
/// shell (the sign-in page, VS Code, DCV Viewer, the clipboard and notifications).
/// </summary>
public sealed class ShellDriveThroughTests
{
    sealed class RecordingPlatform : IShellPlatform
    {
        public readonly List<string> Calls = [];
        public string? DcvViewerPath => @"C:\Program Files\NICE\DCV\Client\bin\dcvviewer.exe";
        public void OpenUrl(string url) { lock (Calls) Calls.Add("open " + url); }
        public void Start(string path, IReadOnlyList<string> arguments) { lock (Calls) Calls.Add($"start {Path.GetFileName(path)} {string.Join(' ', arguments)}"); }
        public void SetClipboard(string text) { lock (Calls) Calls.Add("clipboard " + text); }
        public void Reveal(string path) { lock (Calls) Calls.Add("reveal " + path); }
        public void Notify(string title, string body) { lock (Calls) Calls.Add("notify " + title); }
        public void ShowError(string action, string message) { lock (Calls) Calls.Add($"error {action}: {message}"); }
        public bool Confirm(string title, string message) { lock (Calls) Calls.Add("confirm " + title); return false; }
        public int Choose(string title, string message, IReadOnlyList<string> options)
        {
            lock (Calls) Calls.Add($"choose {title}: {message} [{string.Join(",", options)}]");
            return 0;
        }
    }

    static JsonObject Completed(string name) => name switch
    {
        "reviewFileChanges" => new JsonObject { ["type"] = "result", ["outcome"] = "completed",
            ["value"] = new JsonObject { ["pending"] = "true", ["document"] = """{"accountId":"111122223333","roleName":"Admin","resourceRegion":"eu-central-1","instanceTagKey":"Name","instanceTagValue":"ws"}""" } },
        "listProfiles" => new JsonObject { ["type"] = "result", ["outcome"] = "completed",
            ["value"] = new JsonObject { ["profiles"] = """[{"id":"55555555-5555-4555-8555-555555555555","name":"Workstation"}]""", ["active"] = "" } },
        _ => new JsonObject { ["type"] = "result", ["outcome"] = "completed", ["value"] = new JsonObject() },
    };

    static void RunOnSta(Func<Task> body)
    {
        Exception? failure = null;
        var thread = new Thread(() =>
        {
            var context = new System.Windows.Threading.DispatcherSynchronizationContext();
            SynchronizationContext.SetSynchronizationContext(context);
            var frame = new System.Windows.Threading.DispatcherFrame();
            _ = Task.Run(async () => { }).ContinueWith(_ => { }, TaskScheduler.Default);
            System.Windows.Threading.Dispatcher.CurrentDispatcher.InvokeAsync(async () =>
            {
                try { await body(); } catch (Exception error) { failure = error; } finally { frame.Continue = false; }
            });
            System.Windows.Threading.Dispatcher.PushFrame(frame);
        });
        thread.SetApartmentState(ApartmentState.STA);
        thread.Start();
        Assert.True(thread.Join(TimeSpan.FromSeconds(60)), "the drive-through timed out");
        if (failure is not null) throw new Xunit.Sdk.XunitException(failure.ToString());
    }

    static async Task Eventually(Func<bool> condition)
    {
        var deadline = DateTime.UtcNow.AddSeconds(10);
        while (!condition())
        {
            if (DateTime.UtcNow > deadline) throw new TimeoutException("condition not reached");
            await Task.Delay(10);
        }
    }

    [Fact]
    public void AResumeFromSleepSendsOneSystemWake()
    {
        HelperHostTests.FakeHelper? helper = null;
        var platform = new RecordingPlatform();
        RunOnSta(async () =>
        {
            var spawner = new HelperHostTests.FakeSpawner(() => helper = new HelperHostTests.FakeHelper { OnCommand = Completed });
            var host = new HelperHost(spawner, "build-1", HelperHostLimits.Default, TimeProvider.System);
            await host.StartAsync();
            var controller = new ShellController(host, platform);
            int Wakes() => Commands(helper!).Count(c => c == "systemWake");
            controller.PowerModeChanged(Microsoft.Win32.PowerModes.Suspend);
            await Task.Delay(300);
            Assert.Equal(0, Wakes()); // going to sleep sends nothing
            controller.PowerModeChanged(Microsoft.Win32.PowerModes.Resume);
            await Eventually(() => Wakes() == 1);
            await Task.Delay(300);
            Assert.Equal(1, Wakes());
            lock (platform.Calls) Assert.DoesNotContain(platform.Calls, c => c.StartsWith("error", StringComparison.Ordinal));
        });
    }

    [Fact]
    public void ALaunchReachesTheHelperOnceItIsReady()
    {
        HelperHostTests.FakeHelper? helper = null;
        var platform = new RecordingPlatform();
        RunOnSta(async () =>
        {
            var spawner = new HelperHostTests.FakeSpawner(() => helper = new HelperHostTests.FakeHelper { OnCommand = Completed });
            var host = new HelperHost(spawner, "build-1", HelperHostLimits.Default, TimeProvider.System);
            var controller = new ShellController(host, platform);
            // The shell reports its launch before the helper has started, as App.OnStartup does.
            controller.Launched(explicitLaunch: true);
            await host.StartAsync();
            await Eventually(() => Launches(helper!).Count == 1);
            await Task.Delay(300);
            Assert.Equal(["true"], Launches(helper!));
            // A second launch activating this shell is explicit, as macOS's reopen is.
            controller.Launched(explicitLaunch: true);
            await Eventually(() => Launches(helper!).Count == 2);
            lock (platform.Calls) Assert.DoesNotContain(platform.Calls, c => c.StartsWith("error", StringComparison.Ordinal));
        });
    }

    [Fact]
    public void ASignInLaunchIsNotExplicit()
    {
        HelperHostTests.FakeHelper? helper = null;
        RunOnSta(async () =>
        {
            var spawner = new HelperHostTests.FakeSpawner(() => helper = new HelperHostTests.FakeHelper { OnCommand = Completed });
            var host = new HelperHost(spawner, "build-1", HelperHostLimits.Default, TimeProvider.System);
            var controller = new ShellController(host, new RecordingPlatform());
            controller.Launched(explicitLaunch: !StartupRegistration.IsSignInLaunch(["--login"]));
            await host.StartAsync();
            await Eventually(() => Launches(helper!).Count == 1);
            Assert.Equal(["false"], Launches(helper!));
        });
        Assert.False(StartupRegistration.IsSignInLaunch([]));
    }

    static List<string?> Launches(HelperHostTests.FakeHelper helper)
    {
        lock (helper.Received)
            return helper.Received.Where(f => (string?)f["type"] == "command" && (string?)f["name"] == "appLaunch")
                .Select(f => (string?)f["arguments"]?["explicit"]).ToList();
    }

    [Fact]
    public void TrayAndSettingsControlsReachTheHelper()
    {
        HelperHostTests.FakeHelper? helper = null;
        var platform = new RecordingPlatform();
        RunOnSta(async () =>
        {
            var spawner = new HelperHostTests.FakeSpawner(() => helper = new HelperHostTests.FakeHelper { OnCommand = Completed });
            var host = new HelperHost(spawner, "build-1", HelperHostLimits.Default, TimeProvider.System);
            await host.StartAsync();
            var controller = new ShellController(host, platform);
            helper!.Emit("details", "details", new() { ["profiles"] = "1", ["desktop.state"] = "disconnected" });
            await Eventually(() => controller.Details.GetValueOrDefault("desktop.state") == "disconnected");

            // The tray: its items are the macOS menu's controls, shown and enabled as macOS shows them.
            var aboutShown = false;
            controller.ShowAboutRequested += () => aboutShown = true;
            var menu = TrayMenu.Build(controller, () => { }, () => { }, () => { });
            MenuItem Item(string id) => menu.Items.OfType<MenuItem>().First(i => (string?)i.Tag == id);
            var connect = Item("menucontent-button-machine-actiontitle");
            Assert.True(connect.Visibility == Visibility.Visible && connect.IsEnabled);
            Assert.Equal("Connect", connect.Header);
            Assert.Equal(Visibility.Collapsed, Item("menucontent-button-disconnect").Visibility);
            connect.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
            await Eventually(() => Commands(helper!).Contains("connect"));
            Item("menucontent-button-show-log").RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
            await Eventually(() => Commands(helper!).Contains("getLog"));
            Item("menucontent-button-about").RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
            await Eventually(() => aboutShown);

            // The settings window: select the profile, duplicate it, edit it, and change a setting.
            await controller.ReloadProfilesAsync();
            var settings = new SettingsWindow(controller, platform);
            var list = FindAll<ListBox>(settings).Single();
            list.SelectedIndex = 0;
            Button Button(string id) => FindAll<Button>(settings).Single(b => System.Windows.Automation.AutomationProperties.GetAutomationId(b) == id);
            Assert.False(Button("settings-button-delete-the-selected-profile").IsEnabled); // the last profile cannot be deleted, as on macOS
            var duplicate = Button("settings-button-duplicate-the-selected-profile");
            Assert.True(duplicate.IsEnabled);
            Invoke(duplicate);
            await Eventually(() => Commands(helper!).Contains("duplicateProfile"));
            JsonObject? edited = null;
            controller.EditProfileRequested += profile => edited = profile;
            Invoke(Button("settings-button-edit"));
            await Eventually(() => (string?)edited?["id"] == "55555555-5555-4555-8555-555555555555");
            var reconnect = FindAll<CheckBox>(settings).Single(c => System.Windows.Automation.AutomationProperties.GetAutomationId(c)
                                                                    == "settings-toggle-reconnect-automatically-if-the-tunnel-drops");
            ((IToggleProvider)new CheckBoxAutomationPeer(reconnect).GetPattern(PatternInterface.Toggle)!).Toggle();
            await Eventually(() => Commands(helper!).Contains("saveSettings"));

            // Launch at login follows UI Automation's Toggle, as a screen reader operates it.
            var key = @"Software\SSMConnectTests\Run-" + Guid.NewGuid();
            try
            {
                var startup = new StartupRegistration("SSM Connect", key);
                var withStartup = new SettingsWindow(controller, platform, startup);
                var atLogin = FindAll<CheckBox>(withStartup).Single(c => System.Windows.Automation.AutomationProperties.GetAutomationId(c) == "settings-toggle-launch-at-login");
                ((IToggleProvider)new CheckBoxAutomationPeer(atLogin).GetPattern(PatternInterface.Toggle)!).Toggle();
                Assert.True(startup.IsEnabled);
                ((IToggleProvider)new CheckBoxAutomationPeer(atLogin).GetPattern(PatternInterface.Toggle)!).Toggle();
                Assert.False(startup.IsEnabled);
            }
            finally { Microsoft.Win32.Registry.CurrentUser.DeleteSubKeyTree(@"Software\SSMConnectTests", throwOnMissingSubKey: false); }
        });

        List<JsonObject> frames;
        lock (helper!.Received) frames = [.. helper.Received];
        Assert.Equal("55555555-5555-4555-8555-555555555555",
                     (string?)frames.Single(f => (string?)f["name"] == "duplicateProfile")["arguments"]?["id"]);
        Assert.True(frames.Single(f => (string?)f["name"] == "saveSettings")["arguments"]!.AsObject().ContainsKey("autoReconnect"));
        Assert.DoesNotContain(platform.Calls, c => c.StartsWith("error", StringComparison.Ordinal));
    }

    static void Invoke(Button button) => ((IInvokeProvider)new ButtonAutomationPeer(button).GetPattern(PatternInterface.Invoke)!).Invoke();

    [Fact]
    public void ADisconnectDuringConnectCancelsTheConnect()
    {
        // The helper refuses a second desktop command while Connect runs, so Disconnect then cancels
        // the Connect; the helper's cancel ends what the Connect started.
        HelperHostTests.FakeHelper? helper = null;
        var platform = new RecordingPlatform();
        HelperResult? connected = null;
        RunOnSta(async () =>
        {
            var spawner = new HelperHostTests.FakeSpawner(() => helper = new HelperHostTests.FakeHelper
            {
                OnCommand = name => name == "connect" ? null : Completed(name),
            });
            var host = new HelperHost(spawner, "build-1", HelperHostLimits.Default, TimeProvider.System);
            await host.StartAsync();
            var controller = new ShellController(host, platform);
            var connecting = controller.RunCommandAsync("connect");
            await Eventually(() => Commands(helper!).Contains("connect"));
            await controller.RunAsync(new ShellAction("Disconnect", "disconnect", new Dictionary<string, string>()));
            connected = await connecting;
            Assert.DoesNotContain("disconnect", Commands(helper!));

            // With no Connect running, Disconnect is the helper's disconnect command.
            await controller.RunAsync(new ShellAction("Disconnect", "disconnect", new Dictionary<string, string>()));
            Assert.Contains("disconnect", Commands(helper!));
        });

        Assert.Equal(HelperOutcome.Cancelled, connected!.Outcome);
        List<JsonObject> frames;
        lock (helper!.Received) frames = [.. helper.Received];
        var connectID = (string?)frames.Single(f => (string?)f["type"] == "command" && (string?)f["name"] == "connect")["id"];
        Assert.Equal([connectID], frames.Where(f => (string?)f["type"] == "cancel").Select(f => (string?)f["id"]));
        Assert.DoesNotContain(platform.Calls, c => c.StartsWith("error", StringComparison.Ordinal));
    }

    /// <summary>
    /// The helper sends its details only after a first command, so the shell asks for its profiles
    /// whenever a helper becomes ready; until the details arrive, only the controls the shell serves
    /// itself are offered, and a replacement helper starts from no details.
    /// </summary>
    [Fact]
    public void AReadyHelperIsAskedForItsDetailsAndNothingNeedingItIsOfferedBefore()
    {
        var helpers = new List<HelperHostTests.FakeHelper>();
        var platform = new RecordingPlatform();
        RunOnSta(async () =>
        {
            var spawner = new HelperHostTests.FakeSpawner(() =>
            {
                var helper = new HelperHostTests.FakeHelper { OnCommand = Completed };
                lock (helpers) helpers.Add(helper);
                return helper;
            });
            var host = new HelperHost(spawner, "build-1", HelperHostLimits.Default, TimeProvider.System);
            var controller = new ShellController(host, platform);
            const string web = "menucontent-button-webforwards-state-on-webforwards-state-starting-tur";
            Assert.False(controller.IsOffered(web));
            Assert.False(controller.IsOffered("menucontent-button-machine-actiontitle"));
            Assert.True(controller.IsOffered("menu-settings") && controller.IsOffered("menucontent-button-quit"));
            await host.StartAsync();
            await Eventually(() => Commands(helpers[0]).Contains("listProfiles"));
            helpers[0].Emit("details", "details", new() { ["profiles"] = "1", ["desktop.state"] = "disconnected", ["web.enabled"] = "false", ["web.state"] = "Off" });
            await Eventually(() => controller.IsOffered("menucontent-button-machine-actiontitle"));
            Assert.False(controller.IsOffered(web));
            helpers[0].Exit();
            await Eventually(() => { lock (helpers) return helpers.Count == 2; });
            await Eventually(() => host.Status == HelperHostStatus.Ready);
            Assert.False(controller.IsOffered("menucontent-button-machine-actiontitle"));
            await Eventually(() => Commands(helpers[1]).Contains("listProfiles"));
        });
    }

    /// <summary>
    /// Reload / Review Changes, as on macOS: outside changes to an attached file are shown with a
    /// preview and Keep Pending, and the profiles reload so Apply External Changes reads them as pending.
    /// </summary>
    [Fact]
    public void ReviewingOutsideChangesShowsThemAndReloadsTheProfiles()
    {
        HelperHostTests.FakeHelper? helper = null;
        var platform = new RecordingPlatform();
        RunOnSta(async () =>
        {
            var spawner = new HelperHostTests.FakeSpawner(() => helper = new HelperHostTests.FakeHelper { OnCommand = Completed });
            var host = new HelperHost(spawner, "build-1", HelperHostLimits.Default, TimeProvider.System);
            await host.StartAsync();
            var controller = new ShellController(host, platform);
            helper!.Emit("details", "details", new() { ["profiles"] = "1", ["desktop.state"] = "disconnected" });
            await Eventually(() => controller.Details.Count > 0);
            var listed = Commands(helper).Count(c => c == "listProfiles");
            await controller.TriggerAsync("settings-button-reload-review-changes",
                new Dictionary<string, string> { ["id"] = "55555555-5555-4555-8555-555555555555" }, new Dictionary<string, string> { ["selected.attached"] = "true" });
            Assert.True(Commands(helper).Count(c => c == "listProfiles") > listed);
        });
        var shown = Assert.Single(platform.Calls, c => c.StartsWith("choose Review external profile changes", StringComparison.Ordinal));
        Assert.Contains("Account: 111122223333, role: Admin", shown);
        Assert.Contains("target: Name=ws", shown);
        Assert.EndsWith("[Keep Pending]", shown);
    }

    /// <summary>The tray offers one Open item per local forward with a page, as the macOS menu does.</summary>
    [Fact]
    public void TheTrayOffersAnOpenItemPerLocalForward()
    {
        HelperHostTests.FakeHelper? helper = null;
        var platform = new RecordingPlatform();
        RunOnSta(async () =>
        {
            var spawner = new HelperHostTests.FakeSpawner(() => helper = new HelperHostTests.FakeHelper { OnCommand = Completed });
            var host = new HelperHost(spawner, "build-1", HelperHostLimits.Default, TimeProvider.System);
            await host.StartAsync();
            var controller = new ShellController(host, platform);
            var menu = TrayMenu.Build(controller, () => { }, () => { }, () => { });
            helper!.Emit("details", "details", new()
            {
                ["profiles"] = "1", ["desktop.state"] = "disconnected", ["web.enabled"] = "true", ["web.state"] = "On",
                ["web.forwards"] = """[{"name":"Dashboard","localPort":4466,"remoteHost":"127.0.0.1","remotePort":4466,"openPath":"/"},{"name":"Raw","localPort":5000,"remoteHost":"127.0.0.1","remotePort":5000}]""",
            });
            await Eventually(() => menu.Items.OfType<MenuItem>().Any(i => (string?)i.Header == "Open Dashboard"));
            var open = menu.Items.OfType<MenuItem>().Single(i => (string?)i.Header == "Open Dashboard");
            Assert.True(open.Visibility == Visibility.Visible && open.IsEnabled);
            Assert.DoesNotContain(menu.Items.OfType<MenuItem>(), i => (string?)i.Header == "Open Raw");
            open.RaiseEvent(new RoutedEventArgs(MenuItem.ClickEvent));
            await Eventually(() => Commands(helper!).Contains("openForward"));
        });
        List<JsonObject> frames;
        lock (helper!.Received) frames = [.. helper.Received];
        Assert.Equal("Dashboard", (string?)frames.Single(f => (string?)f["name"] == "openForward")["arguments"]?["name"]);
    }

    [Fact]
    public void TheTrayShowsUnavailableLocalForwardsAsDisabledWithReason()
    {
        HelperHostTests.FakeHelper? helper = null;
        var platform = new RecordingPlatform();
        RunOnSta(async () =>
        {
            var spawner = new HelperHostTests.FakeSpawner(() => helper = new HelperHostTests.FakeHelper { OnCommand = Completed });
            var host = new HelperHost(spawner, "build-1", HelperHostLimits.Default, TimeProvider.System);
            await host.StartAsync();
            var controller = new ShellController(host, platform);
            var menu = TrayMenu.Build(controller, () => { }, () => { }, () => { });
            helper!.Emit("details", "details", new()
            {
                ["profiles"] = "1", ["desktop.state"] = "disconnected", ["web.enabled"] = "true", ["web.state"] = "On",
                ["web.forwards"] = """[{"name":"Dashboard","localPort":4466,"remoteHost":"127.0.0.1","remotePort":4466,"openPath":"/"},{"name":"Raw","localPort":5000,"remoteHost":"127.0.0.1","remotePort":5000}]""",
                ["web.unavailableForwards"] = """[{"name":"Dashboard","localPort":4466,"reason":"Dashboard: port 4466 is already in use by Code.exe","ownerProcess":"Code.exe"},{"name":"Raw","localPort":5000,"reason":"Raw: port 5000 is already in use"}]""",
            });
            await Eventually(() => menu.Items.OfType<MenuItem>().Any(i => (string?)i.Header == "Dashboard: port 4466 is already in use by Code.exe"));
            var busyDashboard = menu.Items.OfType<MenuItem>().Single(i => (string?)i.Header == "Dashboard: port 4466 is already in use by Code.exe");
            var busyRaw = menu.Items.OfType<MenuItem>().Single(i => (string?)i.Header == "Raw: port 5000 is already in use");
            Assert.False(busyDashboard.IsEnabled);
            Assert.False(busyRaw.IsEnabled);
            Assert.DoesNotContain(menu.Items.OfType<MenuItem>(), i => (string?)i.Header == "Open Dashboard");
        });
    }

    [Fact]
    public void HelperRequestsReachWindowsThroughTheShell()
    {
        HelperHostTests.FakeHelper? helper = null;
        var platform = new RecordingPlatform();
        RunOnSta(async () =>
        {
            var spawner = new HelperHostTests.FakeSpawner(() => helper = new HelperHostTests.FakeHelper());
            var host = new HelperHost(spawner, "build-1", HelperHostLimits.Default, TimeProvider.System);
            await host.StartAsync();
            var controller = new ShellController(host, platform);
            helper!.Emit("shell", "openURL", new() { ["url"] = "https://device.sso.eu-west-1.amazonaws.com/?user_code=ABCD" });
            helper.Emit("shell", "launchApplication", new() { ["kind"] = "vsCode", ["path"] = @"C:\VSCode\Code.exe", ["arguments"] = "--new-window\u001F--remote\u001Fssh-remote+alias" });
            helper.Emit("shell", "launchApplication", new() { ["kind"] = "dcvViewer", ["file"] = @"C:\Temp\ssm-connect-1.dcv" });
            helper.Emit("shell", "launchApplication", new() { ["kind"] = "browser", ["path"] = @"C:\Chrome\chrome.exe", ["arguments"] = "--user-data-dir=C:\\P\u001F--proxy-pac-url=data:x" });
            helper.Emit("shell", "setClipboard", new() { ["text"] = "hunter2" });
            helper.Emit("shell", "notify", new() { ["title"] = "Connected to workstation", ["body"] = "b" });
            helper.Emit("shell", "reveal", new() { ["path"] = @"C:\Users\m\AppData\Local\SSM Connect\proxy.pac" });
            helper.Emit("desktop", "state", new() { ["state"] = "Connected" });
            await Eventually(() => platform.Calls.Count >= 7 && controller.States.ContainsKey("desktop"));
            Assert.Equal("Connected", controller.States["desktop"]);
        });
        Assert.Contains("open https://device.sso.eu-west-1.amazonaws.com/?user_code=ABCD", platform.Calls);
        Assert.Contains("start Code.exe --new-window --remote ssh-remote+alias", platform.Calls);
        Assert.Contains(@"start dcvviewer.exe C:\Temp\ssm-connect-1.dcv", platform.Calls);
        // The core builds the browser's command line; the shell only starts it.
        Assert.Contains(@"start chrome.exe --user-data-dir=C:\P --proxy-pac-url=data:x", platform.Calls);
        Assert.Contains("clipboard hunter2", platform.Calls);
        Assert.Contains("notify Connected to workstation", platform.Calls);
        Assert.Contains(@"reveal C:\Users\m\AppData\Local\SSM Connect\proxy.pac", platform.Calls);
    }

    static List<string> Commands(HelperHostTests.FakeHelper helper)
    {
        lock (helper.Received) return helper.Received.Where(f => (string?)f["type"] == "command").Select(f => (string)f["name"]!).ToList();
    }

    static IEnumerable<T> FindAll<T>(DependencyObject root) where T : DependencyObject
    {
        if (root is T match) yield return match;
        foreach (var child in LogicalTreeHelper.GetChildren(root).OfType<DependencyObject>())
            foreach (var found in FindAll<T>(child)) yield return found;
    }
}

/// <summary>Start at sign-in through the current user's Run key (T20).</summary>
public sealed class StartupRegistrationTests
{
    [Fact]
    public void StartingAtSignInIsAPerUserRunValue()
    {
        var key = @"Software\SSMConnectTests\Run-" + Guid.NewGuid();
        var startup = new StartupRegistration("SSM Connect", key);
        try
        {
            Assert.False(startup.IsEnabled);
            startup.SetEnabled(true, @"C:\Program Files\SSM Connect\SSMConnect.exe");
            Assert.True(startup.IsEnabled);
            using (var run = Microsoft.Win32.Registry.CurrentUser.OpenSubKey(key))
                // A sign-in start says so, so it does not restore editor access as an explicit launch does.
                Assert.Equal("\"C:\\Program Files\\SSM Connect\\SSMConnect.exe\" --login", run?.GetValue("SSM Connect"));
            startup.SetEnabled(false, "");
            Assert.False(startup.IsEnabled);
        }
        finally { Microsoft.Win32.Registry.CurrentUser.DeleteSubKeyTree(@"Software\SSMConnectTests", throwOnMissingSubKey: false); }
    }

    [Fact]
    public void AnEarlierRunValueGainsTheSignInArgument()
    {
        var key = @"Software\SSMConnectTests\Run-" + Guid.NewGuid();
        var startup = new StartupRegistration("SSM Connect", key);
        try
        {
            startup.Refresh();
            Assert.False(startup.IsEnabled); // never turns sign-in start on
            // The stored path stays: another copy of SSM Connect launching does not take the entry over.
            using (var run = Microsoft.Win32.Registry.CurrentUser.CreateSubKey(key))
                run.SetValue("SSM Connect", "\"D:\\Apps\\SSM Connect\\SSMConnect.exe\"");
            startup.Refresh();
            startup.Refresh();
            using (var run = Microsoft.Win32.Registry.CurrentUser.OpenSubKey(key))
                Assert.Equal("\"D:\\Apps\\SSM Connect\\SSMConnect.exe\" --login", run?.GetValue("SSM Connect"));
        }
        finally { Microsoft.Win32.Registry.CurrentUser.DeleteSubKeyTree(@"Software\SSMConnectTests", throwOnMissingSubKey: false); }
    }
}

/// <summary>Restart Manager's close request reaches the shell (T21).</summary>
public sealed partial class SessionEndWindowTests
{
    [System.Runtime.InteropServices.LibraryImport("user32.dll", EntryPoint = "SendMessageW")]
    private static partial IntPtr SendMessage(IntPtr hwnd, int message, IntPtr wParam, IntPtr lParam);

    [System.Runtime.InteropServices.LibraryImport("user32.dll")]
    private static partial IntPtr GetAncestor(IntPtr hwnd, uint flags);

    [Fact]
    public void TheCloseRequestIsAgreedAndClosesTheShellOnceTheSessionEnds()
    {
        var closed = 0;
        Exception? failure = null;
        var thread = new Thread(() =>
        {
            try
            {
                using var window = new SessionEndWindow(() => closed++);
                // Top-level, so Restart Manager's broadcast reaches it: its root is itself.
                Assert.Equal(window.Handle, GetAncestor(window.Handle, 2));
                const int EndSessionCloseApp = 0x1;
                Assert.Equal(1, (int)SendMessage(window.Handle, 0x0011, IntPtr.Zero, EndSessionCloseApp));
                Assert.Equal(0, closed);
                SendMessage(window.Handle, 0x0016, IntPtr.Zero, EndSessionCloseApp); // session not ending
                Assert.Equal(0, closed);
                SendMessage(window.Handle, 0x0016, 1, EndSessionCloseApp);
                Assert.Equal(1, closed);
            }
            catch (Exception error) { failure = error; }
        });
        thread.SetApartmentState(ApartmentState.STA);
        thread.Start();
        thread.Join();
        if (failure is not null) throw failure;
    }
}

/// DCV Viewer's MSI installs under Program Files (x86); the shell finds it there or under Program Files.
public sealed class DcvViewerLocationTests
{
    [Fact]
    public void DcvViewerIsFoundUnderEitherProgramFilesFolder()
    {
        var root = Directory.CreateTempSubdirectory("ssm-dcv-").FullName;
        try
        {
            string x64 = Path.Combine(root, "PF"), x86 = Path.Combine(root, "PF86");
            Assert.Null(WindowsShellPlatform.FindDcvViewer([x64, x86]));
            var viewer = Path.Combine(x86, "NICE", "DCV", "Client", "bin", "dcvviewer.exe");
            Directory.CreateDirectory(Path.GetDirectoryName(viewer)!);
            File.WriteAllText(viewer, "");
            Assert.Equal(viewer, WindowsShellPlatform.FindDcvViewer([x64, x86]));
        }
        finally { Directory.Delete(root, recursive: true); }
    }
}

/// <summary>
/// The sign-in page and documentation are https; Open &lt;forward&gt; opens the forward's local page over
/// http on the loopback address. Nothing else is opened.
/// </summary>
public sealed class OpenUrlTests
{
    [Theory]
    [InlineData("https://device.sso.eu-west-1.amazonaws.com/?user_code=ABCD", true)]
    [InlineData("http://127.0.0.1:4466/", true)]
    [InlineData("http://localhost:8080/dashboard", true)]
    [InlineData("http://[::1]:4466/", true)]
    [InlineData("http://example.com/", false)]
    [InlineData("http://127.0.0.1.example.com/", false)]
    [InlineData("file:///C:/Windows/win.ini", false)]
    [InlineData("javascript:alert(1)", false)]
    public void TheShellOpensHttpsAndLocalForwardPagesOnly(string url, bool opens)
    {
        var launch = WindowsShellPlatform.BrowserLaunch(url);
        if (!opens)
        {
            Assert.Null(launch);
            return;
        }

        Assert.NotNull(launch);
        Assert.True(launch.UseShellExecute);
        Assert.Equal("open", launch.Verb);
        Assert.Equal(new Uri(url).AbsoluteUri, launch.FileName);
    }
}

/// <summary>The profile file dialogs offer exactly the files the helper reads and writes, as macOS does.</summary>
public sealed class ProfileFileDialogTests
{
    static IEnumerable<string> Extensions(string filter) =>
        filter.Split('|').Where((_, i) => i % 2 == 1).SelectMany(p => p.Split(';')).Select(p => p.TrimStart('*'));

    [Fact]
    public void TheDialogsOfferJsonAndYamlProfiles()
    {
        Assert.Equal([".json", ".yaml", ".yml"], Extensions(WindowsShellPlatform.OpenProfileFilter).Order());
        Assert.Equal([".json", ".yaml", ".yml"], Extensions(WindowsShellPlatform.SaveProfileFilter).Order());
        Assert.Equal(".yaml", WindowsShellPlatform.SaveProfileExtension);
    }
}

/// <summary>Reveal opens Explorer with the file selected, whatever slashes or spaces its path has.</summary>
public sealed class RevealTests
{
    [Theory]
    [InlineData("C:/Users/m/AppData/Local/SSM Connect/WebForwards/A.pac", "/select,\"C:\\Users\\m\\AppData\\Local\\SSM Connect\\WebForwards\\A.pac\"")]
    [InlineData(@"C:\Temp\b.pac", "/select,\"C:\\Temp\\b.pac\"")]
    public void ExplorerSelectsTheFile(string path, string arguments) => Assert.Equal(arguments, WindowsShellPlatform.ExplorerSelectArguments(path));
}

/// <summary>A second launch brings the open settings window forward instead of opening another.</summary>
public sealed class SingleWindowTests
{
    [Fact]
    public void ShowingAgainReusesTheOpenWindowAndAClosedOneIsReplaced()
    {
        Exception? failure = null;
        var thread = new Thread(() =>
        {
            try
            {
                var single = new SingleWindow<Window>();
                var created = 0;
                Window Create() { created++; return new Window { Width = 100, Height = 100, ShowActivated = false }; }
                var first = single.Show(Create);
                first.WindowState = WindowState.Minimized;
                var again = single.Show(Create);
                Assert.Same(first, again);
                Assert.Equal(1, created);
                Assert.Equal(WindowState.Normal, again.WindowState);
                first.Close();
                Assert.Null(single.Current);
                var replacement = single.Show(Create);
                Assert.NotSame(first, replacement);
                Assert.Equal(2, created);
                replacement.Close();
            }
            catch (Exception error) { failure = error; }
        });
        thread.SetApartmentState(ApartmentState.STA);
        thread.Start();
        thread.Join();
        if (failure is not null) throw failure;
    }
}
