// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#include "remoteservice.h"

#include <QCoreApplication>
#include <QDBusConnection>
#include <QProcess>
#include <QTimer>

using namespace Qt::StringLiterals;

RemoteService::RemoteService(QObject *parent)
    : QObject(parent)
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    // A second copy doesn't take the name, so it always means the first one
    if (bus.registerService(u"io.github.plankstream.PlankStream"_s)) {
        bus.registerObject(u"/PlankStream"_s, this, QDBusConnection::ExportAllSlots);
    }
}

void RemoteService::Quit()
{
    // After answering the call
    QTimer::singleShot(0, qApp, &QCoreApplication::quit);
}

void RemoteService::Restart()
{
    // The new one waits until this one has gone, as only one can hold the desktop's media controls
    const QString script = u"while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; exec \"$0\""_s;
    if (QProcess::startDetached(u"/bin/sh"_s, {u"-c"_s, script, QCoreApplication::applicationFilePath(), QString::number(QCoreApplication::applicationPid())})) {
        QTimer::singleShot(0, qApp, &QCoreApplication::quit);
    }
}
