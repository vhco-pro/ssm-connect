using System.Text.Json.Nodes;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;

namespace SSMConnect.App.Shell;

/// <summary>
/// The profile editor, with the macOS editor's fields: general, SSO, workstation, tunnel, connect
/// mode, remote development and web forwards with their proxy suffixes and local forwards. It edits a
/// draft and saves it through the shell controller, which sends saveProfile (with the attached-file
/// consent and conflict handling) or saveLocalCopy. Each control is named by its parity inventory id.
/// </summary>
public sealed class ProfileEditorWindow : Window
{
    readonly ShellController controller;
    readonly bool attached;
    readonly StackPanel panel = new() { Margin = new Thickness(24, 20, 24, 12) };
    readonly Border footer = WindowLayout.Footer(new StackPanel());
    StackPanel section = new();
    JsonObject draft;

    public ProfileEditorWindow(ShellController controller, JsonObject draft, bool attached)
    {
        this.controller = controller;
        this.attached = attached;
        this.draft = Ensure(draft.DeepClone().AsObject());
        Title = (string?)this.draft["name"] is { Length: > 0 } name ? "Edit " + name : "New Profile";
        Width = 700;
        Height = 760;
        MinWidth = 480;
        MinHeight = 440;
        UseLayoutRounding = true;
        var layout = new DockPanel();
        DockPanel.SetDock(footer, Dock.Bottom);
        layout.Children.Add(footer);
        layout.Children.Add(new ScrollViewer { Content = panel, VerticalScrollBarVisibility = ScrollBarVisibility.Auto });
        Content = layout;
        Build();
    }

    /// <summary>The draft as edited so far.</summary>
    public JsonObject Draft => draft;

    static JsonObject Ensure(JsonObject d)
    {
        if (d["webForwards"] is not JsonObject web) d["webForwards"] = web = new JsonObject { ["enabled"] = false };
        if (web["proxySuffixes"] is not JsonArray) web["proxySuffixes"] = new JsonArray();
        if (web["localForwards"] is not JsonArray) web["localForwards"] = new JsonArray();
        if (d["remoteDevelopment"] is not JsonObject) d["remoteDevelopment"] = new JsonObject { ["enabled"] = false };
        if (d["connectAction"] is not JsonObject) d["connectAction"] = new JsonObject { ["dcvViewer"] = new JsonObject() };
        if (d["connectMode"] is null) d["connectMode"] = "singleUser";
        return d;
    }

    string Text(string path)
    {
        var parts = path.Split('.');
        var node = parts.Length == 1 ? draft[parts[0]] : (draft[parts[0]] as JsonObject)?[parts[1]];
        return node?.ToString() ?? "";
    }

    void Set(string path, JsonNode? value)
    {
        var parts = path.Split('.');
        if (parts.Length == 1) draft[parts[0]] = value;
        else ((JsonObject)draft[parts[0]]!)[parts[1]] = value;
    }

    JsonObject Web => (JsonObject)draft["webForwards"]!;
    JsonArray Suffixes => (JsonArray)Web["proxySuffixes"]!;
    JsonArray Forwards => (JsonArray)Web["localForwards"]!;

    static JsonNode? Port(string text) => int.TryParse(text, out var port) && port is >= 1 and <= 65535 ? JsonValue.Create(port) : null;

