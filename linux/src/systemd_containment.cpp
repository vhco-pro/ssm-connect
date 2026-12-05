// Copyright (c) 2026 VH & Co BV. Licensed under the Apache License 2.0. See LICENSE for details.
#include "systemd_containment.h"

#include <QCoreApplication>
#include <QElapsedTimer>
#include <QFile>
#include <QProcess>
#include <QRegularExpression>
#include <QThread>
#include <QTimer>
#include <QUuid>

#include <cerrno>
#include <utility>
#include <sys/stat.h>
#include <unistd.h>

namespace ssmconnect {

namespace {

QString uuid() { return QUuid::createUuid().toString(QUuid::WithoutBraces); }

/// Runs a systemd tool to completion and returns its standard output, or nothing on failure.
QString run(const QString &program, const QStringList &arguments, int timeoutMs = 15000) {
    QProcess process;
    process.start(program, arguments);
    if (!process.waitForFinished(timeoutMs) || process.exitStatus() != QProcess::NormalExit || process.exitCode() != 0) return {};
    return QString::fromUtf8(process.readAllStandardOutput()).trimmed();
}

/// Stop the service and wait for systemd to confirm it is unloaded or inactive and dead.
/// A lost session bus, malformed reply or timed-out command leaves cleanup pending.
class UnitCleanup : public QObject {
public:
    UnitCleanup(QString unit, std::function<void()> done, QObject *parent)
        : QObject(parent), unit_(std::move(unit)), done_(std::move(done)) {
        deadline_.setSingleShot(true);
        retry_.setSingleShot(true);
        connect(&deadline_, &QTimer::timeout, &process_, &QProcess::kill);
        connect(&retry_, &QTimer::timeout, this, [this] { start(); });
        connect(&process_, &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) {
            finished(status == QProcess::NormalExit && code == 0);
        });
        connect(&process_, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
            if (error == QProcess::FailedToStart) finished(false);
        });
    }

    void start() {
        if (stopAccepted_) check();
        else run({"stop", "--no-block", unit_}, true);
    }

private:
    void run(const QStringList &arguments, bool stopping) {
        stopping_ = stopping;
        deadline_.start(5000);
        process_.start(QStringLiteral("systemctl"), QStringList{"--user"} + arguments);
    }

    void check() {
        run({"list-units", "--all", "--no-legend", "--plain", "--no-pager", "--full", unit_}, false);
    }

    bool unitIsEmpty(const QString &reply) const {
        if (reply.isEmpty()) return true;
        if (reply.contains('\n')) return false;
        const QStringList fields = reply.split(QRegularExpression(QStringLiteral("\\s+")), Qt::SkipEmptyParts);
        return fields.size() >= 4 && fields[0] == unit_ && fields[1] == "loaded"
            && fields[2] == "inactive" && fields[3] == "dead";
    }

    void finished(bool success) {
        deadline_.stop();
        const QString reply = QString::fromUtf8(process_.readAllStandardOutput()).trimmed();
        process_.readAllStandardError();
        if (stopping_) {
            stopAccepted_ = success;
            check();
            return;
        }
        if (success && unitIsEmpty(reply)) {
            deleteLater();
            done_();
            return;
        }
        retry_.start(250);
    }

    const QString unit_;
    std::function<void()> done_;
    QProcess process_;
    QTimer deadline_;
    QTimer retry_;
    bool stopping_ = false;
    bool stopAccepted_ = false;
};

/// A helper running under `setpriv ... systemd-run --pipe`: frames go to its standard input and come back,
/// one per line, from its standard output. It ends when systemd-run reports the service gone.
class PipeConnection : public HelperConnection {
public:
    explicit PipeConnection(QProcess *process) : process_(process) {
        process_->setParent(this);
        connect(process_, &QProcess::readyReadStandardOutput, this, [this] { drain(); });
        connect(process_, &QProcess::finished, this, [this] { end(); });
        connect(process_, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
            if (error == QProcess::FailedToStart) end();
        });
    }

    // QProcess holds what is written while the process is still starting and delivers it once it
    // runs; the host writes its hello straight after starting the helper.
    void send(const QByteArray &line) override {
        if (process_->state() != QProcess::NotRunning) process_->write(line + '\n');
    }

    bool launcherStopped() const { return process_->state() == QProcess::NotRunning; }
    void stopLauncher() { process_->kill(); }

    void end() {
        if (ended_) return;
        ended_ = true;
        drain();
        emit exited();
    }

private:
    void drain() {
        buffer_ += process_->readAllStandardOutput();
        qsizetype newline;
        while ((newline = buffer_.indexOf('\n')) >= 0) {
            const QByteArray line = buffer_.left(newline).trimmed();
            buffer_.remove(0, newline + 1);
            // The protocol's frame limit: a longer line is not a frame.
            if (!line.isEmpty() && line.size() <= 1024 * 1024) emit received(line);
        }
        if (buffer_.size() > 1024 * 1024) buffer_.clear();
    }

    QProcess *process_;
    QByteArray buffer_;
    bool ended_ = false;
};

} // namespace

