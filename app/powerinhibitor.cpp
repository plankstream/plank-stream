// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#include "powerinhibitor.h"

#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>

using namespace Qt::StringLiterals;

PowerInhibitor::PowerInhibitor(QObject *parent)
    : QObject(parent)
    , m_screen{u"org.freedesktop.ScreenSaver"_s, u"/ScreenSaver"_s, u"org.freedesktop.ScreenSaver"_s}
    , m_sleep{u"org.freedesktop.PowerManagement"_s, u"/org/freedesktop/PowerManagement/Inhibit"_s, u"org.freedesktop.PowerManagement.Inhibit"_s}
{
}

PowerInhibitor::~PowerInhibitor()
{
    m_screen.wanted = false;
    m_sleep.wanted = false;
    release(m_screen);
    release(m_sleep);
}

bool PowerInhibitor::keepScreenOn() const
{
    return m_screen.wanted;
}

void PowerInhibitor::setKeepScreenOn(bool keep)
{
    if (m_screen.wanted == keep) {
        return;
    }
    m_screen.wanted = keep;
    update(m_screen);
    Q_EMIT keepScreenOnChanged();
}

bool PowerInhibitor::keepAwake() const
{
    return m_sleep.wanted;
}

void PowerInhibitor::setKeepAwake(bool keep)
{
    if (m_sleep.wanted == keep) {
        return;
    }
    m_sleep.wanted = keep;
    update(m_sleep);
    Q_EMIT keepAwakeChanged();
}

void PowerInhibitor::update(Inhibition &inhibition)
{
    if (!inhibition.wanted) {
        release(inhibition);
        return;
    }
    // Asked already, or an answer is on its way (the reply checks again what's wanted)
    if (inhibition.cookie != 0 || inhibition.pending) {
        return;
    }

    auto message = QDBusMessage::createMethodCall(inhibition.service, inhibition.path, inhibition.interface, u"Inhibit"_s);
    const QString name = QCoreApplication::applicationName();
    message << name << (m_reason.isEmpty() ? name : m_reason);
    inhibition.pending = true;

    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(message), this);
    Inhibition *target = &inhibition;
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, target](QDBusPendingCallWatcher *call) {
        call->deleteLater();
        target->pending = false;
        const QDBusPendingReply<uint> reply = *call;
        if (reply.isError()) {
            qWarning() << "Couldn't keep the screen on:" << reply.error().message();
            return;
        }
        target->cookie = reply.value();
        // Let go at once if it stopped being wanted while waiting
        if (!target->wanted) {
            release(*target);
        }
    });
}

void PowerInhibitor::release(Inhibition &inhibition)
{
    if (inhibition.cookie == 0) {
        return;
    }
    auto message = QDBusMessage::createMethodCall(inhibition.service, inhibition.path, inhibition.interface, u"UnInhibit"_s);
    message << inhibition.cookie;
    QDBusConnection::sessionBus().asyncCall(message);
    inhibition.cookie = 0;
}
