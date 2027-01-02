// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

pragma Singleton

import QtQml
import QtCore

import org.kde.plank.player

// The connection to a Jellyfin server: signing in, browsing and the addresses of streams and pictures
//
// Items from the server are kept as "jellyfin:<item id>?media=video&title=<name>" addresses, so the
// player, the watch history and the home page can treat them like files. The sign-in token is never
// part of these addresses: it is added only when the stream or picture address is made.
QtObject {
    id: root

    readonly property string clientName: "Plank Stream"
    readonly property string clientVersion: Qt.application.version
    // Shown as the device in Jellyfin's dashboard, so each TV can be told apart: "Plank Stream - FrontComputer"
    readonly property string deviceName: OsRelease.hostName.length > 0 ? `${clientName} - ${OsRelease.hostName}` : clientName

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
        // Whether the server had Live TV channels when last asked
        property bool liveTv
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
        let header = `MediaBrowser Client="${__quote(clientName)}", Device="${__quote(deviceName)}", DeviceId="${__deviceId()}", Version="${__quote(clientVersion)}"`;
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
            callback(i18n("Type the server's IP address or name."));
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
            checkLiveTv();
            callback("");
        }, address);
    }

    function signOut(): void {
        if (signedIn) {
            request("POST", "/Sessions/Logout", null, () => {});
        }
        settings.token = "";
        settings.userId = "";
        settings.liveTv = false;
        __userConfig = null;
        // Marks and positions belong to the user signed in
        __played = {};
        __favorites = {};
        __markedHere = {};
        __positions = {};
        playedRevision++;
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
                (error, result) => {
            const found = result?.Items ?? [];
            __rememberPositions(found);
            callback(error, found);
        });
    }

    // Where the server says each item was left, in ms by item id, from other players too
    property var __positions: ({})

    // Emitted when playback stopped and the server has taken note, so lists can show it
    signal playbackChanged()

    function __rememberPositions(found: var): void {
        let changed = false;
        for (const item of found) {
            delete __markedHere[item.Id];
            if (item.UserData) {
                __positions[item.Id] = Math.round((item.UserData.PlaybackPositionTicks ?? 0) / 10000);
                // The latest word on whether it was watched, for cards still showing an older list
                __favorites[item.Id] = item.UserData.IsFavorite ?? false;
                const played = item.UserData.Played ?? false;
                if (__played[item.Id] !== played) {
                    __played[item.Id] = played;
                    changed = true;
                }
            }
        }
        if (changed) {
            playedRevision++;
        }
    }

    // Where the server says an item was left, in ms: 0 when it was watched or not started, -1 when not known
    function serverPosition(address: url): real {
        return isItemUrl(address) ? (__positions[idOf(address)] ?? -1) : -1;
    }

    // Everything the server has on an item, such as its overview, ratings and streams; callback(error, item)
    function details(id: string, callback: var): void {
        request("GET", `/Items/${id}?userId=${settings.userId}`, null, (error, item) => {
            if (item) {
                __rememberPositions([item]);
            }
            callback(error, item ?? null);
        });
    }

    // The songs of an album in their order, as addresses for the player; callback(error, addresses)
    function albumSongs(albumId: string, callback: var): void {
        request("GET", `/Items?userId=${settings.userId}&parentId=${albumId}&recursive=true&includeItemTypes=Audio&sortBy=ParentIndexNumber,IndexNumber,SortName&sortOrder=Ascending`, null,
                (error, result) => {
            const songs = Array.isArray(result?.Items) ? result.Items : [];
            callback(error, songs.map(song => itemUrl(song)));
        });
    }

    // The cover of a song from the server: its own picture, or its album's; callback(url, artist), with "" when there is none
    function songCover(address: url, maxHeight: int, callback: var): void {
        if (!signedIn || !isItemUrl(address)) {
            callback("", "");
            return;
        }
        details(idOf(address), (error, item) => {
            if (!item) {
                callback("", "");
                return;
            }
            const artist = item.Artists?.length > 0 ? item.Artists.join(", ") : (item.AlbumArtist ?? "");
            if (item.ImageTags?.Primary) {
                callback(imageUrl(item.Id, "Primary", maxHeight), artist);
            } else if (item.AlbumId && item.AlbumPrimaryImageTag) {
                callback(imageUrl(item.AlbumId, "Primary", maxHeight), artist);
            } else {
                callback("", artist);
            }
        });
    }

    // Asks the server where an item was left, as it may have been played on another device since; callback() runs either way
    function refreshPosition(address: url, callback: var): void {
        if (!signedIn || !isItemUrl(address)) {
            callback();
            return;
        }
        request("GET", `/Items/${idOf(address)}?userId=${settings.userId}`, null, (error, item) => {
            if (item) {
                __rememberPositions([item]);
            }
            callback();
        });
    }

    // Playback reports, so the server knows what is playing and where it was left, for its
    // Continue watching and watched marks on every device. Addresses that aren't server items are ignored.
    property var __playSessions: ({})

    function __report(path: string, address: url, positionMs: real, extra: var, callback: var): void {
        if (!signedIn || !isItemUrl(address)) {
            if (callback) {
                callback();
            }
            return;
        }
        const id = idOf(address);
        const body = Object.assign({
            ItemId: id,
            PositionTicks: Math.max(0, Math.round(positionMs * 10000)),
            PlaySessionId: __playSessions[id] ?? "",
            PlayMethod: "DirectPlay",
            CanSeek: true
        }, extra);
        request("POST", path, body, () => {
            if (callback) {
                callback();
            }
        });
    }

    function reportStarted(address: url, positionMs: real, paused: bool): void {
        if (!isItemUrl(address)) {
            return;
        }
        __playSessions[idOf(address)] = __deviceId().slice(0, 8) + Date.now().toString(16);
        __report("/Sessions/Playing", address, positionMs, { IsPaused: paused });
    }

    function reportProgress(address: url, positionMs: real, paused: bool): void {
        __report("/Sessions/Playing/Progress", address, positionMs, { IsPaused: paused, EventName: paused ? "pause" : "timeupdate" });
    }

    // The server saves where an item was left only when it stops; callback() runs once it has answered
    function reportStopped(address: url, positionMs: real, durationMs: real, callback: var): void {
        if (!isItemUrl(address)) {
            if (callback) {
                callback();
            }
            return;
        }
        const id = idOf(address);
        __report("/Sessions/Playing/Stopped", address, positionMs, {}, () => {
            root.playbackChanged();
            if (callback) {
                callback();
            }
        });
        delete __playSessions[id];
        // Keep in step with the server, which counts the last tenth as watched and starts it over next time
        __positions[id] = durationMs > 0 && positionMs < durationMs * 0.9 ? positionMs : 0;
    }

    // The latest known watched mark of each item by id, from marks set here and every list from the server,
    // so a card showing a list loaded earlier, which keeps its place by not loading again, shows it right
    property var __played: ({})
    // Items marked here since the server last listed them, which start over either way
    property var __markedHere: ({})
    // Goes up when a watched mark changes, so bindings that show marks update
    property int playedRevision: 0

    // Emitted when an item was marked watched or not, once the server has taken note
    signal watchedChanged(string itemId)

    // Which items are favorites, by id, kept as for watched marks
    property var __favorites: ({})
    property int favoriteRevision: 0

    // Emitted when an item was made a favorite or not, once the server has taken note
    signal favoritesChanged(string itemId)

    function isFavorite(item: var): bool {
        const mark = __favorites[item?.Id];
        return mark !== undefined ? mark : (item?.UserData?.IsFavorite ?? false);
    }

    function setFavorite(item: var, favorite: bool, callback: var): void {
        const id = item.Id;
        request(favorite ? "POST" : "DELETE", `/UserFavoriteItems/${id}?userId=${settings.userId}`, null, error => {
            if (error.length === 0) {
                __favorites[id] = favorite;
                favoriteRevision++;
                root.favoritesChanged(id);
            }
            if (callback) {
                callback(error);
            }
        });
    }

    // Favorites of every kind, by name: films, series, episodes, albums, artists, songs and the rest
    function favorites(callback: var): void {
        __list(`/Items?userId=${settings.userId}&recursive=true&filters=IsFavorite&sortBy=SortName&limit=100&includeItemTypes=Movie,Series,Season,Episode,Video,MusicVideo,MusicAlbum,MusicArtist,Audio,BoxSet,Playlist&fields=PrimaryImageAspectRatio,ProductionYear,RunTimeTicks,ChildCount&enableImageTypes=Primary,Thumb,Backdrop&imageTypeLimit=1`, callback);
    }

    // What can be marked watched: videos, and series and seasons, which mark every episode
    function canMarkWatched(item: var): bool {
        return ["Movie", "Episode", "Video", "MusicVideo", "Series", "Season"].includes(item?.Type);
    }

    function isPlayed(item: var): bool {
        const mark = __played[item?.Id];
        return mark !== undefined ? mark : (item?.UserData?.Played ?? false);
    }

    // Whether a watched mark was set here since the server last listed the item; it starts over either way
    function markedHere(item: var): bool {
        return __markedHere[item?.Id] !== undefined;
    }

    // Marks an item watched or not on the server, for every device; callback(error) runs once it has answered
    function setPlayed(item: var, played: bool, callback: var): void {
        const id = item.Id;
        request(played ? "POST" : "DELETE", `/UserPlayedItems/${id}?userId=${settings.userId}`, null, error => {
            if (error.length === 0) {
                __played[id] = played;
                __markedHere[id] = true;
                // Either way it starts from the beginning next time, as on the server
                __positions[id] = 0;
                playedRevision++;
                root.watchedChanged(id);
            }
            if (callback) {
                callback(error);
            }
        });
    }

    // What a video's end looks like: the episode after it, in its season or the next, so a series plays on
    // wherever it was started, and where its end credits start, from a chapter named for them.
    // callback(next, creditsMs, playsOn) runs with "" when there is no next episode and -1 when the credits
    // aren't known; playsOn is false for films and other videos, which shouldn't go on into whatever is beside them.
    function videoEnd(address: url, callback: var): void {
        if (!signedIn || !isItemUrl(address) || isAudioUrl(address)) {
            callback("", -1, true);
            return;
        }
        const id = idOf(address);
        request("GET", `/Items/${id}?userId=${settings.userId}&fields=Chapters`, null, (error, item) => {
            const credits = __creditsStart(item);
            if (!item) {
                callback("", credits, true);
                return;
            }
            if (item.Type !== "Episode" || !item.SeriesId) {
                callback("", credits, item.Type === "Episode");
                return;
            }
            request("GET", `/Shows/${item.SeriesId}/Episodes?userId=${settings.userId}&startItemId=${id}&limit=2&isMissing=false&${__homeFields}`, null,
                    (failure, result) => {
                const found = result?.Items ?? [];
                __rememberPositions(found);
                callback(found.length === 2 && found[0].Id === id ? itemUrl(found[1]) : "", credits, true);
            });
        });
    }

    // Where the end credits start in ms, from a chapter in the last quarter named for them, or -1
    function __creditsStart(item: var): real {
        const length = (item?.RunTimeTicks ?? 0) / 10000;
        for (const chapter of item?.Chapters ?? []) {
            const start = (chapter.StartPositionTicks ?? 0) / 10000;
            if (/credit|outro|ending|end title/i.test(chapter.Name ?? "") && start >= length * 0.75 && start < length) {
                return start;
            }
        }
        return -1;
    }

    // The signed in user's playback settings on the server, such as the audio language, fetched once
    property var __userConfig: null

    function __withUserConfig(callback: var): void {
        if (__userConfig) {
            callback(__userConfig);
            return;
        }
        request("GET", `/Users/${settings.userId}`, null, (error, user) => {
            if (user?.Configuration) {
                __userConfig = user.Configuration;
            }
            callback(user?.Configuration ?? {});
        });
    }

    // Language codes as media files and the server write them, which have two spellings for some languages
    readonly property var __languageCodes: ({
        en: ["eng"], de: ["deu", "ger"], fr: ["fra", "fre"], es: ["spa"], it: ["ita"], nl: ["nld", "dut"],
        pt: ["por"], sv: ["swe"], da: ["dan"], nb: ["nob", "nor"], nn: ["nno", "nor"], no: ["nor", "nob"],
        fi: ["fin"], pl: ["pol"], cs: ["ces", "cze"], hu: ["hun"], ro: ["ron", "rum"], el: ["ell", "gre"],
        tr: ["tur"], ru: ["rus"], uk: ["ukr"], ja: ["jpn"], zh: ["zho", "chi"], ko: ["kor"], ar: ["ara"],
        he: ["heb"], hi: ["hin"]
    })

    // The spellings of a language given as a 2 or 3 letter code
    function __languageSpellings(code: string): var {
        const lower = (code ?? "").toLowerCase();
        if (lower.length === 0) {
            return [];
        }
        if (__languageCodes[lower]) {
            return __languageCodes[lower];
        }
        for (const spellings of Object.values(__languageCodes)) {
            if (spellings.includes(lower)) {
                return spellings;
            }
        }
        return [lower];
    }

    // Which audio and subtitle tracks to start with, by the user's languages on the server, or the language
    // of this computer when none is set there. callback(choice) gets { audio, subtitle } as positions among
    // the file's own audio and subtitle tracks, the same order the player lists them in; -1 for subtitle
    // means none, and a missing entry means to leave the file's choice.
    function trackChoice(address: url, callback: var): void {
        if (!signedIn || !isItemUrl(address) || isAudioUrl(address)) {
            callback({});
            return;
        }
        __withUserConfig(config => {
            request("GET", `/Items/${idOf(address)}?userId=${settings.userId}&fields=MediaStreams`, null, (error, item) => {
                callback(__chooseTracks(item?.MediaStreams ?? [], config));
            });
        });
    }

    function __chooseTracks(streams: var, config: var): var {
        const audio = streams.filter(stream => stream.Type === "Audio" && !stream.IsExternal);
        const subtitles = streams.filter(stream => stream.Type === "Subtitle" && !stream.IsExternal);
        const audioLanguage = __languageSpellings(config.AudioLanguagePreference || Qt.locale().name.split("_")[0]);
        const subtitleLanguage = config.SubtitleLanguagePreference ? __languageSpellings(config.SubtitleLanguagePreference) : audioLanguage;
        const speaks = (stream, language) => language.includes((stream.Language ?? "").toLowerCase());
        const choice = {};

        // The default track among those in the language, or the first of them
        const inLanguage = audio.filter(stream => speaks(stream, audioLanguage));
        const chosenAudio = inLanguage.find(stream => stream.IsDefault) ?? inLanguage[0];
        if (chosenAudio) {
            choice.audio = audio.indexOf(chosenAudio);
        }
        const understood = chosenAudio !== undefined;

        const forced = subtitles.find(stream => stream.IsForced && speaks(stream, subtitleLanguage));
        const full = subtitles.find(stream => !stream.IsForced && speaks(stream, subtitleLanguage));
        switch (config.SubtitleMode) {
        case "None":
            choice.subtitle = -1;
            break;
        case "Always":
            choice.subtitle = subtitles.indexOf(full ?? forced);
            break;
        case "OnlyForced":
            choice.subtitle = subtitles.indexOf(forced);
            break;
        case "Smart":
            // Subtitles only when the audio isn't in a language understood
            choice.subtitle = subtitles.indexOf(understood ? forced : (full ?? forced));
            break;
        default:
            // With audio in a language understood, only forced subtitles in it, such as for foreign lines;
            // otherwise the file's own choice
            if (understood) {
                choice.subtitle = subtitles.indexOf(forced);
            }
            break;
        }
        return choice;
    }

    // Items of one type whose names match what was typed, best matches first, such as "Movie" or "Series"
    function search(term: string, type: string, callback: var): void {
        __list(`/Items?userId=${settings.userId}&searchTerm=${encodeURIComponent(term)}&recursive=true&includeItemTypes=${type}&limit=30&fields=PrimaryImageAspectRatio,ProductionYear,RunTimeTicks,ChildCount&enableImageTypes=Primary,Thumb,Backdrop&imageTypeLimit=1`, callback);
    }

    // Lists for the home page, each newest first: what was left part way, the next episodes of series
    // being watched, and what was watched lately, on any device
    function __list(path: string, callback: var): void {
        request("GET", path, null, (error, result) => {
            const found = result?.Items ?? [];
            __rememberPositions(found);
            callback(error, found);
        });
    }

    readonly property string __homeFields: "fields=PrimaryImageAspectRatio,ProductionYear,RunTimeTicks&enableImageTypes=Primary,Thumb,Backdrop&imageTypeLimit=1"

    function continueWatching(callback: var): void {
        __list(`/UserItems/Resume?userId=${settings.userId}&limit=24&mediaTypes=Video&${__homeFields}`, callback);
    }

    function nextUp(callback: var): void {
        __list(`/Shows/NextUp?userId=${settings.userId}&limit=24&${__homeFields}`, callback);
    }

    function recentlyWatched(callback: var): void {
        __list(`/Items?userId=${settings.userId}&recursive=true&filters=IsPlayed&sortBy=DatePlayed&sortOrder=Descending&limit=24&includeItemTypes=Movie,Episode,Video&${__homeFields}`, callback);
    }

    // What was added to a library lately, newest first; new episodes come grouped by season or series
    function latest(parentId: string, callback: var): void {
        request("GET", `/Items/Latest?userId=${settings.userId}&parentId=${parentId}&limit=24&fields=PrimaryImageAspectRatio,ProductionYear,RunTimeTicks,ChildCount&enableImageTypes=Primary,Thumb,Backdrop&imageTypeLimit=1`, null,
                (error, result) => {
            const found = Array.isArray(result) ? result : [];
            __rememberPositions(found);
            callback(error, found);
        });
    }

    // Live TV: the channels of the server's tuners, such as an IPTV playlist or an antenna tuner.
    // Whether the server has any channels for the user; kept, so the Live TV tab is there at once on starting
    readonly property bool liveTvAvailable: signedIn && settings.liveTv

    // Asks the server whether it has channels now, as tuners can be added or removed there at any time
    function checkLiveTv(): void {
        if (!signedIn) {
            return;
        }
        request("GET", `/LiveTv/Channels?userId=${settings.userId}&limit=1&enableImages=false&enableUserData=false`, null, (error, result) => {
            if (error.length === 0) {
                settings.liveTv = (result?.TotalRecordCount ?? 0) > 0;
            }
        });
    }

    // Every channel, in the server's order, with what's on now when the server has a guide; callback(error, channels)
    function liveTvChannels(callback: var): void {
        __list(`/LiveTv/Channels?userId=${settings.userId}&addCurrentProgram=true&enableImageTypes=Primary&imageTypeLimit=1&fields=ChannelInfo`, (error, found) => {
            if (error.length === 0) {
                settings.liveTv = found.length > 0;
            }
            callback(error, found);
        });
    }

    // The channels made favorites, in the server's order, with what's on now; callback(error, channels)
    function favoriteChannels(callback: var): void {
        __list(`/LiveTv/Channels?userId=${settings.userId}&isFavorite=true&addCurrentProgram=true&enableImageTypes=Primary&imageTypeLimit=1&fields=ChannelInfo`, callback);
    }

    // What the player may be sent as it is, and otherwise what the server should turn a channel into:
    // its own stream, with the picture and sound copied rather than made again when they fit
    readonly property var __liveProfile: ({
        MaxStreamingBitrate: 120000000,
        DirectPlayProfiles: [{ Type: "Video", Container: "ts,mpegts,hls,m3u8,mp4,mkv", VideoCodec: "h264,hevc,mpeg2video", AudioCodec: "aac,ac3,eac3,mp3,mp2" }],
        TranscodingProfiles: [{ Type: "Video", Container: "ts", Protocol: "hls", VideoCodec: "h264,hevc,mpeg2video", AudioCodec: "aac,ac3,eac3,mp3,mp2", Context: "Streaming", BreakOnNonKeyFrames: true }]
    })

    function __livePlaybackInfo(channelId: string, open: bool, callback: var): void {
        request("POST", `/Items/${channelId}/PlaybackInfo?userId=${settings.userId}`, {
            UserId: settings.userId,
            IsPlayback: true,
            AutoOpenLiveStream: open,
            MaxStreamingBitrate: __liveProfile.MaxStreamingBitrate,
            EnableDirectPlay: true,
            EnableDirectStream: true,
            EnableTranscoding: true,
            AllowVideoStreamCopy: true,
            AllowAudioStreamCopy: true,
            DeviceProfile: __liveProfile
        }, (error, info) => callback(error, info?.MediaSources?.[0] ?? null));
    }

    // The address to play a channel from; callback(error, address, liveStreamId). A channel with a web address,
    // as from an IPTV playlist, plays from it, so the player picks the best quality the channel offers (the
    // server's own stream takes the lowest, and takes seconds to open). Other channels play through the
    // server, which opens a stream that is closed with closeLiveStream(liveStreamId) when done.
    function liveStream(channelId: string, callback: var): void {
        __livePlaybackInfo(channelId, false, (error, source) => {
            if (!source) {
                callback(error.length > 0 ? error : i18n("The server has no stream for this channel."), "", "");
                return;
            }
            if (/^https?:\/\//i.test(source.Path ?? "")) {
                callback("", source.Path, "");
                return;
            }
            __livePlaybackInfo(channelId, true, (openError, opened) => {
                const liveStreamId = opened?.LiveStreamId ?? "";
                if (opened?.TranscodingUrl) {
                    callback("", settings.server + opened.TranscodingUrl, liveStreamId);
                } else if (opened && (opened.SupportsDirectStream || opened.SupportsDirectPlay)) {
                    callback("", `${settings.server}/Videos/${channelId}/stream?static=true&mediaSourceId=${opened.Id}&liveStreamId=${liveStreamId}&deviceId=${__deviceId()}&ApiKey=${settings.token}`, liveStreamId);
                } else {
                    closeLiveStream(liveStreamId);
                    callback(openError.length > 0 ? openError : i18n("The server couldn't open this channel."), "", "");
                }
            });
        });
    }

    // Lets the server close a stream it opened for a channel, so the tuner is free for others
    function closeLiveStream(liveStreamId: string): void {
        if (signedIn && liveStreamId.length > 0) {
            request("POST", `/LiveStreams/Close?liveStreamId=${encodeURIComponent(liveStreamId)}`, null, () => {});
        }
    }

    // A channel's address for the media controls: it's never played from, the player gets liveStream's
    function channelUrl(channel: var): url {
        return `jellyfin:${channel.Id}?media=video&title=${encodeURIComponent(channel.Name ?? "")}`;
    }

    // A poster for rows of tall cards: episodes and seasons show their series' poster when they have none
    function posterImage(item: var, maxHeight: int): string {
        if (item.Type === "Episode" && item.SeriesId && item.SeriesPrimaryImageTag) {
            return imageUrl(item.SeriesId, "Primary", maxHeight);
        }
        if (item.ImageTags?.Primary) {
            return imageUrl(item.Id, "Primary", maxHeight);
        }
        if (item.SeriesId) {
            return imageUrl(item.SeriesId, "Primary", maxHeight);
        }
        return itemImage(item, maxHeight);
    }

    // A wide picture for rows of 16:9 cards: an episode's own still, a film's backdrop
    function wideImage(item: var, maxHeight: int): string {
        if (item.Type === "Episode" && item.ImageTags?.Primary) {
            return imageUrl(item.Id, "Primary", maxHeight);
        }
        if (item.ImageTags?.Thumb) {
            return imageUrl(item.Id, "Thumb", maxHeight);
        }
        if (item.BackdropImageTags?.length > 0) {
            return imageUrl(item.Id, "Backdrop", maxHeight);
        }
        if (item.ParentThumbItemId) {
            return imageUrl(item.ParentThumbItemId, "Thumb", maxHeight);
        }
        if (item.ParentBackdropItemId) {
            return imageUrl(item.ParentBackdropItemId, "Backdrop", maxHeight);
        }
        return itemImage(item, maxHeight);
    }

    // The title of an item where its series isn't shown around it
    function fullTitle(item: var): string {
        return titleOf(itemUrl(item));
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