    // Rebuilds the form from the draft, after a row was added or removed or a choice changed what shows.
    void Build()
    {
        panel.Children.Clear();
        panel.Children.Add(WindowLayout.Heading((string?)draft["name"] is { Length: > 0 } ? "Edit profile" : "New profile", page: true));
        Heading("General");
        Field("profileeditor-textfield-display-name", "Display name", "name");
        Heading("AWS sign-in");
        Field("profileeditor-textfield-sso-start-url", "SSO start URL", "ssoStartUrl");
        Field("profileeditor-textfield-sso-region", "SSO region", "ssoRegion");
        Field("profileeditor-textfield-account-id", "Account ID", "accountId");
        Field("profileeditor-textfield-role-name", "Role name", "roleName");
        Heading("Workstation");
        Field("profileeditor-textfield-resource-region", "Resource region", "resourceRegion");
        Field("profileeditor-textfield-instance-tag-key", "Instance tag key", "instanceTagKey");
        Field("profileeditor-textfield-instance-tag-value", "Instance tag value", "instanceTagValue");
        Field("profileeditor-textfield-dcv-password-secret-id-optional", "DCV password secret id (optional)", "secretId");
        Heading("Tunnel");
        var ports = Row();
        PortField(ports, "profileeditor-textfield-local-port", "Local port", "localPort");
        PortField(ports, "profileeditor-textfield-remote-port", "Remote port", "remotePort");
        var dcv = Check("profileeditor-toggle-open-dcv-viewer-automatically", "Open DCV Viewer automatically",
                        (draft["connectAction"] as JsonObject)?.ContainsKey("dcvViewer") == true);
        dcv.Click += (_, _) => draft["connectAction"] = dcv.IsChecked == true ? new JsonObject { ["dcvViewer"] = new JsonObject() }
                                                                              : new JsonObject { ["tunnelOnly"] = new JsonObject() };
        Heading("Connect mode");
        var mode = Picker("profileeditor-picker-mode", ["Single-user", "Multi-user"], Text("connectMode") == "multiUser" ? 1 : 0);
        mode.SelectionChanged += (_, _) => { Set("connectMode", mode.SelectedIndex == 1 ? "multiUser" : "singleUser"); Build(); };
        if (Text("connectMode") == "multiUser") PortField(Row(), "profileeditor-textfield-agent-port", "Agent port", "agentRemotePort");

        Heading("Remote development");
        var native = Check("profileeditor-toggle-enable-native-vs-code-access", "Enable native VS Code access", Text("remoteDevelopment.enabled") == "true");
        native.Click += (_, _) => { Set("remoteDevelopment.enabled", native.IsChecked == true); Build(); };
        Field("profileeditor-textfield-remote-folder-optional", "Remote folder (optional), /home/user/code/project", "remoteDevelopment.folder")
            .IsEnabled = Text("remoteDevelopment.enabled") == "true";

        Heading("Web forwards");
        var enabled = Text("webForwards.enabled") == "true";
        var webToggle = Check("profileeditor-toggle-enable-web-forwards", "Enable web forwards", enabled);
        webToggle.Click += (_, _) => { Set("webForwards.enabled", webToggle.IsChecked == true); Build(); };
        var web = new StackPanel { IsEnabled = enabled };
        section.Children.Add(web);
        Field("profileeditor-textfield-ssh-user-optional", "SSH user (optional)", "webForwards.sshUser", web);
        var socksRow = Row(web);
        var socks = Check("profileeditor-toggle-socks-proxy", "SOCKS proxy", Text("webForwards.socksPort").Length > 0, socksRow);
        socks.Click += (_, _) => { Set("webForwards.socksPort", socks.IsChecked == true ? 1080 : null); Build(); };
        if (Text("webForwards.socksPort").Length > 0) PortField(socksRow, "profileeditor-textfield-socks-port", "SOCKS port", "webForwards.socksPort");
        var browsers = new[] { "automatic", "chrome", "edge", "zen" };
        var browserRow = Row(web);
        var browserField = GroupField(browserRow, "Browser");
        var browser = Picker("profileeditor-picker-browser", browsers, Math.Max(0, Array.IndexOf(browsers, Text("webForwards.browser"))), browserField);
        browser.SelectionChanged += (_, _) => Set("webForwards.browser", browsers[Math.Max(0, browser.SelectedIndex)]);
        var modeField = GroupField(browserRow, "Browser mode");
        var existing = Text("webForwards.browserMode") == "existing";
        var browserMode = Picker("profileeditor-picker-browser-mode", ["Separate Browser", "Use My Browser"], existing ? 1 : 0, modeField);
        browserMode.SelectionChanged += (_, _) => { Set("webForwards.browserMode", browserMode.SelectedIndex == 1 ? "existing" : "separate"); Build(); };
        if (existing)
        {
            var profileRow = Row(web);
            profileRow.Children.Add(Label("Profile: " + (Text("webForwards.browserProfilePath") is { Length: > 0 } p ? p : "Not selected")));
            var choose = Button("profileeditor-button-choose-profile-folder", "Choose Profile Folder", profileRow);
            choose.Click += (_, _) =>
            {
                if (controller.ChooseFolder("Choose the Zen profile folder") is { } folder) { Set("webForwards.browserProfilePath", folder); Build(); }
            };
            web.Children.Add(new TextBlock { Text = "Zen only. Chrome requires a separately approved proxy extension and is unavailable in this mode.",
                                             FontSize = 11, TextWrapping = TextWrapping.Wrap });
        }
        for (var i = 0; i < Suffixes.Count; i++)
        {
            var index = i;
            var row = Row(web);
            var suffix = new TextBox { Text = Suffixes[index]?.ToString() ?? "", MinWidth = 300 };
            AutomationProperties.SetAutomationId(suffix, "profileeditor-textfield-domain-suffix");
            suffix.LostFocus += (_, _) => Suffixes[index] = suffix.Text;
            row.Children.Add(suffix);
            var remove = Button("profileeditor-button-remove-domain", "−", row);
            remove.ToolTip = "Remove domain";
            AutomationProperties.SetName(remove, "Remove domain");
            remove.Click += (_, _) => { Suffixes.RemoveAt(index); Build(); };
        }
        var addDomain = Button("profileeditor-button-add-a-proxy-domain-suffix", "Add Domain", web);
        addDomain.Click += (_, _) => { Suffixes.Add(""); Build(); };
        for (var i = 0; i < Forwards.Count; i++)
        {
            var forward = (JsonObject)Forwards[i]!;
            var index = i;
            var box = new StackPanel();
            web.Children.Add(WindowLayout.Card(box, padding: 12));
            var top = Row(box);
            ForwardField(top, forward, "profileeditor-textfield-name", "Name", "name");
            var remove = Button("profileeditor-button-remove-local-forward", "−", top);
            remove.ToolTip = "Remove local forward";
            AutomationProperties.SetName(remove, "Remove local forward");
            remove.Click += (_, _) => { Forwards.RemoveAt(index); Build(); };
            var portRow = Row(box);
            ForwardField(portRow, forward, "profileeditor-textfield-local-port-2", "Local port", "localPort");
            ForwardField(portRow, forward, "profileeditor-textfield-remote-port-2", "Remote port", "remotePort");
            ForwardField(Row(box), forward, "profileeditor-textfield-remote-host", "Remote host", "remoteHost");
            ForwardField(Row(box), forward, "profileeditor-textfield-open-path-optional", "Open path (optional)", "openPath");
        }
        var addForward = Button("profileeditor-button-add-local-forward", "Add Local Forward", web);
        addForward.Click += (_, _) =>
        {
            Forwards.Add(new JsonObject { ["name"] = "New Forward", ["localPort"] = 8080, ["remoteHost"] = "127.0.0.1", ["remotePort"] = 8080 });
            Build();
        };

        var buttons = new WrapPanel { HorizontalAlignment = HorizontalAlignment.Right };
        footer.Child = buttons;
        Button("profileeditor-button-cancel", "Cancel", buttons).Click += (_, _) => Close();
        var context = new Dictionary<string, string> { ["item.attached"] = attached ? "true" : "false" };
        var localCopy = Button("profileeditor-button-save-a-local-copy", "Save a Local Copy", buttons);
        localCopy.Visibility = controller.IsOffered("profileeditor-button-save-a-local-copy", context) ? Visibility.Visible : Visibility.Collapsed;
        localCopy.Click += async (_, _) =>
        {
            await controller.TriggerAsync("profileeditor-button-save-a-local-copy",
                                          new Dictionary<string, string> { ["id"] = (string?)draft["id"] ?? "", ["profile"] = draft.ToJsonString() }, context);
            Close();
        };
        var save = Button("profileeditor-button-save", "Save", buttons);
        save.SetResourceReference(StyleProperty, "AccentButtonStyle");
        save.IsDefault = true;
        save.Click += async (_, _) => { await controller.SaveProfileAsync(draft.ToJsonString()); Close(); };
    }

