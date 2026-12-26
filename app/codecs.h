// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#pragma once

#include <QObject>
#include <QQmlEngine>
#include <QStringList>

// Which common video and sound formats this computer can't play. Qt plays through FFmpeg, and some
// distributions' FFmpeg leaves out H.264, HEVC and Dolby Digital Plus; asking Qt isn't enough, as it
// counts a format as playable when only a hardware or stand-in decoder is there. So FFmpeg's own
// decoders are looked up, in the FFmpeg library Qt uses.
class Codecs : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    // The missing formats, by name for people, such as "HEVC (H.265)"; empty when all are there
    Q_PROPERTY(QStringList missing READ missing CONSTANT)
    // The same as one phrase, such as "H.264, HEVC (H.265) and Dolby Digital Plus"
    Q_PROPERTY(QString missingText READ missingText CONSTANT)

public:
    explicit Codecs(QObject *parent = nullptr);

    QStringList missing() const;
    QString missingText() const;

    // The command that adds them on this distribution, or empty when it isn't known
    Q_INVOKABLE QString installCommand() const;

private:
    QStringList m_missing;
};
