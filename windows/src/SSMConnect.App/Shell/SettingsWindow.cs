using System.Text.Json.Nodes;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Media;

namespace SSMConnect.App.Shell;

/// <summary>
/// Connection profiles and desktop preferences. It holds no
/// connection rules: each control is named by its contracts/macos-parity.json id and asks the shell
/// controller, which offers and enables it as macOS does and sends its helper command.
/// </summary>
public sealed class SettingsWindow : Window
{
    readonly ShellController controller;
    readonly ListBox list = new()
    {
        MinHeight = 112,
        MaxHeight = 330,
        BorderThickness = new Thickness(0),
        Background = Brushes.Transparent,
    };
    readonly CheckBox connectOnLaunch, autoReconnect;
    readonly TextBox clipboardSeconds;
    readonly MenuItem importMenu = Item("settings-menu-import-a-profile-from-aws-config", "Import from ~/.aws/config");
    readonly List<(FrameworkElement Element, string Id, bool Hide)> gated = [];

    public SettingsWindow(ShellController controller, IShellPlatform platform, StartupRegistration? startup = null)
    {
        this.controller = controller;
        Title = "SSM Connect Settings";
        Width = 920;
        Height = 660;
        MinWidth = 480;
        MinHeight = 420;
        UseLayoutRounding = true;
        var panel = new StackPanel { Margin = new Thickness(28, 22, 28, 20) };
        panel.Children.Add(WindowLayout.Heading("Settings", page: true));

        var columns = new Grid();
        columns.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        var preferencesColumn = new ColumnDefinition { Width = new GridLength(0) };
        columns.ColumnDefinitions.Add(preferencesColumn);
        columns.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        columns.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        panel.Children.Add(columns);

        var profilesPanel = new StackPanel();
        var preferences = new StackPanel();
        columns.Children.Add(profilesPanel);
        columns.Children.Add(preferences);
        void ArrangeSections(double width)
        {
            var split = width >= 720;
            preferencesColumn.Width = split ? new GridLength(300) : new GridLength(0);
            Grid.SetRow(preferences, split ? 0 : 1);
            Grid.SetColumn(preferences, split ? 1 : 0);
            preferences.Margin = split ? new Thickness(20, 0, 0, 0) : new Thickness(0, 8, 0, 0);
        }
        ArrangeSections(Width - panel.Margin.Left - panel.Margin.Right);
        columns.SizeChanged += (_, e) =>
        {
            if (e.WidthChanged) ArrangeSections(e.NewSize.Width);
        };

        var startupPanel = new StackPanel();
        startupPanel.Children.Add(WindowLayout.Heading("Startup"));
        var registration = startup ?? new StartupRegistration();
        var atLogin = Check("settings-toggle-launch-at-login", "Launch at login");
        atLogin.IsChecked = registration.IsEnabled;
        // Checked and Unchecked, not Click: UI Automation's Toggle, which screen readers use, raises no Click.
        void AtLoginChanged(object sender, RoutedEventArgs e) => registration.SetEnabled(atLogin.IsChecked == true, Environment.ProcessPath ?? "SSMConnect.exe");
        atLogin.Checked += AtLoginChanged;
        atLogin.Unchecked += AtLoginChanged;
        startupPanel.Children.Add(atLogin);
        connectOnLaunch = Check("settings-toggle-connect-automatically-on-launch", "Connect automatically on launch");
        Toggled(connectOnLaunch);
        startupPanel.Children.Add(connectOnLaunch);
        preferences.Children.Add(WindowLayout.Card(startupPanel));

        var connectionPanel = new StackPanel();
        connectionPanel.Children.Add(WindowLayout.Heading("Connection"));
        autoReconnect = Check("settings-toggle-reconnect-automatically-if-the-tunnel-drops", "Reconnect automatically if the tunnel drops");
        Toggled(autoReconnect);
        connectionPanel.Children.Add(autoReconnect);
        preferences.Children.Add(WindowLayout.Card(connectionPanel));

        var clipboardPanel = new StackPanel();
        clipboardPanel.Children.Add(WindowLayout.Heading("Clipboard"));
        clipboardPanel.Children.Add(new TextBlock { Text = "Clear copied password after", Margin = new Thickness(0, 0, 0, 6) });
        var clipboardRow = new StackPanel { Orientation = Orientation.Horizontal };
        clipboardSeconds = new TextBox { Width = 72, Text = "30" };
        AutomationProperties.SetAutomationId(clipboardSeconds, "settings-clipboard-auto-clear");
        AutomationProperties.SetName(clipboardSeconds, "Clear copied password after (seconds)");
        clipboardSeconds.LostFocus += (_, _) =>
        {
            if (int.TryParse(clipboardSeconds.Text, out var seconds) && seconds is >= 0 and <= 600) Setting(clipboardSeconds, seconds.ToString());
        };
        clipboardRow.Children.Add(clipboardSeconds);
        clipboardRow.Children.Add(new TextBlock { Text = "seconds", Margin = new Thickness(8, 0, 0, 0), VerticalAlignment = VerticalAlignment.Center });
        clipboardPanel.Children.Add(clipboardRow);
        var clipboardHint = WindowLayout.SecondaryText("Use 0 to keep the password until you replace it.");
        clipboardHint.Margin = new Thickness(0, 8, 0, 0);
        clipboardPanel.Children.Add(clipboardHint);
        preferences.Children.Add(WindowLayout.Card(clipboardPanel));

        profilesPanel.Children.Add(WindowLayout.Heading("Profiles"));
        var profileCard = new StackPanel();
        ScrollViewer.SetHorizontalScrollBarVisibility(list, ScrollBarVisibility.Disabled);
        AutomationProperties.SetAutomationId(list, "profiles");
        list.SelectionChanged += (_, _) => Refresh();
        profileCard.Children.Add(list);

        var actions = new WrapPanel { Margin = new Thickness(0, 12, 0, 0) };
        var add = Button("settings-button-add-a-blank-profile", "Add profile", "Add a blank profile", false);
        add.SetResourceReference(StyleProperty, "AccentButtonStyle");
        actions.Children.Add(add);
        importMenu.Click += async (_, e) =>
        {
            if (e.OriginalSource != importMenu) return;
            await controller.TriggerAsync(importMenu.Tag as string ?? "");
        };
        actions.Children.Add(Button("settings-button-edit", "Edit…", null, false));
        actions.Children.Add(Button("settings-button-duplicate-the-selected-profile", "Duplicate", "Duplicate the selected profile", false));
        actions.Children.Add(Button("settings-button-delete-the-selected-profile", "Delete", "Delete the selected profile", false));
        var fileActions = new Menu { VerticalAlignment = VerticalAlignment.Center, Background = Brushes.Transparent };
        fileActions.Items.Add(importMenu);
        var files = Item("settings-menu-files", "Files");
        foreach (var (id, label, hide) in new[]
                 {
                     ("settings-button-open-profile-file", "Open Profile File…", false), ("settings-button-export-profile", "Export Profile…", false),
                     ("settings-button-save-a-local-copy", "Save a Local Copy", false), ("settings-button-reload-review-changes", "Reload / Review Changes", true),
                     ("settings-button-apply-external-changes", "Apply External Changes", true), ("settings-button-locate-file", "Locate File…", true),
                     ("settings-button-detach-keep-local-profile", "Detach (Keep Local Profile)", true),
                 })
        {
            var item = Item(id, label);
            item.Click += async (_, _) => await controller.TriggerAsync(id, SelectedArguments(), Context());
            gated.Add((item, id, hide));
            files.Items.Add(item);
        }
        fileActions.Items.Add(files);
        profileCard.Children.Add(actions);
        profileCard.Children.Add(fileActions);
        profilesPanel.Children.Add(WindowLayout.Card(profileCard, padding: 12));
        Content = new ScrollViewer { Content = panel, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };

        controller.ProfilesChanged += OnProfilesChanged;
        controller.ImportableProfilesChanged += OnImportable;
        controller.DetailsChanged += OnDetails;
        Closed += (_, _) =>
        {
            controller.ProfilesChanged -= OnProfilesChanged;
            controller.ImportableProfilesChanged -= OnImportable;
            controller.DetailsChanged -= OnDetails;
        };
        Fill(null);
        Loaded += async (_, _) => await controller.ReloadProfilesAsync();
    }

