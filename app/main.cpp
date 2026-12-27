// SPDX-FileCopyrightText: 2021 Aditya Mehra <aix.m@outlook.com>
// SPDX-FileCopyrightText: 2026 Devin Lin <devin@kde.org>
//
// SPDX-License-Identifier: GPL-2.0-or-later

#include "framerate.h"
#include "thumbnailprovider.h"
#include "translations.h"

#include <KAboutData>
#include <KLocalizedQmlContext>
#include <KLocalizedString>

#include <QCommandLineParser>
#include <QDir>
#include <QGuiApplication>
#include <QIcon>
#include <QQmlApplicationEngine>

using namespace Qt::StringLiterals;

int main(int argc, char *argv[])
{
    if (qEnvironmentVariableIsEmpty("QT_QUICK_CONTROLS_STYLE")) {
        qputenv("QT_QUICK_CONTROLS_STYLE", "org.kde.desktop");
    }

    QGuiApplication application(argc, argv);

    KLocalizedString::setApplicationDomain("plank-stream");
    // Dropped-in translations and the chosen language, before anything is translated
    Translations::setup("plank-stream");
    KAboutData aboutData(u"plank-stream"_s,
                         i18n("Plank Stream"),
                         QStringLiteral(PROJECT_VERSION),
                         i18n("Play videos and music from your media server and your own files on the big screen"),
                         KAboutLicense::GPL_V2,
                         i18n("© 2021–2026 KDE Community"),
                         i18n("An independent fork of KDE's Plank Player that adds media servers such as Jellyfin. It isn't made by KDE."),
                         u"https://github.com/plankstream/plank-stream"_s);
    aboutData.addAuthor(i18n("Aditya Mehra"), QString(), u"aix.m@outlook.com"_s);
    aboutData.addAuthor(i18n("Devin Lin"), QString(), u"devin@kde.org"_s);
    aboutData.setBugAddress("https://github.com/plankstream/plank-stream/issues");
    aboutData.setLicense(KAboutLicense::GPL_V2, KAboutLicense::OrLaterVersions);
    aboutData.setDesktopFileName(u"io.github.plankstream.PlankStream"_s);
    KAboutData::setApplicationData(aboutData);
    QGuiApplication::setWindowIcon(QIcon::fromTheme(u"io.github.plankstream.PlankStream"_s, QIcon(u":/io.github.plankstream.PlankStream.svg"_s)));

    QCommandLineParser parser;
    aboutData.setupCommandLine(&parser);
    parser.addPositionalArgument(u"file"_s, i18n("Video or audio file to play"), u"[file]"_s);
    parser.process(application);
    aboutData.processCommandLine(&parser);

    QUrl initialUrl;
    if (!parser.positionalArguments().isEmpty()) {
        initialUrl = QUrl::fromUserInput(parser.positionalArguments().constFirst(), QDir::currentPath(), QUrl::AssumeLocalFile);
    }

    // A crash or a power cut may have left the TV at a video's refresh rate
    FrameRate::restoreNow();

    QQmlApplicationEngine engine;
    KLocalization::setupLocalizedContext(&engine);
    engine.addImageProvider(u"thumbnail"_s, new ThumbnailProvider);
    engine.setInitialProperties({{u"initialUrl"_s, initialUrl}});
    engine.loadFromModule("org.kde.plank.player", "Main");

    if (engine.rootObjects().isEmpty()) {
        return 1;
    }

    return application.exec();
}
