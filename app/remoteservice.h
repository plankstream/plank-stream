// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

#pragma once

#include <QObject>

// Lets other programs on the TV, such as the Cockpit page, tell whether Plank Stream is open and close
// or restart it, as io.github.plankstream.PlankStream on the session bus. Closing works like choosing
// to quit on the TV; restarting opens it again afterwards, such as to pick up changed settings.
class RemoteService : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "io.github.plankstream.PlankStream")

public:
    explicit RemoteService(QObject *parent = nullptr);

public Q_SLOTS:
    void Quit();
    void Restart();
};