    void OnProfilesChanged(string? select) => Dispatcher.BeginInvoke(() => Fill(select));
    void OnDetails() => Dispatcher.BeginInvoke(Refresh);

    void OnImportable(IReadOnlyList<JsonObject> profiles) => Dispatcher.BeginInvoke(() =>
    {
        importMenu.Items.Clear();
        foreach (var profile in profiles)
        {
            var item = Item("settings-button-profile-name", (string?)profile["name"] ?? "");
            var json = profile.ToJsonString();
            item.Click += async (_, _) => await controller.TriggerAsync("settings-button-profile-name", new Dictionary<string, string> { ["profile"] = json });
            importMenu.Items.Add(item);
        }
        if (profiles.Count == 0) importMenu.Items.Add(new MenuItem { Header = "No SSO profiles found in ~/.aws/config", IsEnabled = false });
        importMenu.IsSubmenuOpen = IsVisible;
    });

    /// <summary>The selected profile, or null.</summary>
    public JsonObject? Selected => (list.SelectedItem as ListBoxItem)?.Tag as JsonObject;

    JsonObject? Attachment(string? id) => controller.Files.OfType<JsonObject>().FirstOrDefault(f => id is not null && (string?)f["id"] == id);

    // The shell context the inventory's rules read for the selected profile.
    Dictionary<string, string> Context()
    {
        var file = Attachment((string?)Selected?["id"]);
        return new()
        {
            ["selected"] = Selected is null ? "false" : "true", ["selected.attached"] = file is null ? "false" : "true",
            ["selected.pending"] = (string?)file?["pending"] == "true" ? "true" : "false", ["profiles"] = controller.Profiles.Count.ToString(),
        };
    }

