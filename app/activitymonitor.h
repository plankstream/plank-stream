// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#pragma once

#include <QObject>
#include <QQmlEngine>

// Notices any key press, click, wheel turn or touch in the app, for the screen saver's idle timer.
// While asleep is set, the next one only wakes the app: it's kept from reaching the page.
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

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;

private:
    bool m_asleep = false;
    // The key that woke the app, so its release is kept from the page too
    int m_wakingKey = 0;
};
