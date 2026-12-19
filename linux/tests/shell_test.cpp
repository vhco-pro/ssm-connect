// Copyright (c) 2026 VH & Co BV. Licensed under the Apache License 2.0. See LICENSE for details.
//
// The Qt shell's drive-through (T25, AC-11, AC-14): every tray action and every settings action
// reaches the helper as its command, and the helper's requests reach Linux through the shell's
// platform port. Runs with the offscreen platform against an in-process helper.

#include "fakes.h"
#include "linux_shell_platform.h"
#include "shell_controller.h"
#include "sleep_watcher.h"
#include "startup_registration.h"
#include "tray.h"

#include <QAccessible>
#include <QJsonArray>
#include <QJsonDocument>
#include <algorithm>
#include <functional>
#include <QAction>
#include <QApplication>
#include <QClipboard>
#include <QDBusMessage>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QMenu>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQmlError>
#include <QQuickItem>
#include <QQuickWindow>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

using namespace ssmconnect;
using namespace ssmconnect::testing;

namespace {

class RecordingPlatform : public ShellPlatform {
public:
    QStringList calls;
    QString dcvViewerPath() const override { return QStringLiteral("/usr/bin/dcvviewer"); }
    void openUrl(const QString &url) override { calls << "open " + url; }
    void start(const QString &path, const QStringList &arguments) override {
        calls << QStringLiteral("start %1 %2").arg(QFileInfo(path).fileName(), arguments.join(' '));
    }
    void setClipboard(const QString &text, int) override { calls << "clipboard " + text; }
    void reveal(const QString &path) override { calls << "reveal " + path; }
    QString lastBody;
    void notify(const QString &title, const QString &body) override {
        lastBody = body;
        calls << "notify " + title;
    }
    void showError(const QString &action, const QString &message) override { calls << QStringLiteral("error %1: %2").arg(action, message); }
    bool confirmAnswer = false;
    bool confirm(const QString &title, const QString &message) override {
        Q_UNUSED(message);
        calls << "confirm " + title;
        return confirmAnswer;
    }
    QString chooseProfileFile() override { return QStringLiteral("/home/u/workstation.ssmconnect"); }
    int choose(const QString &title, const QString &message, const QStringList &options) override {
        calls << QStringLiteral("choose %1: %2 [%3]").arg(title, message, options.join(','));
        return 0;
    }
};

QJsonObject respond(const QString &name) {
    if (name == "reviewFileChanges") {
        return completed({{"pending", "true"},
                          {"document", R"({"accountId":"111122223333","roleName":"Admin","resourceRegion":"eu-central-1","instanceTagKey":"Name","instanceTagValue":"ws"})"}});
    }
    if (name == "listProfiles") {
        return completed({{"profiles", R"([{"id":"55555555-5555-4555-8555-555555555555","name":"Workstation","ssoRegion":"eu-west-1"}])"},
                          {"active", ""}});
    }
    return completed();
}

/// Finds an item by objectName in the visual tree: items a Repeater creates have a visual
/// parent but no QObject parent, so findChild does not reach them.
QQuickItem *findItem(QQuickItem *item, const QString &name) {
    if (!item) return nullptr;
    if (item->objectName() == name) return item;
    for (QQuickItem *child : item->childItems())
        if (QQuickItem *found = findItem(child, name)) return found;
    return nullptr;
}

QQuickItem *findItem(QObject *root, const QString &name) {
    auto *window = qobject_cast<QQuickWindow *>(root);
    return findItem(window ? window->contentItem() : qobject_cast<QQuickItem *>(root), name);
}

} // namespace

class ShellTest : public QObject {
    Q_OBJECT

private slots:
    void trayShowsUnavailableLocalForwardsAsDisabledWithReason() {
        ManualClock clock;
        FakeSpawner spawner;
        spawner.configure = [](FakeHelper &helper) { helper.onCommand = [](const QString &name) { return respond(name); }; };
        HelperHost host(spawner, Build, limits(), clock);
        host.start();
        QTRY_COMPARE(host.status(), HelperHostStatus::Ready);
        RecordingPlatform platform;
        ShellController controller(host, platform);
        Tray tray(controller, [] {}, [] {}, [] {});

        spawner.started[0]->deliver({
            {"type", "event"},
            {"sequence", 1},
            {"workflow", "details"},
            {"name", "details"},
            {"fields", QJsonObject{
                {"profiles", "1"},
                {"desktop.state", "disconnected"},
                {"web.enabled", "true"},
                {"web.state", "On"},
                {"web.forwards", R"([{"name":"Dashboard","localPort":"4466","openPath":"/"},{"name":"Raw","localPort":"5000","openPath":""},{"name":"Metrics","localPort":"9090","openPath":"/metrics"}])"},
                {"web.unavailableForwards", R"([{"name":"Dashboard","localPort":4466,"reason":"Dashboard: port 4466 is already in use by Code.exe","ownerProcess":"Code.exe"},{"name":"Raw","localPort":5000,"reason":"Raw: port 5000 is already in use"}])"},
            }},
        });

        QTRY_VERIFY(std::any_of(tray.menu()->actions().begin(), tray.menu()->actions().end(), [](QAction *a) {
            return a->text() == QStringLiteral("Dashboard: port 4466 is already in use by Code.exe");
        }));
        const QList<QAction *> actions = tray.menu()->actions();
        auto findByText = [&](const QString &text) -> QAction * {
            for (QAction *action : actions) {
                if (action->text() == text) return action;
            }
            return nullptr;
        };
        QAction *busyDashboard = findByText(QStringLiteral("Dashboard: port 4466 is already in use by Code.exe"));
        QAction *busyRaw = findByText(QStringLiteral("Raw: port 5000 is already in use"));
        QAction *freeMetrics = findByText(QStringLiteral("Open Metrics"));
        QVERIFY(busyDashboard != nullptr);
        QVERIFY(!busyDashboard->isEnabled());
        QVERIFY(busyRaw != nullptr);
        QVERIFY(!busyRaw->isEnabled());
        QVERIFY(findByText(QStringLiteral("Open Dashboard")) == nullptr);
        QVERIFY(freeMetrics != nullptr);
        QVERIFY(freeMetrics->isEnabled());
    }

