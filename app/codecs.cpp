// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#include "codecs.h"
#include "osrelease.h"

#include <KLocalizedString>

#include <QFile>
#include <QMediaFormat>
#include <QStandardPaths>

#include <dlfcn.h>

using namespace Qt::StringLiterals;

namespace
{
// libavcodec's major versions, newest first
constexpr int newestMajor = 64;
constexpr int oldestMajor = 58;
}

Codecs::Codecs(QObject *parent)
    : QObject(parent)
{
    // FFmpeg's own decoders for each; hardware-only and stand-in ones (such as OpenH264) don't count
    const QList<std::pair<const char *, QString>> wanted = {
        {"h264", i18nc("@info video format", "H.264")},
        {"hevc", i18nc("@info video format", "HEVC (H.265)")},
        {"eac3", i18nc("@info sound format", "Dolby Digital Plus")},
    };

    // Asking Qt for its formats loads its FFmpeg plugin, and with it the libavcodec it uses; that one is
    // looked at, as several versions can be installed side by side
    QMediaFormat().supportedVideoCodecs(QMediaFormat::Decode);
    void *library = nullptr;
    for (int major = newestMajor; major >= oldestMajor && !library; --major) {
        library = dlopen(QByteArray("libavcodec.so." + QByteArray::number(major)).constData(), RTLD_LAZY | RTLD_LOCAL | RTLD_NOLOAD);
    }
    // Without the plugin loaded (another backend), the newest installed
    for (int major = newestMajor; major >= oldestMajor && !library; --major) {
        library = dlopen(QByteArray("libavcodec.so." + QByteArray::number(major)).constData(), RTLD_LAZY | RTLD_LOCAL);
    }
    using FindDecoder = const void *(*)(const char *);
    const auto find = library ? reinterpret_cast<FindDecoder>(dlsym(library, "avcodec_find_decoder_by_name")) : nullptr;
    for (const auto &[decoder, name] : wanted) {
        if (!find || !find(decoder)) {
            m_missing << name;
        }
    }
    // Kept loaded: Qt's FFmpeg plugin uses the same library
}

QStringList Codecs::missing() const
{
    return m_missing;
}

QString Codecs::missingText() const
{
    if (m_missing.size() < 2) {
        return m_missing.value(0);
    }
    return i18nc("@info the last two of a list", "%1 and %2", m_missing.mid(0, m_missing.size() - 1).join(i18nc("@info list separator", ", ")), m_missing.last());
}

QString Codecs::installCommand() const
{
    const QStringList ids = OsRelease::ids();
    // openSUSE's read-only systems (Kalpa, Aeon, MicroOS): opi can't change them, so the codecs go into a
    // new snapshot, with BigScreen-Clean's script when it's there, and take effect at the next start
    if (ids.contains(u"microos"_s) || ids.contains(u"opensuse-microos"_s)) {
        const QString script = u"/usr/libexec/bigscreen-clean-codecs-transactional"_s;
        if (QFile::exists(script)) {
            return u"sudo "_s + script + u" && sudo reboot"_s;
        }
        const QString project = ids.contains(u"opensuse-slowroll"_s) ? u"openSUSE_Slowroll"_s : u"openSUSE_Tumbleweed"_s;
        return u"sudo transactional-update --continue run sh -c 'zypper addrepo --refresh --priority 70 https://ftp.fau.de/packman/suse/"_s
            + project
            + u"/ packman; zypper --gpg-auto-import-keys refresh && zypper --non-interactive dist-upgrade --from packman --allow-downgrade --allow-vendor-change' && sudo reboot"_s;
    }
    // openSUSE's own tool adds them from Packman
    if (!QStandardPaths::findExecutable(u"zypper"_s).isEmpty()) {
        return u"sudo opi codecs"_s;
    }
    // Fedora: RPM Fusion's full FFmpeg in place of Fedora's own, adding RPM Fusion first if it isn't there
    if (ids.contains(u"fedora"_s) && !QStandardPaths::findExecutable(u"dnf"_s).isEmpty()) {
        const QString swap = u"sudo dnf swap ffmpeg-free ffmpeg --allowerasing"_s;
        if (QFile::exists(u"/etc/yum.repos.d/rpmfusion-free.repo"_s)) {
            return swap;
        }
        return u"sudo dnf install https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-$(rpm -E %fedora).noarch.rpm && "_s + swap;
    }
    return {};
}
