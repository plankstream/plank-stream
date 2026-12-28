// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#include "osrelease.h"

#include <QFile>
#include <QSysInfo>

using namespace Qt::StringLiterals;

OsRelease::OsRelease(QObject *parent)
    : QObject(parent)
{
    for (const QString &id : ids()) {
        if (id.startsWith(u"opensuse"_s) || id == u"suse"_s) {
            m_openSuse = true;
        }
    }
}

bool OsRelease::openSuse() const
{
    return m_openSuse;
}

QString OsRelease::hostName() const
{
    return QSysInfo::machineHostName().section(u'.', 0, 0);
}

QStringList OsRelease::ids()
{
    QStringList ids;
    QFile file(u"/etc/os-release"_s);
    if (!file.open(QIODevice::ReadOnly)) {
        return ids;
    }
    const auto lines = QString::fromUtf8(file.readAll()).split(u'\n');
    for (const QString &line : lines) {
        if (line.startsWith(u"ID="_s) || line.startsWith(u"ID_LIKE="_s)) {
            QString value = line.section(u'=', 1);
            value.remove(u'"');
            ids << value.split(u' ', Qt::SkipEmptyParts);
        }
    }
    return ids;
}
