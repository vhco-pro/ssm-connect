// Copyright (c) 2026 VH & Co BV. Licensed under the Apache License 2.0. See LICENSE for details.
#pragma once

#include <QObject>
#include <QString>
#include <QStringList>

namespace ssmconnect {

/// Starting the shell at sign-in, through an XDG autostart entry in the user's config folder:
/// per user, no elevation, and removed with the file.
class StartupRegistration : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool enabled READ isEnabled NOTIFY enabledChanged)
public:
    /// `configHome` defaults to `$XDG_CONFIG_HOME`, or `~/.config`.
    explicit StartupRegistration(QString configHome = {}, QObject *parent = nullptr);
    bool isEnabled() const;
    Q_INVOKABLE void setEnabled(bool enabled, const QString &executable);
    /// Adds the sign-in argument to an entry an earlier build wrote without it. A start at sign-in
    /// that is off stays off, and nothing else in the entry changes.
    void refresh();
    /// The argument the autostart entry passes, so a start at sign-in is not taken for the user
    /// opening SSM Connect: only an explicit launch restores remembered editor access.
    static constexpr const char *SignInArgument = "--login";
    static bool isSignInLaunch(const QStringList &arguments);

signals:
    void enabledChanged();

private:
    QString entry() const;
    static QByteArray contents(const QString &executable);
    QString configHome_;
};

} // namespace ssmconnect