    void trayAndSettingsControlsReachTheHelper() {
        ManualClock clock;
        FakeSpawner spawner;
        spawner.configure = [](FakeHelper &helper) { helper.onCommand = [](const QString &name) { return respond(name); }; };
        HelperHost host(spawner, Build, limits(), clock);
        host.start();
        QTRY_COMPARE(host.status(), HelperHostStatus::Ready);
        RecordingPlatform platform;
        ShellController controller(host, platform);
        spawner.started[0]->deliver({{"type", "event"}, {"sequence", 1}, {"workflow", "details"}, {"name", "details"},
                                     {"fields", QJsonObject{{"profiles", "1"}, {"desktop.state", "disconnected"}}}});
        QTRY_COMPARE(controller.details().value("desktop.state").toString(), QStringLiteral("disconnected"));

        // The tray: its items are the macOS menu's controls, shown and enabled as macOS shows them.
        Tray tray(controller, [] {}, [] {}, [] {});
        bool aboutShown = false;
        connect(&controller, &ShellController::showAboutRequested, this, [&] { aboutShown = true; });
        auto *connectItem = tray.menu()->findChild<QAction *>("menucontent-button-machine-actiontitle");
        QVERIFY(connectItem && connectItem->isVisible() && connectItem->isEnabled());
        QCOMPARE(connectItem->text(), QStringLiteral("Connect"));
        QVERIFY(!tray.menu()->findChild<QAction *>("menucontent-button-disconnect")->isVisible());
        connectItem->trigger();
        QTRY_VERIFY(spawner.started[0]->commands().contains("connect"));
        tray.menu()->findChild<QAction *>("menucontent-button-show-log")->trigger();
        QTRY_VERIFY(spawner.started[0]->commands().contains("getLog"));
        tray.menu()->findChild<QAction *>("menucontent-button-about")->trigger();
        QVERIFY(aboutShown);

        // The settings window: select the profile, duplicate it, edit it, and change a setting.
        QQmlApplicationEngine engine;
        engine.rootContext()->setContextProperty("shell", &controller);
        engine.load(QUrl(QStringLiteral("qrc:/qml/Settings.qml")));
        QVERIFY(!engine.rootObjects().isEmpty());
        QObject *window = engine.rootObjects().first();
        QTRY_COMPARE(controller.profiles().size(), qsizetype(1));
        auto *list = findItem(window, "profiles");
        QVERIFY(list);
        // A profile row is selected through its accessible press action, as a screen reader does.
        QAccessible::setActive(true);
        QTRY_VERIFY(findItem(window, "profile-row"));
        QAccessibleInterface *row = QAccessible::queryAccessibleInterface(findItem(window, "profile-row"));
        QVERIFY(row && row->actionInterface());
        QVERIFY(row->text(QAccessible::Name).contains(QStringLiteral("Workstation")));
        row->actionInterface()->doAction(QAccessibleActionInterface::pressAction());
        QTRY_COMPARE(list->property("currentIndex").toInt(), 0);
        auto *clipboard = QAccessible::queryAccessibleInterface(findItem(window, "settings-clipboard-auto-clear"));
        QVERIFY(clipboard && !clipboard->text(QAccessible::Name).isEmpty());
        auto *remove = findItem(window, "settings-button-delete-the-selected-profile");
        QVERIFY(remove);
        QTRY_VERIFY(!remove->property("enabled").toBool()); // the last profile cannot be deleted, as on macOS
        auto *duplicate = findItem(window, "settings-button-duplicate-the-selected-profile");
        QTRY_VERIFY(duplicate && duplicate->property("enabled").toBool());
        // Buttons are pressed through their accessible press action, as a screen reader does.
        QAccessibleInterface *duplicateA11y = QAccessible::queryAccessibleInterface(duplicate);
        QVERIFY(duplicateA11y && duplicateA11y->actionInterface());
        duplicateA11y->actionInterface()->doAction(QAccessibleActionInterface::pressAction());
        QTRY_VERIFY(spawner.started[0]->commands().contains("duplicateProfile"));
        QVariantMap edited;
        connect(&controller, &ShellController::editProfileRequested, this, [&](const QVariantMap &profile) { edited = profile; });
        QAccessible::queryAccessibleInterface(findItem(window, "settings-button-edit"))->actionInterface()->doAction(QAccessibleActionInterface::pressAction());
        QTRY_COMPARE(edited.value("id").toString(), QStringLiteral("55555555-5555-4555-8555-555555555555"));
        auto *reconnect = findItem(window, "settings-toggle-reconnect-automatically-if-the-tunnel-drops");
        QVERIFY(reconnect);
        QVERIFY(QMetaObject::invokeMethod(reconnect, "toggled"));
        QTRY_VERIFY(spawner.started[0]->commands().contains("saveSettings"));
        // A screen reader toggles a setting with the box's Toggle action, which saves it as a click does.
        QAccessibleInterface *onLaunch = QAccessible::queryAccessibleInterface(findItem(window, "settings-toggle-connect-automatically-on-launch"));
        QVERIFY(onLaunch && onLaunch->actionInterface());
        onLaunch->actionInterface()->doAction(QAccessibleActionInterface::toggleAction());
        QTRY_VERIFY(std::any_of(spawner.started[0]->receivedFrames.begin(), spawner.started[0]->receivedFrames.end(), [](const QJsonObject &frame) {
            return frame.value("name") == "saveSettings" && frame.value("arguments").toObject().value("connectOnLaunch") == "true";
        }));
        QVERIFY(std::any_of(spawner.started[0]->receivedFrames.begin(), spawner.started[0]->receivedFrames.end(), [](const QJsonObject &frame) {
            return frame.value("name") == "saveSettings" && frame.value("arguments").toObject().contains("autoReconnect");
        }));
        for (const auto &frame : spawner.started[0]->receivedFrames) {
            if (frame.value("name") == "duplicateProfile")
                QCOMPARE(frame.value("arguments").toObject().value("id").toString(), QStringLiteral("55555555-5555-4555-8555-555555555555"));

        }
    }

