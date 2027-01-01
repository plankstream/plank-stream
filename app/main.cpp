// SPDX-FileCopyrightText: 2021 Aditya Mehra <aix.m@outlook.com>
// SPDX-FileCopyrightText: 2026 Devin Lin <devin@kde.org>
//
// SPDX-License-Identifier: GPL-2.0-or-later

#include "appupdate.h"
#include "framerate.h"
#include "remoteservice.h"
#include "thumbnailprovider.h"
#include "translations.h"

#include <KAboutData>
#include <KLocalizedQmlContext>
#include <KLocalizedString>
#include <KSignalHandler>

#include <QCommandLineParser>
#include <QDir>
#include <QGuiApplication>
#include <QIcon>
#include <QQmlApplicationEngine>

#include <csignal>

#ifdef HAVE_MPV
#include <QQuickWindow>
#include <clocale>
#endif

using namespace Qt::StringLiterals;

int main(int argc, char *argv[])
{
    if (qEnvironmentVariableIsEmpty("QT_QUICK_CONTROLS_STYLE")) {
        qputenv("QT_QUICK_CONTROLS_STYLE", "org.kde.desktop");
    }

#ifdef HAVE_MPV
    // libmpv draws the picture with OpenGL, which Qt's own player uses here too
    QQuickWindow::setGraphicsApi(QSGRendererInterface::OpenGL);
#endif

    QGuiApplication application(argc, argv);

#ifdef HAVE_MPV
    // libmpv reads numbers in its options the C way, with a dot, whatever the language
    std::setlocale(LC_NUMERIC, "C");
#endif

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
    // Given by the old version when it starts the new one after an update
    QCommandLineOption afterUpdate(u"after-update"_s);
    afterUpdate.setFlags(QCommandLineOption::HiddenFromHelp);
    parser.addOption(afterUpdate);
    parser.process(application);
    aboutData.processCommandLine(&parser);
    AppUpdate::setRestarted(parser.isSet(afterUpdate));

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

    // For the Cockpit page: whether it's open, and closing or restarting it
    RemoteService remoteService;

    // Shutting down or logging out asks apps to end: quit properly then, so the TV's refresh rate
    // is put back before the desktop keeps it for next time
    KSignalHandler::self()->watchSignal(SIGTERM);
    KSignalHandler::self()->watchSignal(SIGINT);
    QObject::connect(KSignalHandler::self(), &KSignalHandler::signalReceived, &application, [](int) {
        QGuiApplication::quit();
    });

    return application.exec();
}