QString currentUnit() {
    QFile cgroup(QStringLiteral("/proc/self/cgroup"));
    if (!cgroup.open(QIODevice::ReadOnly)) return {};
    // cgroup v2: a single "0::/user.slice/.../<unit>" line.
    return QString::fromUtf8(cgroup.readAll()).trimmed().section('/', -1);
}

QString ensureOwnScope() {
    static QString ownedScope;
    if (!ownedScope.isEmpty() && currentUnit() == ownedScope) return ownedScope;
    const QString scope = QStringLiteral("app-ssm-connect-%1.scope").arg(uuid());
    // Manager.StartTransientUnit(name, mode, properties a(sv), aux a(sa(sv))) with this process.
    const QString job = run(QStringLiteral("busctl"),
                            {"--user", "call", "org.freedesktop.systemd1", "/org/freedesktop/systemd1",
                             "org.freedesktop.systemd1.Manager", "StartTransientUnit", "ssa(sv)a(sa(sv))", scope, "fail",
                             "2", "PIDs", "au", "1", QString::number(getpid()), "Description", "s", "SSM Connect", "0"});
    if (job.isEmpty()) return {};
    // systemd moves the process when the job runs, which is immediate for a scope.
    QElapsedTimer waited;
    waited.start();
    while (currentUnit() != scope && waited.elapsed() < 5000) QThread::msleep(20);
    if (currentUnit() != scope) return {};
    ownedScope = scope;
    return ownedScope;
}

SystemdHelperSpawner::SystemdHelperSpawner(QString helperPath, QString shellScope, QStringList arguments, QString build, QObject *parent)
    : QObject(parent), helperPath_(std::move(helperPath)), shellScope_(std::move(shellScope)), arguments_(std::move(arguments)),
      buildMarker_("ssm-connect-build:" + build.toUtf8() + ';') {}

bool SystemdHelperSpawner::checkInstalledBuild() {
    struct stat info;
    if (::stat(QFile::encodeName(helperPath_).constData(), &info) == -1) {
        if (errno == ENOENT || errno == ENOTDIR) startFailure_ = HelperStartFailure::Removed;
        return false;
    }
    QFile file(helperPath_);
    if (!S_ISREG(info.st_mode) || !file.open(QIODevice::ReadOnly)) return false;
    QByteArray bytes;
    while (!file.atEnd()) {
        bytes += file.read(64 * 1024);
        if (file.error() != QFileDevice::NoError) return false;
        if (bytes.contains(buildMarker_)) return true;
        bytes = bytes.right(buildMarker_.size() - 1);
    }
    startFailure_ = HelperStartFailure::Updated;
    return false;
}

HelperConnection *SystemdHelperSpawner::start() {
    startFailure_ = HelperStartFailure::Unavailable;
    if (shellScope_.isEmpty()) shellScope_ = ensureOwnScope();
    if (shellScope_.isEmpty()) return nullptr;
    if (!checkInstalledBuild()) return nullptr;
    const QString unit = QStringLiteral("ssm-connect-helper-%1.service").arg(uuid());
    auto *process = new QProcess;
    // Diagnostics go to the shell's own standard error, never into the protocol stream.
    process->setProcessChannelMode(QProcess::ForwardedErrorChannel);
    // systemd-run stays in the shell's scope while it waits for the service. It must end with the
    // shell, or a killed shell's scope would never empty and a hung helper would outlive it, so it
    // runs under setpriv's parent-death signal (util-linux, on every supported distribution).
    QStringList arguments{"--pdeathsig", "KILL", "--", "systemd-run", "--user", "--pipe", "--quiet", "--collect", "--unit=" + unit,
                          "--description=SSM Connect helper",
                          "--property=BindsTo=" + shellScope_, "--property=After=" + shellScope_,
                          // A hung helper gets SIGTERM, then SIGKILL five seconds later.
                          "--property=TimeoutStopSec=5", "--property=KillMode=control-group", "--", helperPath_};
    arguments += arguments_;
    auto *connection = new PipeConnection(process);
    connection->setParent(this);
    units_.insert(connection, unit);
    process->start(QStringLiteral("setpriv"), arguments);
    return connection;
}

void SystemdHelperSpawner::terminateAndWaitEmpty(HelperConnection *connection, std::function<void()> done) {
    auto *cleanup = new UnitCleanup(units_.value(connection), [this, connection, done = std::move(done)] {
        units_.remove(connection);
        connection->deleteLater();
        done();
    }, this);
    auto *pipe = static_cast<PipeConnection *>(connection);
    if (pipe->launcherStopped()) {
        cleanup->start();
        return;
    }
    connect(pipe, &HelperConnection::exited, cleanup, [cleanup] {
        cleanup->start();
    }, Qt::SingleShotConnection);
    pipe->stopLauncher();
}

} // namespace ssmconnect
