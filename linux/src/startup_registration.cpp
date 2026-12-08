// Copyright (c) 2026 VH & Co BV. Licensed under the Apache License 2.0. See LICENSE for details.
#include "startup_registration.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QStandardPaths>

namespace ssmconnect {

StartupRegistration::StartupRegistration(QString configHome, QObject *parent)
    : QObject(parent),
      configHome_(configHome.isEmpty() ? QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) : std::move(configHome)) {}

QString StartupRegistration::entry() const { return QDir(configHome_).filePath(QStringLiteral("autostart/ssm-connect.desktop")); }

bool StartupRegistration::isEnabled() const { return QFile::exists(entry()); }

bool StartupRegistration::isSignInLaunch(const QStringList &arguments) {
    return arguments.contains(QLatin1String(SignInArgument));
}

QByteArray StartupRegistration::contents(const QString &executable) {
    return QStringLiteral("[Desktop Entry]\nType=Application\nName=SSM Connect\nExec=%1 %2\nIcon=ssm-connect\n"
                          "X-GNOME-Autostart-enabled=true\nNoDisplay=false\n")
        .arg(executable, QLatin1String(SignInArgument))
        .toUtf8();
}

void StartupRegistration::setEnabled(bool enabled, const QString &executable) {
    if (enabled) {
        QDir().mkpath(QFileInfo(entry()).path());
        QFile file(entry());
        if (file.open(QIODevice::WriteOnly | QIODevice::Truncate)) file.write(contents(executable));
    } else {
        QFile::remove(entry());
    }
    emit enabledChanged();
}

void StartupRegistration::refresh() {
    // Only the Exec line gains the argument: the stored path stays, so another copy does not take
    // the entry over, and the desktop's own keys, such as a disabled start, are kept.
    QFile file(entry());
    if (!file.open(QIODevice::ReadOnly)) return;
    QStringList lines = QString::fromUtf8(file.readAll()).split(QLatin1Char('\n'));
    file.close();
    bool changed = false;
    for (QString &line : lines) {
        if (!line.startsWith(QLatin1String("Exec="))) continue;
        if (isSignInLaunch(line.mid(5).split(QLatin1Char(' '), Qt::SkipEmptyParts))) return;
        line = line.trimmed() + QLatin1Char(' ') + QLatin1String(SignInArgument);
        changed = true;
    }
    if (!changed || !file.open(QIODevice::WriteOnly | QIODevice::Truncate)) return;
    file.write(lines.join(QLatin1Char('\n')).toUtf8());
}

} // namespace ssmconnect
