// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#pragma once

#include <QJsonObject>
#include <QObject>
#include <QQmlEngine>

class QProcess;

// Switches the screen to a refresh rate that matches the video, as most films are 23.976 frames a
// second and show a slight stutter in camera pans at 60 Hz. Only modes with the screen's current
// size are used, through KDE's kscreen-doctor. The mode it had is kept in a small file until it is
// put back, so a crash doesn't leave the TV on 24 Hz: the next start puts it back.
class FrameRate : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    // Whether a switch is under way; the screen is usually black for a moment
    Q_PROPERTY(bool switching READ switching NOTIFY switchingChanged)
    // Whether the refresh rate can be switched here: it needs KDE's kscreen-doctor, which a Flatpak doesn't have
    Q_PROPERTY(bool available READ available CONSTANT)

public:
    bool available() const;
    explicit FrameRate(QObject *parent = nullptr);
    ~FrameRate() override;

    // Switches the named screen, such as "HDMI-A-1", to the best mode for the frames per second.
    // Always answers with ready(): switched is true when the mode changed
    Q_INVOKABLE void match(const QString &output, double fps);
    // Puts back the mode the screen had before
    Q_INVOKABLE void restore();

    bool switching() const;

    // Puts back a mode left switched by a run that didn't end properly, waiting until it's done
    static void restoreNow();

Q_SIGNALS:
    void ready(bool switched);
    void switchingChanged();

private:
    QJsonObject readSaved() const;
    void save(const QJsonObject &saved);
    void setMode(const QString &output, const QString &modeId, bool forget, bool emitReady);
    void setSwitching(bool switching);

    QProcess *m_process = nullptr;
    bool m_switching = false;
};
