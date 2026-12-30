// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#include "activitymonitor.h"

#include <QGuiApplication>
#include <QKeyEvent>
#include <QQuickItem>
#include <QQuickWindow>
#include <QWindow>

#include <memory>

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

// The keys the remote moves and chooses with
static bool isNavigationKey(int key)
{
    switch (key) {
    case Qt::Key_Up:
    case Qt::Key_Down:
    case Qt::Key_Left:
    case Qt::Key_Right:
    case Qt::Key_Return:
    case Qt::Key_Enter:
    case Qt::Key_Select:
        return true;
    default:
        return false;
    }
}

// Hands the key to the window here, to see whether anything used it. When nothing did and what has the
// focus is nothing the remote can work (no item, a hidden one, or only a container of others), the
// focus was lost, such as when the card that had it went away while another page was in front.
bool ActivityMonitor::deliverNavigationKey(QObject *window, QKeyEvent *event)
{
    auto *quick = qobject_cast<QQuickWindow *>(window);
    if (!quick || !isNavigationKey(event->key())) {
        return false;
    }
    std::unique_ptr<QKeyEvent> copy(event->clone());
    copy->setAccepted(false);
    m_delivering = true;
    QCoreApplication::sendEvent(quick, copy.get());
    m_delivering = false;
    if (!copy->isAccepted()) {
        QQuickItem *focus = quick->activeFocusItem();
        if (!focus || !focus->isVisible() || !focus->activeFocusOnTab()) {
            qInfo() << "The focus was lost, on" << focus << "- putting it back on the page";
            Q_EMIT focusLost();
        }
    }
    return true;
}

bool ActivityMonitor::eventFilter(QObject *watched, QEvent *event)
{
    // Events reach the window first, then each item; only the window's copy counts
    if (m_delivering || !qobject_cast<QWindow *>(watched)) {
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
        if (event->type() == QEvent::KeyPress && deliverNavigationKey(watched, static_cast<QKeyEvent *>(event))) {
            return true;
        }
        break;
    default:
        break;
    }
    return QObject::eventFilter(watched, event);
}
