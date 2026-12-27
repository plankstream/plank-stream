// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#pragma once

#include <QFileSystemWatcher>
#include <QObject>
#include <QQmlEngine>
#include <QTimer>

// Notices when Plank Stream itself has been updated while it runs, such as by zypper or Discover, so it
// can start again as the new version: an old one left running among new libraries may misbehave.
// The page decides when, so nothing that plays is cut off.
class AppUpdate : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    // A new version is installed, and the update that brought it has finished
    Q_PROPERTY(bool updated READ updated NOTIFY updatedChanged)
    // This is the new version, started by the old one after an update
    Q_PROPERTY(bool restarted READ restarted CONSTANT)

public:
    explicit AppUpdate(QObject *parent = nullptr);

    // Set from the command line, before the page loads
    static void setRestarted(bool restarted);

    bool updated() const;
    bool restarted() const;

    // Quits, and starts the new version once this one has gone
    Q_INVOKABLE void restart();

Q_SIGNALS:
    void updatedChanged();

private:
    void check();
    QString identity() const;

    QString m_path;
    QString m_identity;
    QFileSystemWatcher m_watcher;
    QTimer m_settle;
    bool m_updated = false;
};