    // The profile editor's fields, pickers and toggles, operated as a user does with the keyboard,
    // reach the saved profile, and a reopened editor shows them (T69, AC-29).
    void editorFieldsPickersAndTogglesReachTheSavedProfile() {
        ManualClock clock;
        FakeSpawner spawner;
        spawner.configure = [](FakeHelper &helper) { helper.onCommand = [](const QString &name) { return respond(name); }; };
        HelperHost host(spawner, Build, limits(), clock);
        host.start();
        QTRY_COMPARE(host.status(), HelperHostStatus::Ready);
        RecordingPlatform platform;
        ShellController controller(host, platform);
        const QVariantMap draft{
            {"id", "55555555-5555-4555-8555-555555555555"}, {"name", "Workstation"}, {"connectMode", "multiUser"},
            {"localPort", 8443}, {"remotePort", 8443}, {"agentRemotePort", 8444}, {"connectAction", QVariantMap{{"dcvViewer", QVariantMap{}}}},
            {"remoteDevelopment", QVariantMap{{"enabled", true}}},
            {"webForwards", QVariantMap{{"enabled", true}, {"socksPort", 1080}, {"browser", "automatic"}, {"browserMode", "separate"},
                                        {"proxySuffixes", QVariantList{".internal"}},
                                        {"localForwards", QVariantList{QVariantMap{{"name", "Dashboard"}, {"localPort", 8080},
                                                                                   {"remoteHost", "127.0.0.1"}, {"remotePort", 80}}}}}}};
        auto open = [&](QQmlApplicationEngine &engine, const QVariantMap &profile) -> QQuickWindow * {
            engine.rootContext()->setContextProperty("shell", &controller);
            engine.setInitialProperties({{"draft", profile}});
            engine.load(QUrl(QStringLiteral("qrc:/qml/Editor.qml")));
            auto *window = engine.rootObjects().isEmpty() ? nullptr : qobject_cast<QQuickWindow *>(engine.rootObjects().first());
            if (window) {
                window->requestActivate();
                (void)QTest::qWaitForWindowExposed(window);
            }
            return window;
        };
        const QList<QPair<QString, QString>> typed{
            {"profileeditor-textfield-display-name", "Edited"}, {"profileeditor-textfield-sso-start-url", "https://d-1.awsapps.com/start"},
            {"profileeditor-textfield-sso-region", "eu-north-1"}, {"profileeditor-textfield-account-id", "999988887777"},
            {"profileeditor-textfield-role-name", "Ops"}, {"profileeditor-textfield-resource-region", "eu-west-3"},
            {"profileeditor-textfield-instance-tag-key", "Team"}, {"profileeditor-textfield-instance-tag-value", "dev"},
            {"profileeditor-textfield-dcv-password-secret-id-optional", "sec/x"}, {"profileeditor-textfield-local-port", "18444"},
            {"profileeditor-textfield-remote-port", "8445"}, {"profileeditor-textfield-agent-port", "8446"},
            {"profileeditor-textfield-remote-folder-optional", "/home/u/p"}, {"profileeditor-textfield-ssh-user-optional", "dev"},
            {"profileeditor-textfield-socks-port", "11090"}, {"profileeditor-textfield-domain-suffix", ".corp"},
            {"profileeditor-textfield-name", "Grafana"}, {"profileeditor-textfield-local-port-2", "3001"},
            {"profileeditor-textfield-remote-port-2", "3000"}, {"profileeditor-textfield-remote-host", "10.0.0.5"},
            {"profileeditor-textfield-open-path-optional", "/d"}};
        QJsonObject saved;
        {
            QQmlApplicationEngine engine;
            QQuickWindow *window = open(engine, draft);
            QVERIFY(window);
            auto press = [&](const char *name, Qt::Key key) {
                QQuickItem *item = findItem(window, QString::fromLatin1(name));
                QVERIFY2(item, name);
                item->forceActiveFocus();
                QTest::keyClick(window, key);
                QTest::qWait(20);
            };
            for (const auto &[name, value] : typed) {
                QQuickItem *field = findItem(window, name);
                QVERIFY2(field, qPrintable(name));
                field->forceActiveFocus();
                QMetaObject::invokeMethod(field, "selectAll");
                for (const QChar c : value) QTest::keyClick(window, c.toLatin1()); // typed one key at a time
                QTest::keyClick(window, Qt::Key_Return); // finishes the edit, as leaving the field does
                QTest::qWait(10);
            }
            press("profileeditor-picker-browser", Qt::Key_Down);      // automatic -> chrome
            press("profileeditor-picker-browser-mode", Qt::Key_Down); // separate -> existing
            press("profileeditor-picker-mode", Qt::Key_Up);           // multi-user -> single-user
            press("profileeditor-toggle-open-dcv-viewer-automatically", Qt::Key_Space);
            press("profileeditor-toggle-enable-native-vs-code-access", Qt::Key_Space);
            const qsizetype before = qsizetype(spawner.started[0]->receivedFrames.size());
            QAccessible::setActive(true);
            QAccessible::queryAccessibleInterface(findItem(window, "profileeditor-button-save"))
                ->actionInterface()->doAction(QAccessibleActionInterface::pressAction());
            QTRY_VERIFY(std::any_of(spawner.started[0]->receivedFrames.begin() + before, spawner.started[0]->receivedFrames.end(),
                                    [](const QJsonObject &f) { return f.value("name") == "saveProfile"; }));
            for (auto it = spawner.started[0]->receivedFrames.rbegin(); it != spawner.started[0]->receivedFrames.rend(); ++it)
                if (it->value("name") == "saveProfile") {
                    saved = QJsonDocument::fromJson(it->value("arguments").toObject().value("profile").toString().toUtf8()).object();
                    break;
                }
        }
        const QJsonObject web = saved.value("webForwards").toObject();
        const QJsonObject forward = web.value("localForwards").toArray().at(0).toObject();
        QCOMPARE(saved.value("name").toString(), QStringLiteral("Edited"));
        QCOMPARE(saved.value("ssoStartUrl").toString(), QStringLiteral("https://d-1.awsapps.com/start"));
        QCOMPARE(saved.value("ssoRegion").toString(), QStringLiteral("eu-north-1"));
        QCOMPARE(saved.value("accountId").toString(), QStringLiteral("999988887777"));
        QCOMPARE(saved.value("roleName").toString(), QStringLiteral("Ops"));
        QCOMPARE(saved.value("resourceRegion").toString(), QStringLiteral("eu-west-3"));
        QCOMPARE(saved.value("instanceTagKey").toString(), QStringLiteral("Team"));
        QCOMPARE(saved.value("instanceTagValue").toString(), QStringLiteral("dev"));
        QCOMPARE(saved.value("secretId").toString(), QStringLiteral("sec/x"));
        QCOMPARE(saved.value("localPort").toInt(), 18444);
        QCOMPARE(saved.value("remotePort").toInt(), 8445);
        QCOMPARE(saved.value("agentRemotePort").toInt(), 8446);
        QCOMPARE(saved.value("connectMode").toString(), QStringLiteral("singleUser"));
        QVERIFY(saved.value("connectAction").toObject().contains("tunnelOnly"));
        QCOMPARE(saved.value("remoteDevelopment").toObject().value("enabled").toBool(), false);
        QCOMPARE(saved.value("remoteDevelopment").toObject().value("folder").toString(), QStringLiteral("/home/u/p"));
        QCOMPARE(web.value("sshUser").toString(), QStringLiteral("dev"));
        QCOMPARE(web.value("socksPort").toInt(), 11090);
        QCOMPARE(web.value("browser").toString(), QStringLiteral("chrome"));
        QCOMPARE(web.value("browserMode").toString(), QStringLiteral("existing"));
        QCOMPARE(web.value("proxySuffixes").toArray().at(0).toString(), QStringLiteral(".corp"));
        QCOMPARE(forward.value("name").toString(), QStringLiteral("Grafana"));
        QCOMPARE(forward.value("localPort").toInt(), 3001);
        QCOMPARE(forward.value("remotePort").toInt(), 3000);
        QCOMPARE(forward.value("remoteHost").toString(), QStringLiteral("10.0.0.5"));
        QCOMPARE(forward.value("openPath").toString(), QStringLiteral("/d"));
        // Reopened with the saved profile, the editor shows every value.
        QQmlApplicationEngine engine;
        QVariantMap reloaded = saved.toVariantMap();
        reloaded.insert("connectMode", "multiUser"); // shows the agent port again
        QVariantMap development = reloaded.value("remoteDevelopment").toMap();
        development.insert("enabled", true);         // enables the remote folder again
        reloaded.insert("remoteDevelopment", development);
        QQuickWindow *window = open(engine, reloaded);
        QVERIFY(window);
        for (const auto &[name, value] : typed) {
            QQuickItem *field = findItem(window, name);
            QVERIFY2(field && field->property("text").toString() == value, qPrintable(name + " shows " + (field ? field->property("text").toString() : QString())));
        }
    }