    void Heading(string text)
    {
        section = new StackPanel();
        section.Children.Add(WindowLayout.Heading(text));
        panel.Children.Add(WindowLayout.Card(section));
    }

    WrapPanel Row(Panel? parent = null)
    {
        var row = new WrapPanel { Margin = new Thickness(0, 4, 0, 4) };
        (parent ?? section).Children.Add(row);
        return row;
    }

    static TextBlock Label(string text) => new() { Text = text, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 6, 0) };

    static StackPanel GroupField(Panel row, string label)
    {
        var group = new StackPanel { Margin = new Thickness(0, 0, 16, 8) };
        group.Children.Add(new TextBlock { Text = label, Margin = new Thickness(0, 0, 0, 4) });
        row.Children.Add(group);
        return group;
    }

    TextBox Field(string id, string label, string path, Panel? parent = null)
    {
        var target = parent ?? section;
        target.Children.Add(new TextBlock { Text = label, Margin = new Thickness(0, 4, 0, 4), TextWrapping = TextWrapping.Wrap });
        var box = new TextBox { Text = Text(path), Margin = new Thickness(0, 0, 0, 8), MinHeight = 32 };
        AutomationProperties.SetAutomationId(box, id);
        AutomationProperties.SetName(box, label);
        box.LostFocus += (_, _) => Set(path, box.Text);
        target.Children.Add(box);
        return box;
    }

    void PortField(Panel row, string id, string label, string path)
    {
        var group = GroupField(row, label);
        var box = new TextBox { Text = Text(path), Width = 96, MinHeight = 32 };
        AutomationProperties.SetAutomationId(box, id);
        AutomationProperties.SetName(box, label);
        box.LostFocus += (_, _) => { if (Port(box.Text) is { } port) Set(path, port); };
        group.Children.Add(box);
    }

    static void ForwardField(Panel row, JsonObject forward, string id, string label, string key)
    {
        var group = GroupField(row, label);
        var box = new TextBox { Text = forward[key]?.ToString() ?? "", MinHeight = 32, MinWidth = key.EndsWith("Port", StringComparison.Ordinal) ? 96 : 200 };
        AutomationProperties.SetAutomationId(box, id);
        AutomationProperties.SetName(box, label);
        box.LostFocus += (_, _) => forward[key] = key.EndsWith("Port", StringComparison.Ordinal) ? Port(box.Text) : JsonValue.Create(box.Text);
        group.Children.Add(box);
    }

    CheckBox Check(string id, string label, bool value, Panel? parent = null)
    {
        var box = new CheckBox { Content = label, IsChecked = value, Margin = new Thickness(0, 2, 8, 2), MinHeight = 32 };
        AutomationProperties.SetAutomationId(box, id);
        (parent ?? section).Children.Add(box);
        return box;
    }

    ComboBox Picker(string id, IReadOnlyList<string> options, int selected, Panel? parent = null)
    {
        var box = new ComboBox { MinWidth = 150, MinHeight = 32 };
        foreach (var option in options) box.Items.Add(option);
        box.SelectedIndex = selected;
        AutomationProperties.SetAutomationId(box, id);
        (parent ?? section).Children.Add(box);
        return box;
    }

    Button Button(string id, string label, Panel parent)
    {
        var button = new Button { Content = label, MinHeight = 34, Margin = new Thickness(0, 4, 8, 4), MinWidth = 36 };
        AutomationProperties.SetAutomationId(button, id);
        parent.Children.Add(button);
        return button;
    }
}

