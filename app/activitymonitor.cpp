// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#include "activitymonitor.h"

#include <QGuiApplication>
#include <QKeyEvent>
#include <QWindow>

ActivityMonitor::ActivityMonitor(QObject *parent)
    : QObject(parent)
{
    qGuiApp->installEventFilter(this);
}

bool ActivityMonitor::asleep() const
{
    return m_asleep;
}

void ActivityMonitor::setAsleep(bool asleep)
{
    if (m_asleep == asleep) {
        return;
    }
    m_asleep = asleep;
    Q_EMIT asleepChanged();
}

bool ActivityMonitor::eventFilter(QObject *watched, QEvent *event)
{
    // Events reach the window first, then each item; only the window's copy counts
    if (!qobject_cast<QWindow *>(watched)) {
        return QObject::eventFilter(watched, event);
    }

    switch (event->type()) {
    case QEvent::KeyRelease:
        if (m_wakingKey != 0 && static_cast<QKeyEvent *>(event)->key() == m_wakingKey) {
            if (!static_cast<QKeyEvent *>(event)->isAutoRepeat()) {
                m_wakingKey = 0;
            }
            return true;
        }
        break;
    case QEvent::KeyPress:
    case QEvent::MouseButtonPress:
    case QEvent::MouseMove:
    case QEvent::Wheel:
    case QEvent::TouchBegin:
        if (m_asleep) {
            if (event->type() == QEvent::KeyPress) {
                m_wakingKey = static_cast<QKeyEvent *>(event)->key();
            }
            setAsleep(false);
            Q_EMIT activity();
            // A mouse move just wakes it; keys, clicks and touches would act on the page too
            return event->type() != QEvent::MouseMove;
        }
        if (m_wakingKey != 0 && event->type() == QEvent::KeyPress && static_cast<QKeyEvent *>(event)->isAutoRepeat()) {
            return true;
        }
        Q_EMIT activity();
        break;
    default:
        break;
    }
    return QObject::eventFilter(watched, event);
}