    void everyWindowLoadsWithoutQmlErrors() {
        ManualClock clock;
        FakeSpawner spawner;
        spawner.configure = [](FakeHelper &helper) { helper.onCommand = [](const QString &name) { return respond(name); }; };
        HelperHost host(spawner, Build, limits(), clock);
        host.start();
        QTRY_COMPARE(host.status(), HelperHostStatus::Ready);
        RecordingPlatform platform;
        ShellController controller(host, platform);
        const QStringList windows{QStringLiteral("Settings"), QStringLiteral("Editor"), QStringLiteral("Log"), QStringLiteral("About")};
        for (const QString &name : windows) {
            QQmlApplicationEngine engine;
            QStringList warnings;
            connect(&engine, &QQmlApplicationEngine::warnings, this, [&](const QList<QQmlError> &errors) {
                for (const QQmlError &error : errors) warnings << error.toString();
            });
            engine.rootContext()->setContextProperty("shell", &controller);
            engine.load(QUrl(QStringLiteral("qrc:/qml/%1.qml").arg(name)));
            QVERIFY2(!engine.rootObjects().isEmpty(), qPrintable(name + ": " + warnings.join("; ")));
            QTest::qWait(20);
            QVERIFY2(warnings.isEmpty(), qPrintable(name + ": " + warnings.join("; ")));
            if (name != QStringLiteral("Editor")) continue;
            // Every field a screen reader reaches says what it is, with every optional section shown.
            QObject *editor = engine.rootObjects().first();
            editor->setProperty("draft", QVariantMap{
                {"name", "Workstation"}, {"connectMode", "multiUser"}, {"remoteDevelopment", QVariantMap{{"enabled", true}}},
                {"webForwards", QVariantMap{{"enabled", true}, {"socksPort", 1080}, {"browserMode", "existing"},
                                            {"proxySuffixes", QVariantList{".internal"}},
                                            {"localForwards", QVariantList{QVariantMap{{"name", "Dashboard"}, {"localPort", 8080},
                                                                                       {"remoteHost", "127.0.0.1"}, {"remotePort", 80}}}}}}});
            QTest::qWait(50);
            QAccessible::setActive(true);
            QStringList unnamed;
            std::function<void(QQuickItem *)> visit = [&](QQuickItem *item) {
                const QString type = QString::fromLatin1(item->metaObject()->className());
                if (item->isVisible() && item->objectName().startsWith(QStringLiteral("profileeditor-"))
                    && (type.contains("TextField") || type.contains("ComboBox") || type.contains("SpinBox"))) {
                    QAccessibleInterface *a11y = QAccessible::queryAccessibleInterface(item);
                    if (!a11y || (a11y->text(QAccessible::Name).isEmpty() && a11y->text(QAccessible::Description).isEmpty()))
                        unnamed << item->objectName();
                }
                for (QQuickItem *child : item->childItems()) visit(child);
            };
            visit(qobject_cast<QQuickWindow *>(editor)->contentItem());
            QVERIFY2(unnamed.isEmpty(), qPrintable("fields without an accessible name: " + unnamed.join(", ")));
        }
    }