/// <summary>The connection log, as the macOS Log window shows it: the helper's entries, and Clear.</summary>
public sealed class LogWindow : Window
{
    public LogWindow(ShellController controller, IReadOnlyList<JsonObject> entries)
    {
        Title = "SSM Connect Log";
        Width = 720;
        Height = 500;
        MinWidth = 440;
        MinHeight = 320;
        var dock = new DockPanel { Margin = new Thickness(24, 20, 24, 16) };
        var heading = WindowLayout.Heading("Connection log", page: true);
        DockPanel.SetDock(heading, Dock.Top);
        dock.Children.Add(heading);
        var actions = new DockPanel { Margin = new Thickness(0, 4, 0, 0) };
        DockPanel.SetDock(actions, Dock.Bottom);
        var count = WindowLayout.SecondaryText(entries.Count + " entries");
        count.VerticalAlignment = VerticalAlignment.Center;
        actions.Children.Add(count);
        var clear = new Button { Content = "Clear", Padding = new Thickness(12, 4, 12, 4), HorizontalAlignment = HorizontalAlignment.Right };
        AutomationProperties.SetAutomationId(clear, "log-button-clear");
        actions.Children.Add(clear);
        dock.Children.Add(actions);
        var lines = new ListBox();
        ScrollViewer.SetHorizontalScrollBarVisibility(lines, ScrollBarVisibility.Disabled);
        foreach (var entry in entries)
        {
            var group = new StackPanel { Margin = new Thickness(4) };
            group.Children.Add(WindowLayout.SecondaryText($"{(string?)entry["time"]}  ·  {(string?)entry["category"]}"));
            group.Children.Add(new TextBlock { Text = (string?)entry["message"], TextWrapping = TextWrapping.Wrap });
            lines.Items.Add(new ListBoxItem { Content = group, HorizontalContentAlignment = HorizontalAlignment.Stretch });
        }
        if (entries.Count == 0) lines.Items.Add(new TextBlock { Text = "Connection events appear here as they happen." });
        dock.Children.Add(lines);
        clear.Click += async (_, _) =>
        {
            await controller.TriggerAsync("log-button-clear");
            lines.Items.Clear();
            count.Text = "0 entries";
        };
        Content = dock;
    }
}