    Dictionary<string, string> SelectedArguments() =>
        Selected is { } profile ? new() { ["id"] = (string?)profile["id"] ?? "", ["profile"] = profile.ToJsonString() } : [];

    /// <summary>Fills the profile rows from the controller's profiles, keeping the selection (or selecting <paramref name="select"/>).</summary>
    void Fill(string? select)
    {
        select ??= (string?)Selected?["id"];
        list.Items.Clear();
        foreach (var profile in controller.Profiles.OfType<JsonObject>())
        {
            var id = (string?)profile["id"] ?? "";
            var row = new DockPanel { LastChildFill = true };
            var use = new Button { Content = "Use", MinHeight = 32, Margin = new Thickness(12, 0, 0, 0), VerticalAlignment = VerticalAlignment.Center };
            AutomationProperties.SetAutomationId(use, "settings-button-use");
            var active = string.Equals(id, controller.ActiveProfileId, StringComparison.OrdinalIgnoreCase);
            var item = new Dictionary<string, string> { ["item.active"] = active ? "true" : "false" };
            use.Visibility = controller.IsOffered("settings-button-use", item) ? Visibility.Visible : Visibility.Collapsed;
            use.Click += async (_, _) => await controller.TriggerAsync("settings-button-use", new Dictionary<string, string> { ["id"] = id }, item);
            DockPanel.SetDock(use, Dock.Right);
            row.Children.Add(use);
            var name = new TextBlock
            {
                Text = (string?)profile["name"] ?? "",
                FontWeight = FontWeights.SemiBold,
                TextWrapping = TextWrapping.Wrap,
            };
            var attached = Attachment(id) is not null;
            var labels = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Children = { name } };
            var details = new[] { (string?)profile["accountId"], (string?)profile["resourceRegion"] };
            var summary = string.Join(" · ", details.Where(detail => !string.IsNullOrWhiteSpace(detail)));
            if (summary.Length > 0)
            {
                var metadata = WindowLayout.SecondaryText(summary);
                metadata.Margin = new Thickness(0, 2, 0, 0);
                labels.Children.Add(metadata);
            }
            if (active && attached) labels.Children.Add(WindowLayout.SecondaryText("Active · Attached file"));
            else if (active) labels.Children.Add(WindowLayout.SecondaryText("Active"));
            else if (attached) labels.Children.Add(WindowLayout.SecondaryText("Attached file"));
            row.Children.Add(labels);
            var entry = new ListBoxItem
            {
                Content = row, Tag = profile, Padding = new Thickness(10, 8, 10, 8),
                HorizontalContentAlignment = HorizontalAlignment.Stretch,
            };
            list.Items.Add(entry);
            if (select is not null && string.Equals(id, select, StringComparison.OrdinalIgnoreCase)) list.SelectedItem = entry;
        }
        var settings = controller.AppSettings;
        filling = true;
        connectOnLaunch.IsChecked = (string?)settings["connectOnLaunch"] == "true";
        autoReconnect.IsChecked = (string?)settings["autoReconnect"] != "false";
        clipboardSeconds.Text = settings["clipboardAutoClearSeconds"]?.ToString() ?? "30";
        filling = false;
        Refresh();
    }

    // Shows and enables each control as macOS does for the selected profile.
    void Refresh()
    {
        var context = Context();
        foreach (var (element, id, hide) in gated)
        {
            if (hide) element.Visibility = controller.IsOffered(id, context) ? Visibility.Visible : Visibility.Collapsed;
            element.IsEnabled = controller.IsEnabled(id, context);
        }
    }

    bool filling;

    // A setting checkbox saves its value when the user toggles it, not when the window shows the stored value.
    void Toggled(CheckBox box)
    {
        void Changed(object sender, RoutedEventArgs e) { if (!filling) Setting(box, box.IsChecked == true ? "true" : "false"); }
        box.Checked += Changed;
        box.Unchecked += Changed;
    }

    void Setting(FrameworkElement control, string value) =>
        _ = controller.TriggerAsync(AutomationProperties.GetAutomationId(control), new Dictionary<string, string> { ["value"] = value });

    Button Button(string id, string label, string? tooltip, bool hide)
    {
        var button = new Button { Content = label, Margin = new Thickness(0, 0, 8, 8), MinHeight = 34, MinWidth = 60 };
        if (tooltip is not null) { button.ToolTip = tooltip; AutomationProperties.SetName(button, tooltip); }
        AutomationProperties.SetAutomationId(button, id);
        button.Click += async (_, _) => await controller.TriggerAsync(id, SelectedArguments(), Context());
        gated.Add((button, id, hide));
        return button;
    }

    static MenuItem Item(string id, string label)
    {
        var item = new MenuItem { Header = label, Tag = id };
        AutomationProperties.SetAutomationId(item, id);
        return item;
    }

    static CheckBox Check(string id, string label)
    {
        var box = new CheckBox { Content = new TextBlock { Text = label, TextWrapping = TextWrapping.Wrap }, MinHeight = 34 };
        AutomationProperties.SetName(box, label);
        AutomationProperties.SetAutomationId(box, id);
        return box;
    }

}
