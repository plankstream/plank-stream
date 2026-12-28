// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#pragma once

#include <QDBusServiceWatcher>
#include <QObject>
#include <QQmlEngine>

// Whether PlankSaver, the screen saver for the whole TV, is running. While it is, Plank Stream leaves the
// idle screen saver to it and keeps only its own screen for music that's playing.
class PlankSaverWatch : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(bool running READ running NOTIFY runningChanged)

public:
    explicit PlankSaverWatch(QObject *parent = nullptr);

    bool running() const;

Q_SIGNALS:
    void runningChanged();

private:
    void setRunning(bool running);

    QDBusServiceWatcher m_watcher;
    bool m_running = false;
};
