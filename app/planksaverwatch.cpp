// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#include "planksaverwatch.h"

#include <QDBusConnection>
#include <QDBusConnectionInterface>

using namespace Qt::StringLiterals;

namespace
{
// The name PlankSaver's background part takes on the session bus
const QString Service = u"io.github.plankstream.PlankSaver"_s;
}

PlankSaverWatch::PlankSaverWatch(QObject *parent)
    : QObject(parent)
    , m_watcher(Service, QDBusConnection::sessionBus(), QDBusServiceWatcher::WatchForRegistration | QDBusServiceWatcher::WatchForUnregistration)
{
    connect(&m_watcher, &QDBusServiceWatcher::serviceRegistered, this, [this] {
        setRunning(true);
    });
    connect(&m_watcher, &QDBusServiceWatcher::serviceUnregistered, this, [this] {
        setRunning(false);
    });
    if (auto *bus = QDBusConnection::sessionBus().interface()) {
        m_running = bus->isServiceRegistered(Service);
    }
}

bool PlankSaverWatch::running() const
{
    return m_running;
}

void PlankSaverWatch::setRunning(bool running)
{
    if (m_running != running) {
        m_running = running;
        Q_EMIT runningChanged();
    }
}
