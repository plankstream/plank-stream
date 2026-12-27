// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#pragma once

#include <QObject>
#include <QQmlEngine>
#include <QStringList>

// Sending Dolby and DTS sound untouched over HDMI, for a soundbar or receiver to decode, as surround
// sound can't reach a soundbar on ARC any other way. Which formats is read from what the TV says it
// takes, and the computer's sound output is told to accept them, through PipeWire's pactl.
class Passthrough : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    // Whether Plank Stream was built with its libmpv player, which this needs
    Q_PROPERTY(bool available READ available CONSTANT)
    // The formats the TV takes, in mpv's names, such as "ac3,eac3"; empty when it says none
    Q_PROPERTY(QString codecs READ codecs CONSTANT)
    // The same for people, such as "Dolby Digital, Dolby Digital Plus"
    Q_PROPERTY(QString codecsText READ codecsText CONSTANT)

public:
    explicit Passthrough(QObject *parent = nullptr);

    bool available() const;
    QString codecs() const;
    QString codecsText() const;

    // Lets the default sound output take the formats untouched, or only ordinary sound again
    Q_INVOKABLE void setOutputEnabled(bool enabled);

private:
    QStringList m_codecs;
};
