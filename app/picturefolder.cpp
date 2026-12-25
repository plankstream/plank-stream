// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#include "picturefolder.h"

#include <QDirIterator>
#include <QFutureWatcher>
#include <QImageReader>
#include <QJSEngine>
#include <QSet>
#include <QStandardPaths>
#include <QtConcurrent>

using namespace Qt::StringLiterals;

namespace
{
// Enough for a long slideshow, without reading a whole photo archive
constexpr int MaxPictures = 5000;

QStringList findPictures(const QString &folder)
{
    // Formats this computer can show, of the ones photos come in
    static const QSet<QString> wanted{u"jpg"_s, u"jpeg"_s, u"png"_s, u"webp"_s, u"avif"_s, u"heic"_s, u"heif"_s, u"jxl"_s, u"gif"_s, u"bmp"_s};
    QSet<QString> readable;
    const auto formats = QImageReader::supportedImageFormats();
    for (const QByteArray &format : formats) {
        const QString name = QString::fromLatin1(format).toLower();
        if (wanted.contains(name)) {
            readable.insert(name);
        }
    }

    QStringList found;
    QDirIterator it(folder, QDir::Files | QDir::Readable, QDirIterator::Subdirectories | QDirIterator::FollowSymlinks);
    while (it.hasNext() && found.size() < MaxPictures) {
        const QString path = it.next();
        // Hidden folders hold thumbnails and app data, not photos
        if (path.contains(u"/."_s)) {
            continue;
        }
        if (readable.contains(it.fileInfo().suffix().toLower())) {
            found.append(QUrl::fromLocalFile(path).toString());
        }
    }
    return found;
}
}

QUrl PictureFolder::picturesFolder() const
{
    return QUrl::fromLocalFile(QStandardPaths::writableLocation(QStandardPaths::PicturesLocation));
}

void PictureFolder::list(const QUrl &folder, const QJSValue &callback)
{
    auto *watcher = new QFutureWatcher<QStringList>(this);
    connect(watcher, &QFutureWatcher<QStringList>::finished, this, [this, watcher, callback] {
        watcher->deleteLater();
        if (callback.isCallable()) {
            QJSEngine *engine = qjsEngine(this);
            QJSValue(callback).call({engine ? engine->toScriptValue(watcher->result()) : QJSValue()});
        }
    });
    watcher->setFuture(QtConcurrent::run(findPictures, folder.toLocalFile()));
}
