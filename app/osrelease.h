// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#pragma once

#include <QObject>
#include <QQmlEngine>

// Which Linux distribution this is, from /etc/os-release, for the few things that differ between them
class OsRelease : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    // True on openSUSE (Tumbleweed, Slowroll, Leap and the others)
    Q_PROPERTY(bool openSuse READ openSuse CONSTANT)
    // This computer's name, without any domain, such as "FrontComputer"
    Q_PROPERTY(QString hostName READ hostName CONSTANT)

public:
    explicit OsRelease(QObject *parent = nullptr);

    bool openSuse() const;
    QString hostName() const;
    // The distribution's ID and the ones it's like, such as "opensuse-tumbleweed", "opensuse", "suse"
    static QStringList ids();

private:
    bool m_openSuse = false;
};
