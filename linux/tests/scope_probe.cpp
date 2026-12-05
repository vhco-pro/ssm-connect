// A small process for the native containment tests, run outside the test binary:
//   scope_probe ensure-scope         prints the unit it runs in after ensureOwnScope()
//   scope_probe shell <helper>       acts as a shell: starts <helper> bound to its own scope,
//                                    prints the shell PID, then the unit, helper and transport PIDs
#include "systemd_containment.h"
#include <QCoreApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QTextStream>
#include <unistd.h>

int main(int argc, char **argv) {
    QCoreApplication app(argc, argv);
    const QStringList arguments = app.arguments();
    QTextStream out(stdout);
    if (arguments.value(1) == "ensure-scope") {
        const QString scope = ssmconnect::ensureOwnScope();
        out << scope << ' ' << ssmconnect::currentUnit() << Qt::endl;
        return scope.isEmpty() ? 1 : 0;
    }
    if (arguments.value(1) == "shell") {
        out << getpid() << Qt::endl;
        const QString scope = ssmconnect::ensureOwnScope();
        if (scope.isEmpty()) return 1;
        auto *spawner = new ssmconnect::SystemdHelperSpawner(arguments.value(2), scope, {"--spawn-child"}, "test-build", &app);
        auto *connection = spawner->start();
        if (!connection) return 1;
        QObject::connect(connection, &ssmconnect::HelperConnection::received, &app, [&](const QByteArray &line) {
            const QJsonObject frame = QJsonDocument::fromJson(line).object();
            if (frame.value("name") == "child") {
                const QJsonObject fields = frame.value("fields").toObject();
                out << spawner->unitFor(connection) << ' ' << fields.value("helper").toString()
                    << ' ' << fields.value("pid").toString() << Qt::endl;
            }
        });
        return app.exec();
    }
    return 2;
}
