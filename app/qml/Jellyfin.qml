// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

pragma Singleton

import QtQml
import QtCore

// The connection to a Jellyfin server: signing in, browsing and the addresses of streams and pictures
//
// Items from the server are kept as "jellyfin:<item id>?media=video&title=<name>" addresses, so the
// player, the watch history and the home page can treat them like files. The sign-in token is never
// part of these addresses: it is added only when the stream or picture address is made.
QtObject {
    id: root

    readonly property string clientName: "Plank Stream"
    readonly property string clientVersion: Qt.application.version

    readonly property bool signedIn: settings.token.length > 0 && settings.server.length > 0
    readonly property string server: settings.server
    readonly property string serverName: settings.serverName
    readonly property string userName: settings.userName

    readonly property Settings settings: Settings {
        category: "Jellyfin"

        property string server
        property string serverName
        property string userId
        property string userName
        property string token
        property string deviceId
    }

    // Item kinds that are opened as a folder rather than played
    readonly property var folderTypes: ["CollectionFolder", "UserView", "Folder", "BoxSet", "Series", "Season", "MusicAlbum", "MusicArtist", "Playlist", "PhotoAlbum", "Channel", "ChannelFolderItem"]

    function __deviceId(): string {
        if (settings.deviceId.length === 0) {
            let id = "";
            for (let i = 0; i < 32; ++i) {
                id += Math.floor(Math.random() * 16).toString(16);
            }
            settings.deviceId = id;
        }
        return settings.deviceId;
    }

    function __quote(text: string): string {
        return encodeURIComponent(text);
    }

    function __authorization(): string {
        let header = `MediaBrowser Client="${__quote(clientName)}", Device="${__quote(clientName)}", DeviceId="${__deviceId()}", Version="${__quote(clientVersion)}"`;
        if (settings.token.length > 0) {
            header += `, Token="${settings.token}"`;
        }
        return header;
    }

    // The server address as typed, with http:// added when it has none and without a trailing slash
    function normalizeServer(text: string): string {
        let address = text.trim().replace(/\/+$/, "");
        if (address.length > 0 && !/^https?:\/\//i.test(address)) {
            address = "http://" + address;
        }
        return address;
    }

    // Sends a request to the server; callback(error, result) gets an error message or the answer
    function request(method: string, path: string, body: var, callback: var, serverAddress: var): void {
        const xhr = new XMLHttpRequest();
        xhr.onreadystatechange = () => {
            if (xhr.readyState !== XMLHttpRequest.DONE) {
                return;
            }
            if (xhr.status >= 200 && xhr.status < 300) {
                let result = null;
                if (xhr.responseText.length > 0) {
                    try {
                        result = JSON.parse(xhr.responseText);
                    } catch (e) {
                        result = null;
                    }
                }
                callback("", result);
            } else if (xhr.status === 401) {
                callback(signedIn ? i18n("The server no longer accepts this sign-in. Sign in again.") : i18n("The user name or password is wrong."), null);
            } else if (xhr.status === 0) {
                callback(i18n("Can't reach the server. Check the address and that the server is running."), null);
            } else {
                callback(i18n("The server answered with an error (%1).", xhr.status), null);
            }
        };
        const address = typeof serverAddress === "string" && serverAddress.length > 0 ? serverAddress : settings.server;
        console.debug("Jellyfin request:", method, address + path.replace(/ApiKey=[^&]*/, "ApiKey=…"));
        xhr.open(method, address + path);
        xhr.setRequestHeader("Authorization", __authorization());
        xhr.setRequestHeader("Accept", "application/json");
        if (body !== null && body !== undefined) {
            xhr.setRequestHeader("Content-Type", "application/json");
            xhr.send(JSON.stringify(body));
        } else {
            xhr.send();
        }
    }

    function signIn(serverText: string, user: string, password: string, callback: var): void {
        const address = normalizeServer(serverText);
        if (address.length === 0) {
            callback(i18n("Type the server address, such as 192.168.1.10:8096."));
            return;
        }
        request("POST", "/Users/AuthenticateByName", { Username: user, Pw: password }, (error, result) => {
            if (error.length > 0) {
                callback(error);
                return;
            }
            if (!result?.AccessToken || !result?.User?.Id) {
                callback(i18n("This doesn't look like a Jellyfin server."));
                return;
            }
            settings.server = address;
            settings.userId = result.User.Id;
            settings.userName = result.User.Name ?? user;
            settings.token = result.AccessToken;
            // The friendly name, for showing; the address works without it
            request("GET", "/System/Info/Public", null, (infoError, info) => {
                settings.serverName = info?.ServerName ?? "";
            });
            callback("");
        }, address);
    }

    function signOut(): void {
        if (signedIn) {
            request("POST", "/Sessions/Logout", null, () => {});
        }
        settings.token = "";
        settings.userId = "";
        settings.userName = "";
    }

    // The libraries of the signed in user
    function libraries(callback: var): void {
        request("GET", `/UserViews?userId=${settings.userId}`, null, (error, result) => callback(error, result?.Items ?? []));
    }

    // The items in a library or folder, or the episodes of a season
    function items(parentId: string, callback: var): void {
        const fields = "PrimaryImageAspectRatio,ProductionYear,RunTimeTicks,ChildCount";
        request("GET", `/Items?userId=${settings.userId}&parentId=${parentId}&sortBy=SortName&sortOrder=Ascending&fields=${fields}&enableImageTypes=Primary,Thumb,Backdrop&imageTypeLimit=1`, null,
                (error, result) => callback(error, result?.Items ?? []));
    }

    function isFolder(item: var): bool {
        return item.IsFolder === true || folderTypes.includes(item.Type);
    }

    function isAudioItem(item: var): bool {
        return item.MediaType === "Audio" || item.Type === "Audio";
    }

    // The title to show for an item; episodes get their season and episode number
    function itemTitle(item: var): string {
        if (item.Type === "Episode" && item.IndexNumber !== undefined) {
            return i18nc("@info episode number and name", "%1. %2", item.IndexNumber, item.Name);
        }
        return item.Name ?? "";
    }

    // The address used for an item in the player and watch history
    function itemUrl(item: var): url {
        let title = item.Name ?? "";
        if (item.Type === "Episode" && item.SeriesName) {
            title = item.ParentIndexNumber !== undefined && item.IndexNumber !== undefined
                ? i18nc("@info series name, season and episode numbers, episode name", "%1 S%2E%3 · %4", item.SeriesName, item.ParentIndexNumber, item.IndexNumber, item.Name)
                : i18nc("@info series name and episode name", "%1 · %2", item.SeriesName, item.Name);
        }
        return `jellyfin:${item.Id}?media=${isAudioItem(item) ? "audio" : "video"}&title=${encodeURIComponent(title)}`;
    }

    function isItemUrl(address: url): bool {
        return address.toString().startsWith("jellyfin:");
    }

    function __parts(address: url): var {
        const text = address.toString().slice("jellyfin:".length);
        const question = text.indexOf("?");
        const id = question >= 0 ? text.slice(0, question) : text;
        const query = {};
        if (question >= 0) {
            for (const pair of text.slice(question + 1).split("&")) {
                const equals = pair.indexOf("=");
                if (equals > 0) {
                    query[pair.slice(0, equals)] = decodeURIComponent(pair.slice(equals + 1));
                }
            }
        }
        return { id: id, query: query };
    }

    function idOf(address: url): string {
        return __parts(address).id;
    }

    function titleOf(address: url): string {
        return __parts(address).query.title ?? "";
    }

    function isAudioUrl(address: url): bool {
        return __parts(address).query.media === "audio";
    }

    // The address the player loads: the original file, sent as it is
    function streamUrl(address: url): url {
        const id = idOf(address);
        const kind = isAudioUrl(address) ? "Audio" : "Videos";
        return `${settings.server}/${kind}/${id}/stream?static=true&deviceId=${__deviceId()}&ApiKey=${settings.token}`;
    }

    // The address of a picture of an item, or "" when it has none
    function imageUrl(id: string, type: string, maxHeight: int): string {
        if (!signedIn || id.length === 0) {
            return "";
        }
        return `${settings.server}/Items/${id}/Images/${type}?maxHeight=${maxHeight}&quality=90&ApiKey=${settings.token}`;
    }

    // The picture for an item from the server: its own, or for an episode the series' when it has none
    function itemImage(item: var, maxHeight: int): string {
        if (item.ImageTags?.Primary) {
            return imageUrl(item.Id, "Primary", maxHeight);
        }
        if (item.ParentThumbItemId) {
            return imageUrl(item.ParentThumbItemId, "Thumb", maxHeight);
        }
        if (item.SeriesId) {
            return imageUrl(item.SeriesId, "Primary", maxHeight);
        }
        if (item.AlbumId) {
            return imageUrl(item.AlbumId, "Primary", maxHeight);
        }
        return "";
    }
}