    void helperRequestsReachLinuxThroughTheShell() {
        ManualClock clock;
        FakeSpawner spawner;
        HelperHost host(spawner, Build, limits(), clock);
        host.start();
        QTRY_COMPARE(host.status(), HelperHostStatus::Ready);
        RecordingPlatform platform;
        ShellController controller(host, platform);
        FakeHelper &helper = *spawner.started[0];
        emitEvent(helper, "shell", "openURL", {{"url", "https://device.sso.eu-west-1.amazonaws.com/?user_code=ABCD"}});
        emitEvent(helper, "shell", "launchApplication",
                  {{"kind", "vsCode"}, {"path", "/usr/bin/code"}, {"arguments", QStringLiteral("--folder-uri%1vscode-remote://ssh-remote+ws/home").arg(QChar(0x1F))}});
        emitEvent(helper, "shell", "launchApplication", {{"kind", "dcvViewer"}, {"file", "/run/user/1000/ws.dcv"}});
        emitEvent(helper, "shell", "launchApplication",
                  {{"kind", "browser"}, {"path", "/opt/google/chrome/chrome"}, {"arguments", QStringLiteral("--user-data-dir=/s/p%1--proxy-pac-url=data:x").arg(QChar(0x1F))}});
        emitEvent(helper, "shell", "setClipboard", {{"text", "password"}});
        emitEvent(helper, "shell", "notify", {{"title", "Connected"}, {"body", "Workstation"}});
        emitEvent(helper, "shell", "reveal", {{"path", "/home/m/.config/ssm-connect/proxy.pac"}});
        emitEvent(helper, "desktop", "state", {{"state", "Connected"}});
        QTRY_COMPARE(platform.calls.size(), qsizetype(7));
        QCOMPARE(platform.calls, QStringList({"open https://device.sso.eu-west-1.amazonaws.com/?user_code=ABCD",
                                              "start code --folder-uri vscode-remote://ssh-remote+ws/home",
                                              "start dcvviewer /run/user/1000/ws.dcv", "start chrome --user-data-dir=/s/p --proxy-pac-url=data:x",
                                              "clipboard password", "notify Connected", "reveal /home/m/.config/ssm-connect/proxy.pac"}));
        QTRY_COMPARE(controller.states().value("desktop").toString(), QStringLiteral("Connected"));
    }

    void clipboardFollowsSavedSettings() {
        ManualClock clock;
        FakeSpawner spawner;
        int seconds = 0;
        spawner.configure = [&seconds](FakeHelper &helper) {
            helper.onCommand = [&seconds](const QString &name) {
                if (name == "listProfiles") {
                    return completed({{"profiles", "[]"},
                                      {"settings", QStringLiteral(R"({"clipboardAutoClearSeconds":"%1"})").arg(seconds)}});
                }
                return completed();
            };
        };
        HelperHost host(spawner, Build, limits(), clock);
        LinuxShellPlatform platform([](const QString &, const QString &) {}, [](const QString &, const QString &) {});
        ShellController controller(host, platform);
        host.start();
        QTRY_COMPARE(controller.settings().value("clipboardAutoClearSeconds").toString(), QStringLiteral("0"));
        FakeHelper &helper = *spawner.started[0];
        QClipboard *clipboard = QApplication::clipboard();
        emitEvent(helper, "shell", "setClipboard", {{"text", "keeps its value"}});
        QTRY_COMPARE(clipboard->text(), QStringLiteral("keeps its value"));
        QTest::qWait(1100);
        QCOMPARE(clipboard->text(), QStringLiteral("keeps its value"));

        seconds = 1;
        controller.reloadProfiles();
        QTRY_COMPARE(controller.settings().value("clipboardAutoClearSeconds").toString(), QStringLiteral("1"));
        emitEvent(helper, "shell", "setClipboard", {{"text", "clears after a second"}});
        QTRY_COMPARE(clipboard->text(), QStringLiteral("clears after a second"));
        QTRY_VERIFY(clipboard->text().isEmpty());

        emitEvent(helper, "shell", "setClipboard", {{"text", "will be replaced"}});
        QTRY_COMPARE(clipboard->text(), QStringLiteral("will be replaced"));
        clipboard->setText(QStringLiteral("other content"));
        QTest::qWait(1100);
        QCOMPARE(clipboard->text(), QStringLiteral("other content"));
        clipboard->clear();
    }

