// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#include "framerate.h"

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QProcess>
#include <QStandardPaths>
#include <QTimer>

#include <cmath>

using namespace Qt::StringLiterals;

namespace
{
// How far a refresh rate may be from a whole number of frames: 0.05%, so 60 Hz doesn't count for
// 59.94 frames a second, as that repeats a frame every 17 seconds
constexpr double tolerance = 0.0005;
// After a switch, how long to wait for the TV to show a picture again
constexpr int settleMs = 2000;

QString savedPath()
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericStateLocation) + u"/plank-stream/screen-mode.json"_s;
}

QString kscreenDoctor()
{
    return QStandardPaths::findExecutable(u"kscreen-doctor"_s);
}
}

FrameRate::FrameRate(QObject *parent)
    : QObject(parent)
{
}

FrameRate::~FrameRate()
{
    restoreNow();
}

void FrameRate::restoreNow()
{
    QFile file(savedPath());
    if (!file.open(QIODevice::ReadOnly) || kscreenDoctor().isEmpty()) {
        return;
    }
    const QJsonObject saved = QJsonDocument::fromJson(file.readAll()).object();
    file.close();
    // Waits here, as on quitting there's no event loop left to wait in
    QProcess process;
    process.start(kscreenDoctor(), {u"output.%1.mode.%2"_s.arg(saved[u"output"].toString(), saved[u"mode"].toString())});
    if (process.waitForFinished(5000) && process.exitCode() == 0) {
        QFile::remove(savedPath());
    }
}

bool FrameRate::switching() const
{
    return m_switching;
}

void FrameRate::setSwitching(bool switching)
{
    if (switching != m_switching) {
        m_switching = switching;
        Q_EMIT switchingChanged();
    }
}

QJsonObject FrameRate::readSaved() const
{
    QFile file(savedPath());
    if (!file.open(QIODevice::ReadOnly)) {
        return {};
    }
    return QJsonDocument::fromJson(file.readAll()).object();
}

void FrameRate::save(const QJsonObject &saved)
{
    QDir().mkpath(QFileInfo(savedPath()).absolutePath());
    QFile file(savedPath());
    if (file.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        file.write(QJsonDocument(saved).toJson(QJsonDocument::Compact));
    }
}

bool FrameRate::available() const
{
    return !kscreenDoctor().isEmpty();
}

void FrameRate::match(const QString &output, double fps)
{
    if (kscreenDoctor().isEmpty() || output.isEmpty() || !(fps > 0) || m_process) {
        Q_EMIT ready(false);
        return;
    }
    auto *process = new QProcess(this);
    m_process = process;
    connect(process, &QProcess::finished, this, [this, process, output, fps] {
        process->deleteLater();
        m_process = nullptr;
        const QJsonObject config = QJsonDocument::fromJson(process->readAllStandardOutput()).object();
        QJsonObject screen;
        for (const QJsonValue &value : config[u"outputs"].toArray()) {
            if (value[u"name"].toString() == output && value[u"enabled"].toBool()) {
                screen = value.toObject();
            }
        }
        const QJsonArray modes = screen[u"modes"].toArray();
        const QString currentId = screen[u"currentModeId"].toString();
        QJsonObject current;
        for (const QJsonValue &mode : modes) {
            if (mode[u"id"].toString() == currentId) {
                current = mode.toObject();
            }
        }
        if (current.isEmpty()) {
            Q_EMIT ready(false);
            return;
        }

        // The highest refresh rate at the same size that shows each frame a whole number of times
        QString bestId;
        double bestRate = 0;
        for (const QJsonValue &mode : modes) {
            if (mode[u"size"] != current[u"size"]) {
                continue;
            }
            const double rate = mode[u"refreshRate"].toDouble();
            const double times = std::round(rate / fps);
            if (times >= 1 && std::abs(rate - times * fps) / (times * fps) < tolerance && rate > bestRate) {
                bestRate = rate;
                bestId = mode[u"id"].toString();
            }
        }

        const QJsonObject saved = readSaved();
        if (bestId.isEmpty()) {
            // Nothing matches: the screen goes back to how it was, if it was switched for something else
            if (!saved.isEmpty() && saved[u"output"].toString() == output && saved[u"mode"].toString() != currentId) {
                setMode(output, saved[u"mode"].toString(), true, true);
            } else {
                Q_EMIT ready(false);
            }
            return;
        }
        if (std::abs(current[u"refreshRate"].toDouble() - bestRate) < 0.001) {
            Q_EMIT ready(false);
            return;
        }
        if (saved.isEmpty()) {
            save({{u"output"_s, output}, {u"mode"_s, currentId}});
        }
        setMode(output, bestId, false, true);
    });
    process->start(kscreenDoctor(), {u"-j"_s});
}

void FrameRate::restore()
{
    const QJsonObject saved = readSaved();
    if (saved.isEmpty() || kscreenDoctor().isEmpty()) {
        return;
    }
    setMode(saved[u"output"].toString(), saved[u"mode"].toString(), true, false);
}

void FrameRate::setMode(const QString &output, const QString &modeId, bool forget, bool emitReady)
{
    setSwitching(true);
    auto *process = new QProcess(this);
    connect(process, &QProcess::finished, this, [this, process, forget, emitReady] {
        process->deleteLater();
        const bool ok = process->exitStatus() == QProcess::NormalExit && process->exitCode() == 0;
        if (!ok) {
            qWarning() << "Plank Stream: kscreen-doctor couldn't change the screen mode:" << process->readAllStandardError();
        }
        if (ok && forget) {
            QFile::remove(savedPath());
        }
        // The TV takes a moment to show a picture at the new rate
        QTimer::singleShot(ok ? settleMs : 0, this, [this, ok, emitReady] {
            setSwitching(false);
            if (emitReady) {
                Q_EMIT ready(ok);
            }
        });
    });
    process->start(kscreenDoctor(), {u"output.%1.mode.%2"_s.arg(output, modeId)});
}
