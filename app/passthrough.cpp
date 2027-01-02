// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#include "passthrough.h"

#include <KLocalizedString>

#include <QDir>
#include <QFile>
#include <QProcess>
#include <QRegularExpression>
#include <QStandardPaths>

using namespace Qt::StringLiterals;

namespace
{
struct Format {
    // As /proc/asound's ELD files name it
    QLatin1StringView eld;
    // As mpv's audio-spdif names it
    QLatin1StringView mpv;
    // As PipeWire's pactl names it
    QLatin1StringView pactl;
};

constexpr Format formats[] = {
    {"AC-3"_L1, "ac3"_L1, "ac3-iec61937"_L1},
    {"E-AC-3"_L1, "eac3"_L1, "eac3-iec61937"_L1},
    {"DTS"_L1, "dts"_L1, "dts-iec61937"_L1},
    {"MLP"_L1, "truehd"_L1, "truehd-iec61937"_L1},
};

QString name(QLatin1StringView mpv)
{
    if (mpv == "ac3"_L1) {
        return i18n("Dolby Digital");
    }
    if (mpv == "eac3"_L1) {
        return i18n("Dolby Digital Plus");
    }
    if (mpv == "dts"_L1) {
        return i18n("DTS");
    }
    return i18n("Dolby TrueHD");
}

// What the connected TV or receiver says it takes, from the first HDMI port with something on it
QStringList readEld()
{
    QStringList found;
    const QDir sound(u"/proc/asound"_s);
    for (const QString &card : sound.entryList({u"card*"_s}, QDir::Dirs)) {
        const QDir cardDir(sound.filePath(card));
        for (const QString &eld : cardDir.entryList({u"eld#*"_s}, QDir::Files)) {
            QFile file(cardDir.filePath(eld));
            if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
                continue;
            }
            const QString text = QString::fromUtf8(file.readAll());
            if (!text.contains(QRegularExpression(u"^eld_valid\\s+1"_s, QRegularExpression::MultilineOption))) {
                continue;
            }
            // Lines such as "sad1_coding_type	[0x2] AC-3"
            static const QRegularExpression coding(u"^sad\\d+_coding_type\\s+\\[0x[0-9a-f]+\\]\\s+([^\\s/]+)"_s, QRegularExpression::MultilineOption);
            for (auto it = coding.globalMatch(text); it.hasNext();) {
                const QString type = it.next().captured(1);
                for (const Format &format : formats) {
                    if (type == format.eld && !found.contains(format.mpv)) {
                        found.append(format.mpv);
                    }
                }
            }
            // Dolby Digital Plus and TrueHD go over HDMI at 192 kHz, which the computer's HDMI port allows
            // only when the TV lists that rate for something; TVs passing sound on to a soundbar over ARC
            // often list only 48 kHz. Such sound is then made into Dolby Digital on the way instead
            static const QRegularExpression highRate(u"^sad\\d+_rates\\s.*\\b192000\\b"_s, QRegularExpression::MultilineOption);
            if (!text.contains(highRate)) {
                found.removeAll(u"eac3"_s);
                found.removeAll(u"truehd"_s);
            }
            if (!found.isEmpty()) {
                return found;
            }
        }
    }
    return found;
}
}

Passthrough::Passthrough(QObject *parent)
    : QObject(parent)
    , m_codecs(readEld())
{
}

bool Passthrough::available() const
{
#ifdef HAVE_MPV
    // pactl sets which formats the sound output takes; a Flatpak doesn't have it
    return !QStandardPaths::findExecutable(u"pactl"_s).isEmpty();
#else
    return false;
#endif
}

QString Passthrough::codecs() const
{
    return m_codecs.join(u',');
}

QString Passthrough::codecsText() const
{
    QStringList names;
    for (const QString &codec : m_codecs) {
        names.append(name(QLatin1StringView(codec.toLatin1())));
    }
    return names.join(i18nc("@info separator between sound format names", ", "));
}

void Passthrough::setOutputEnabled(bool enabled)
{
    const QString pactl = QStandardPaths::findExecutable(u"pactl"_s);
    if (pactl.isEmpty()) {
        qWarning() << "Plank Stream: pactl isn't installed, so the sound output can't be set for passthrough";
        return;
    }
    QStringList accepted{u"pcm"_s};
    if (enabled) {
        for (const Format &format : formats) {
            if (m_codecs.contains(format.mpv)) {
                accepted.append(format.pactl);
            }
        }
    }
    const QString list = accepted.join(u"; "_s);

    // pactl wants the output's number, so the default output's name is looked up among them
    auto *process = new QProcess(this);
    connect(process, &QProcess::finished, this, [this, process, pactl, list] {
        process->deleteLater();
        const QStringList lines = QString::fromUtf8(process->readAllStandardOutput()).split(u'\n', Qt::SkipEmptyParts);
        if (lines.size() < 2) {
            return;
        }
        const QString sink = lines.first().trimmed();
        for (const QString &line : lines.mid(1)) {
            const QStringList fields = line.split(u'\t');
            if (fields.size() > 1 && fields[1] == sink) {
                auto *set = new QProcess(this);
                connect(set, &QProcess::finished, set, &QObject::deleteLater);
                set->start(pactl, {u"set-sink-formats"_s, fields[0], list});
                return;
            }
        }
    });
    process->start(u"sh"_s, {u"-c"_s, u"\"$0\" get-default-sink && \"$0\" list short sinks"_s, pactl});
}