    // The sign-in page and documentation are https; Open <forward> opens the forward's local page
    // over http on the loopback address. Nothing else is opened.
    void theShellOpensHttpsAndLocalForwardPagesOnly() {
        QVERIFY(LinuxShellPlatform::opens("https://device.sso.eu-west-1.amazonaws.com/?user_code=ABCD"));
        QVERIFY(LinuxShellPlatform::opens("http://127.0.0.1:4466/"));
        QVERIFY(LinuxShellPlatform::opens("http://localhost:8080/dashboard"));
        QVERIFY(LinuxShellPlatform::opens("http://[::1]:4466/"));
        QVERIFY(!LinuxShellPlatform::opens("http://example.com/"));
        QVERIFY(!LinuxShellPlatform::opens("http://127.0.0.1.example.com/"));
        QVERIFY(!LinuxShellPlatform::opens("file:///etc/passwd"));
        QVERIFY(!LinuxShellPlatform::opens("javascript:alert(1)"));
    }

    // The helper sends its details only after a first command, so the shell asks for its profiles
    // whenever a helper becomes ready; until the details arrive, only the controls the shell serves
    // itself are offered, and a replacement helper starts from no details.
    void aReadyHelperIsAskedForItsDetailsAndNothingNeedingItIsOfferedBefore() {
        ManualClock clock;
        FakeSpawner spawner;
        spawner.configure = [](FakeHelper &helper) { helper.onCommand = [](const QString &name) { return respond(name); }; };
        HelperHost host(spawner, Build, limits(), clock);
        RecordingPlatform platform;
        ShellController controller(host, platform);
        const QString web = QStringLiteral("menucontent-button-webforwards-state-on-webforwards-state-starting-tur");
        QVERIFY(!controller.isOffered(web));
        QVERIFY(!controller.isOffered("menucontent-button-machine-actiontitle"));
        QVERIFY(controller.isOffered("menu-settings") && controller.isOffered("menucontent-button-quit"));
        host.start();
        QTRY_COMPARE(host.status(), HelperHostStatus::Ready);
        QTRY_VERIFY(spawner.started[0]->commands().contains("listProfiles"));
        emitEvent(*spawner.started[0], "details", "details", {{"profiles", "1"}, {"desktop.state", "disconnected"}, {"web.enabled", "false"}, {"web.state", "Off"}});
        QTRY_VERIFY(controller.isOffered("menucontent-button-machine-actiontitle"));
        QVERIFY(!controller.isOffered(web));
        spawner.started[0]->exit();
        QTRY_VERIFY(spawner.started.size() == 2 && host.status() == HelperHostStatus::Ready);
        QVERIFY(!controller.isOffered("menucontent-button-machine-actiontitle"));
        QTRY_VERIFY(spawner.started[1]->commands().contains("listProfiles"));
    }

    // Reload / Review Changes, as on macOS: outside changes to an attached file are shown with a
    // preview and Keep Pending, and the profiles reload so Apply External Changes reads them as pending.
    void reviewingOutsideChangesShowsThemAndReloadsTheProfiles() {
        ManualClock clock;
        FakeSpawner spawner;
        spawner.configure = [](FakeHelper &helper) { helper.onCommand = [](const QString &name) { return respond(name); }; };
        HelperHost host(spawner, Build, limits(), clock);
        host.start();
        QTRY_COMPARE(host.status(), HelperHostStatus::Ready);
        RecordingPlatform platform;
        ShellController controller(host, platform);
        emitEvent(*spawner.started[0], "details", "details", {{"profiles", "1"}, {"desktop.state", "disconnected"}});
        QTRY_VERIFY(!controller.details().isEmpty());
        QTRY_VERIFY(spawner.started[0]->commands().contains("listProfiles"));
        const qsizetype listed = spawner.started[0]->commands().count("listProfiles");
        controller.trigger("settings-button-reload-review-changes", {{"id", "55555555-5555-4555-8555-555555555555"}}, {{"selected.attached", "true"}});
        QTRY_VERIFY(spawner.started[0]->commands().count("listProfiles") > listed);
        const QStringList shown = platform.calls.filter(QStringLiteral("choose Review external profile changes"));
        QCOMPARE(shown.size(), qsizetype(1));
        QVERIFY(shown[0].contains(QStringLiteral("Account: 111122223333, role: Admin")));
        QVERIFY(shown[0].contains(QStringLiteral("target: Name=ws")));
        QVERIFY(shown[0].endsWith(QStringLiteral("[Keep Pending]")));
    }

    void aStoppedHelperClearsTheWorkflowStatesTheShellShows() {
        ManualClock clock;
        FakeSpawner spawner;
        HelperHost host(spawner, Build, limits(), clock);
        host.start();
        QTRY_COMPARE(host.status(), HelperHostStatus::Ready);
        RecordingPlatform platform;
        ShellController controller(host, platform);
        QSignalSpy changed(&controller, &ShellController::stateChanged);
        emitEvent(*spawner.started[0], "desktop", "state", {{"state", "tunneling"}});
        QTRY_COMPARE(controller.states().value("desktop").toString(), QStringLiteral("tunneling"));
        const int before = changed.count();
        spawner.started[0]->exit();
        QTRY_VERIFY(spawner.started.size() == 2 && host.status() == HelperHostStatus::Ready);
        // The replacement helper holds no connection, so nothing the old one reported is shown.
        QVERIFY(controller.states().isEmpty());
        QVERIFY(changed.count() > before);
    }

    void signInRequiredNotifiesOnceAndNamesTheMenuItem() {
        ManualClock clock;
        FakeSpawner spawner;
        HelperHost host(spawner, Build, limits(), clock);
        host.start();
        QTRY_COMPARE(host.status(), HelperHostStatus::Ready);
        RecordingPlatform platform;
        ShellController controller(host, platform);
        FakeHelper &helper = *spawner.started[0];
        emitEvent(helper, "authorization", "state", {{"state", "refreshing"}});
        emitEvent(helper, "authorization", "state", {{"state", "signInRequired"}});
        emitEvent(helper, "authorization", "state", {{"state", "signInRequired"}});
        QTRY_COMPARE(controller.states().value("authorization").toString(), QStringLiteral("signInRequired"));
        emitEvent(helper, "authorization", "state", {{"state", "ready"}});
        QTRY_COMPARE(controller.states().value("authorization").toString(), QStringLiteral("ready"));
        QCOMPARE(platform.calls.filter(QStringLiteral("notify")), QStringList({QStringLiteral("notify Sign in required")}));
        QVERIFY(platform.lastBody.contains(QStringLiteral("Sign In with SSO")));
    }

