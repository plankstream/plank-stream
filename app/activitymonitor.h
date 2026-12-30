// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#pragma once

#include <QObject>
#include <QQmlEngine>

class QKeyEvent;

// Notices any key press, click, wheel turn or touch in the app, for the screen saver's idle timer.
// While asleep is set, the next one only wakes the app: it's kept from reaching the page.
// It also notices when the remote's arrows and OK reach nothing that can use them, because the focus
// was lost, and asks for the focus to be put back.
class ActivityMonitor : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(bool asleep READ asleep WRITE setAsleep NOTIFY asleepChanged)

public:
    explicit ActivityMonitor(QObject *parent = nullptr);

    bool asleep() const;
    void setAsleep(bool asleep);

Q_SIGNALS:
    void activity();
    void asleepChanged();
    // An arrow or OK reached nothing that can use it: the focus should go back to the page
    void focusLost();

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;

private:
    bool m_asleep = false;
    // The key that woke the app, so its release is kept from the page too
    int m_wakingKey = 0;
    // While a key is handed to the window from here
    bool m_delivering = false;

    bool deliverNavigationKey(QObject *window, QKeyEvent *event);
};