/// <summary>About SSM Connect, as the macOS About window: version, licence, project and release notes links, and the connection states legend.</summary>
public sealed class AboutWindow : Window
{
    static readonly string[] States =
    [
        "Disconnected: idle, not connected", "Authenticating: SSO sign-in", "Resolving: finding the instance by its tag",
        "Starting: starting a stopped workstation", "Waiting for SSM: waiting for the SSM agent",
        "Tunneling: starting the session and the plugin", "Connected: the tunnel is up", "Error: something failed",
    ];

    public AboutWindow(ShellController controller)
    {
        Title = "About SSM Connect";
        Width = 500;
        SizeToContent = SizeToContent.Height;
        var panel = new StackPanel { Margin = new Thickness(24, 20, 24, 12) };
        panel.Children.Add(WindowLayout.Heading("SSM Connect", page: true));
        // The build the shell and helper share, as the Linux About window shows it.
        var product = new StackPanel();
        product.Children.Add(WindowLayout.SecondaryText("Version " + HelperBuild.Current));
        var links = new WrapPanel { Margin = new Thickness(0, 12, 0, 0) };
        product.Children.Add(links);
        foreach (var (id, label) in new[] { ("about-link-apache-license-2-0", "Apache License 2.0"), ("about-link-project", "Project"),
                                            ("about-link-release-notes", "Release Notes") })
        {
            var link = new Button { Content = label, Margin = new Thickness(0, 0, 8, 4), MinHeight = 32 };
            AutomationProperties.SetAutomationId(link, id);
            link.Click += async (_, _) => await controller.TriggerAsync(id);
            links.Children.Add(link);
        }
        panel.Children.Add(WindowLayout.Card(product));
        var legend = new StackPanel();
        foreach (var state in States) legend.Children.Add(new TextBlock { Text = state, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 2, 0, 2) });
        var expander = new Expander { Header = "Connection States", Content = legend, Margin = new Thickness(0, 8, 0, 0) };
        AutomationProperties.SetAutomationId(expander, "about-disclosuregroup-connection-states");
        panel.Children.Add(expander);
        Content = panel;
    }
}