    void aDisconnectDuringConnectCancelsTheConnect() {
        // The helper refuses a second desktop command while Connect runs, so Disconnect then cancels
        // the Connect, as Disconnect while connecting does on macOS; the helper's cancel ends what
        // the Connect started.
        ManualClock clock;
        FakeSpawner spawner;
        spawner.configure = [](FakeHelper &helper) {
            helper.onCommand = [](const QString &name) -> std::optional<QJsonObject> {
                if (name == "connect") return std::nullopt;
                return respond(name);
            };
        };
        HelperHost host(spawner, Build, limits(), clock);
        host.start();
        QTRY_COMPARE(host.status(), HelperHostStatus::Ready);
        RecordingPlatform platform;
        ShellController controller(host, platform);
        const auto action = [](const QString &command) {
            for (const ShellAction &candidate : ShellController::menuActions())
                if (candidate.command == command) return candidate;
            return ShellAction{};
        };
        HelperCommand *connecting = controller.run(action("connect"));
        QTRY_VERIFY(spawner.started[0]->commands().contains("connect"));
        controller.run(action("disconnect"));
        QTRY_VERIFY(connecting->isFinished());
        QCOMPARE(connecting->result().outcome, HelperOutcome::Cancelled);
        QString connectID;
        QStringList cancelled;
        for (const auto &frame : spawner.started[0]->receivedFrames) {
            if (frame.value("type") == "command" && frame.value("name") == "connect") connectID = frame.value("id").toString();
            if (frame.value("type") == "cancel") cancelled << frame.value("id").toString();
        }
        QCOMPARE(cancelled, QStringList({connectID}));
        QVERIFY(!spawner.started[0]->commands().contains("disconnect"));
        QVERIFY2(platform.calls.filter(QStringLiteral("error")).isEmpty(), qPrintable(platform.calls.join("; ")));

        // With no Connect running, Disconnect is the helper's disconnect command.
        controller.run(action("disconnect"));
        QTRY_VERIFY(spawner.started[0]->commands().contains("disconnect"));
    }

    void savingAnAttachedFileAsksForConsentAndOffersTheFilesVersionOnAConflict() {
        ManualClock clock;
        FakeSpawner spawner;
        int saves = 0;
        spawner.configure = [&saves](FakeHelper &helper) {
            helper.onCommand = [&saves](const QString &name) -> std::optional<QJsonObject> {
                auto failed = [](const QString &code) {
                    return QJsonObject{{"type", "result"}, {"outcome", "failed"}, {"error", QJsonObject{{"code", code}, {"message", code}}}};
                };
                if (name == "saveProfile") {
                    ++saves;
                    if (saves == 1) return failed("formattingConsentRequired");
                    if (saves == 2) return completed();
                    return failed("fileConflict");
                }
                if (name == "listProfiles") return completed({{"profiles", "[]"}, {"active", ""}});
                return completed();
            };
        };
        HelperHost host(spawner, Build, limits(), clock);
        host.start();
        QTRY_COMPARE(host.status(), HelperHostStatus::Ready);
        RecordingPlatform platform;
        platform.confirmAnswer = true;
        ShellController controller(host, platform);
        const QVariantMap profile{{"id", "55555555-5555-4555-8555-555555555555"}, {"name", "Workstation"}};
        controller.saveProfile(profile);
        QTRY_COMPARE(saves, 2);
        controller.saveProfile(profile);
        QTRY_VERIFY(spawner.started[0]->commands().contains("applyFileChanges"));
        QStringList sent;
        QStringList accepted;
        QString appliedID;
        for (const auto &frame : spawner.started[0]->receivedFrames) {
            if (frame.value("type") != "command") continue;
            const QString name = frame.value("name").toString();
            if (name == "listProfiles") continue;
            sent << name;
            if (name == "saveProfile") accepted << frame.value("arguments").toObject().value("acceptFormatting").toString();
            if (name == "applyFileChanges") appliedID = frame.value("arguments").toObject().value("id").toString();
        }
        QCOMPARE(sent, QStringList({"saveProfile", "saveProfile", "saveProfile", "applyFileChanges"}));
        QCOMPARE(accepted, QStringList({"", "true", ""}));
        QCOMPARE(appliedID, QStringLiteral("55555555-5555-4555-8555-555555555555"));
        QCOMPARE(platform.calls.filter(QStringLiteral("confirm")).size(), qsizetype(2));
        for (const QString &call : platform.calls) QVERIFY2(!call.startsWith("error"), qPrintable(call));
    }

