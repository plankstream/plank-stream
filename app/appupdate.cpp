// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#include "appupdate.h"

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QProcess>

#include <sys/stat.h>

using namespace Qt::StringLiterals;

namespace
{
bool s_restarted = false;

// zypper, and PackageKit through it, hold this while they install
bool packagesBeingInstalled()
{
    QFile lock(u"/run/zypp.pid"_s);
    if (!lock.open(QIODevice::ReadOnly)) {
        return false;
    }
    const QByteArray pid = lock.readAll().trimmed();
    return !pid.isEmpty() && QFileInfo::exists(u"/proc/"_s + QString::fromLatin1(pid));
}
}

AppUpdate::AppUpdate(QObject *parent)
    : QObject(parent)
    , m_path(QCoreApplication::applicationFilePath())
{
    m_identity = identity();

    // A package replaces the program by putting a new file in its place, so its folder is watched; an
    // update changes many files at once, so it's looked at once things have been quiet for a moment
    m_settle.setSingleShot(true);
    m_settle.setInterval(5000);
    connect(&m_settle, &QTimer::timeout, this, &AppUpdate::check);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this] {
        m_settle.start();
    });
    // Not for a build being worked on, which changes all the time
    if (!m_identity.isEmpty() && !m_path.startsWith(QDir::homePath())) {
        m_watcher.addPath(QFileInfo(m_path).absolutePath());
    }
}

void AppUpdate::setRestarted(bool restarted)
{
    s_restarted = restarted;
}

bool AppUpdate::updated() const
{
    return m_updated;
}

bool AppUpdate::restarted() const
{
    return s_restarted;
}

QString AppUpdate::identity() const
{
    struct stat info;
    if (stat(QFile::encodeName(m_path).constData(), &info) != 0) {
        return {};
    }
    return QString::number(info.st_ino) + u':' + QString::number(info.st_mtim.tv_sec) + u':' + QString::number(info.st_size);
}

void AppUpdate::check()
{
    if (m_updated) {
        return;
    }
    const QString now = identity();
    if (now == m_identity) {
        return;
    }
    // Gone for a moment, or the rest of the update still going in: looked at again shortly
    if (now.isEmpty() || packagesBeingInstalled()) {
        m_settle.start();
        return;
    }
    m_updated = true;
    m_watcher.removePaths(m_watcher.directories());
    Q_EMIT updatedChanged();
}

void AppUpdate::restart()
{
    // The new version waits until this one has gone, as only one can hold the desktop's media controls
    const QString script = u"while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; exec \"$0\" --after-update"_s;
    if (QProcess::startDetached(u"/bin/sh"_s, {u"-c"_s, script, m_path, QString::number(QCoreApplication::applicationPid())})) {
        QCoreApplication::quit();
    }
}
