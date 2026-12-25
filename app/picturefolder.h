// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#pragma once

#include <QJSValue>
#include <QObject>
#include <QUrl>
#include <QtQmlIntegration/qqmlintegration.h>

// The pictures for the screen saver: every picture in a folder and the folders inside it
class PictureFolder : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    // The user's Pictures folder
    Q_PROPERTY(QUrl picturesFolder READ picturesFolder CONSTANT)

public:
    using QObject::QObject;

    QUrl picturesFolder() const;

    // Looks through the folder without holding up the app; callback(urls), at most a few thousand
    Q_INVOKABLE void list(const QUrl &folder, const QJSValue &callback);
};