    void aResumeFromSleepSendsOneSystemWake() {
        // The package build runs these tests in containers, which have no session bus to host a fake logind.
        if (!QDBusConnection::sessionBus().isConnected()) QSKIP("needs a session bus for the fake logind");
        ManualClock clock;
        FakeSpawner spawner;
        spawner.configure = [](FakeHelper &helper) { helper.onCommand = [](const QString &name) { return respond(name); }; };
        HelperHost host(spawner, Build, limits(), clock);
        host.start();
        QTRY_COMPARE(host.status(), HelperHostStatus::Ready);
        RecordingPlatform platform;
        ShellController controller(host, platform);
        // A fake logind on the session bus, under its own name.
        const QString service = QStringLiteral("pro.vhco.SSMConnect.FakeLogin%1").arg(QCoreApplication::applicationPid());
        QDBusConnection logind = QDBusConnection::connectToBus(QDBusConnection::SessionBus, QStringLiteral("fake-logind"));
        QVERIFY(logind.isConnected());
        QVERIFY(logind.registerService(service));
        SleepWatcher watcher(QDBusConnection::sessionBus(), service);
        connect(&watcher, &SleepWatcher::resumed, &controller, &ShellController::systemResumed);
        auto prepareForSleep = [&](bool starting) {
            QDBusMessage signal = QDBusMessage::createSignal(QStringLiteral("/org/freedesktop/login1"),
                                                             QStringLiteral("org.freedesktop.login1.Manager"), QStringLiteral("PrepareForSleep"));
            signal << starting;
            return logind.send(signal);
        };
        auto wakes = [&] { return spawner.started[0]->commands().count(QStringLiteral("systemWake")); };
        QVERIFY(prepareForSleep(true));
        QTest::qWait(300);
        QCOMPARE(wakes(), 0); // going to sleep sends nothing
        QVERIFY(prepareForSleep(false));
        QTRY_COMPARE(wakes(), 1);
        QTest::qWait(300);
        QCOMPARE(wakes(), 1);
        QVERIFY(platform.calls.filter(QStringLiteral("error")).isEmpty());
        logind.unregisterService(service);
        QDBusConnection::disconnectFromBus(QStringLiteral("fake-logind"));
    }

    void aLaunchReachesTheHelperOnceItIsReady() {
        ManualClock clock;
        FakeSpawner spawner;
        spawner.configure = [](FakeHelper &helper) { helper.onCommand = [](const QString &name) { return respond(name); }; };
        HelperHost host(spawner, Build, limits(), clock);
        RecordingPlatform platform;
        ShellController controller(host, platform);
        // The shell reports its launch before the helper has started, as main does.
        controller.launched(true);
        host.start();
        QTRY_COMPARE(host.status(), HelperHostStatus::Ready);
        auto launches = [&] {
            QStringList values;
            for (const auto &frame : spawner.started[0]->receivedFrames)
                if (frame.value("type") == "command" && frame.value("name") == "appLaunch")
                    values << frame.value("arguments").toObject().value("explicit").toString();
            return values;
        };
        QTRY_COMPARE(launches(), QStringList{"true"});
        QTest::qWait(300);
        QCOMPARE(launches(), QStringList{"true"});
        // A second launch activating this shell is explicit, as macOS's reopen is.
        controller.launched(true);
        QTRY_COMPARE(launches(), (QStringList{"true", "true"}));
        QVERIFY(platform.calls.filter(QStringLiteral("error")).isEmpty());
    }

    void aSignInLaunchIsNotExplicit() {
        QVERIFY(StartupRegistration::isSignInLaunch({"/usr/bin/ssm-connect", "--login"}));
        QVERIFY(!StartupRegistration::isSignInLaunch({"/usr/bin/ssm-connect"}));
        ManualClock clock;
        FakeSpawner spawner;
        spawner.configure = [](FakeHelper &helper) { helper.onCommand = [](const QString &name) { return respond(name); }; };
        HelperHost host(spawner, Build, limits(), clock);
        RecordingPlatform platform;
        ShellController controller(host, platform);
        controller.launched(!StartupRegistration::isSignInLaunch({"/usr/bin/ssm-connect", "--login"}));
        host.start();
        QTRY_VERIFY(!spawner.started.empty() && spawner.started[0]->commands().contains("appLaunch"));
        for (const auto &frame : spawner.started[0]->receivedFrames)
            if (frame.value("name") == "appLaunch") QCOMPARE(frame.value("arguments").toObject().value("explicit").toString(), QStringLiteral("false"));
    }

    void startingAtSignInIsAnXdgAutostartEntry() {
        QTemporaryDir config;
        StartupRegistration startup(config.path());
        QVERIFY(!startup.isEnabled());
        startup.setEnabled(true, "/usr/bin/ssm-connect");
        QVERIFY(startup.isEnabled());
        QFile entry(config.path() + "/autostart/ssm-connect.desktop");
        QVERIFY(entry.open(QIODevice::ReadOnly));
        const QString text = QString::fromUtf8(entry.readAll());
        QVERIFY(text.contains("Type=Application"));
        // A sign-in start says so, so it does not restore editor access as an explicit launch does.
        QVERIFY(text.contains("Exec=/usr/bin/ssm-connect --login\n"));
        startup.setEnabled(false, {});
        QVERIFY(!startup.isEnabled());
    }

    void anEarlierAutostartEntryGainsTheSignInArgument() {
        QTemporaryDir config;
        StartupRegistration startup(config.path());
        startup.refresh();
        QVERIFY(!startup.isEnabled()); // never turns sign-in start on
        QDir().mkpath(config.path() + "/autostart");
        QFile entry(config.path() + "/autostart/ssm-connect.desktop");
        QVERIFY(entry.open(QIODevice::WriteOnly));
        // Another path, and a start the desktop's settings turned off.
        entry.write("[Desktop Entry]\nType=Application\nName=SSM Connect\nExec=/opt/ssm-connect/bin/ssm-connect\nIcon=ssm-connect\n"
                    "X-GNOME-Autostart-enabled=false\nNoDisplay=false\n");
        entry.close();
        startup.refresh();
        startup.refresh();
        QVERIFY(entry.open(QIODevice::ReadOnly));
        QCOMPARE(QString::fromUtf8(entry.readAll()),
                 QStringLiteral("[Desktop Entry]\nType=Application\nName=SSM Connect\nExec=/opt/ssm-connect/bin/ssm-connect --login\n"
                                "Icon=ssm-connect\nX-GNOME-Autostart-enabled=false\nNoDisplay=false\n"));
    }
};

int main(int argc, char **argv) {
    qputenv("QT_QPA_PLATFORM", "offscreen");
    QApplication app(argc, argv);
    ShellTest test;
    return QTest::qExec(&test, argc, argv);
}

#include "shell_test.moc"
