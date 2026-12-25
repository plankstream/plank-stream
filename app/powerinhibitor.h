// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#pragma once

#include <QObject>
#include <QQmlEngine>

// Asks the desktop to keep the screen on, or only to keep the computer awake, while it's set.
// Uses org.freedesktop.ScreenSaver and org.freedesktop.PowerManagement.Inhibit, which Plasma provides;
// the desktop also lets go by itself when the app quits.
class PowerInhibitor : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    // Keep the screen from dimming or turning off (and the computer awake), such as while a video plays
    Q_PROPERTY(bool keepScreenOn READ keepScreenOn WRITE setKeepScreenOn NOTIFY keepScreenOnChanged)
    // Keep the computer from sleeping but let the screen turn off, such as while music plays
    Q_PROPERTY(bool keepAwake READ keepAwake WRITE setKeepAwake NOTIFY keepAwakeChanged)
    // Why, as the desktop shows it
    Q_PROPERTY(QString reason MEMBER m_reason NOTIFY reasonChanged)

public:
    explicit PowerInhibitor(QObject *parent = nullptr);
    ~PowerInhibitor() override;

    bool keepScreenOn() const;
    void setKeepScreenOn(bool keep);
    bool keepAwake() const;
    void setKeepAwake(bool keep);

Q_SIGNALS:
    void keepScreenOnChanged();
    void keepAwakeChanged();
    void reasonChanged();

private:
    // One request to the desktop: its D-Bus service, path and interface, and the cookie it gave back
    struct Inhibition {
        QString service;
        QString path;
        QString interface;
        bool wanted = false;
        bool pending = false;
        uint cookie = 0;
    };

    void update(Inhibition &inhibition);
    void release(Inhibition &inhibition);

    Inhibition m_screen;
    Inhibition m_sleep;
    QString m_reason;
};
