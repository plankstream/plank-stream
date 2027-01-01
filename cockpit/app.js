// SPDX-FileCopyrightText: 2026 Plank Stream contributors
// SPDX-License-Identifier: GPL-2.0-or-later

// The Cockpit page: Plank Stream on the TV, for the user signed in to Cockpit.
//
// - Opening, closing and restarting it, through io.github.plankstream.PlankStream on the user's session
//   bus (older versions without it are closed with SIGTERM, which quits them properly too).
// - What's playing, through the desktop's media controls (MPRIS) that the player offers while it's open.
// - Signing in to the media server, the way the app does it; only the token the server gives is kept,
//   never the password.
// - Its settings, in ~/.config/github.com/plank-stream.conf. The app reads them when it opens, so a
//   change applies the next time, or at once after a restart.

"use strict";

const $ = selector => document.querySelector(selector);

const Service = "io.github.plankstream.PlankStream";
const Mpris = "org.mpris.MediaPlayer2.plankstream";
const MprisPath = "/org/mpris/MediaPlayer2";
const PlayerInterface = "org.mpris.MediaPlayer2.Player";
// Qt keeps the group named General as [%General]
const General = "%General";

let user = null;
let hostName = "";
let appVersion = "";
let settingsFile = null;
let settings = null;    // { section: { key: raw value } }, as the file has them
let userEnviron = [];
let running = false;        // Plank Stream is open
let remoteService = false;  // and it has the service for closing and restarting
let changedWhileOpen = false;  // settings or sign-in changed since it opened
let pollTimer = null;
const artCache = new Map();  // art address → data: URL

// Light or dark, as Cockpit's own setting says
function applyTheme() {
    const style = localStorage.getItem("shell:style") || "auto";
    const dark = style === "dark" ||
        (style === "auto" && window.matchMedia("(prefers-color-scheme: dark)").matches);
    document.documentElement.classList.toggle("dark", dark);
}
applyTheme();
window.addEventListener("storage", event => { if (event.key === "shell:style") applyTheme(); });
window.matchMedia("(prefers-color-scheme: dark)").addEventListener("change", applyTheme);

// --- The settings file ---------------------------------------------------------------------------

// The INI file Qt writes: [Section] then Key=value lines
function parseIni(text) {
    const sections = {};
    let current = null;
    for (const raw of (text || "").split("\n")) {
        const line = raw.trim();
        if (line.length === 0 || line.startsWith(";") || line.startsWith("#")) continue;
        const header = line.match(/^\[(.+)\]$/);
        if (header) {
            current = sections[header[1]] = sections[header[1]] || {};
        } else if (current && line.includes("=")) {
            const at = line.indexOf("=");
            current[line.slice(0, at).trim()] = line.slice(at + 1).trim();
        }
    }
    return sections;
}

function writeIni(sections) {
    return Object.entries(sections)
        .map(([name, keys]) => `[${name}]\n` + Object.entries(keys).map(([key, value]) => `${key}=${value}\n`).join(""))
        .join("\n");
}

// A text as Qt reads it back as one text: quoted when it has anything Qt would take apart
function qtText(text) {
    text = String(text);
    if (text.length > 0 && !/[,;="\\]|^\s|\s$|^@/.test(text)) return text;
    return `"${text.replace(/\\/g, "\\\\").replace(/"/g, '\\"')}"`;
}

// A text as Qt wrote it
function readQtText(raw) {
    if (raw === undefined) return undefined;
    if (raw.startsWith('"') && raw.endsWith('"') && raw.length >= 2) {
        return raw.slice(1, -1).replace(/\\(.)/g, "$1");
    }
    return raw;
}

function value(section, key, fallback) {
    const found = readQtText(settings[section]?.[key]);
    return found === undefined ? fallback : found;
}

function flag(key, fallback) {
    return value(General, key, fallback ? "true" : "false") === "true";
}

function number(key, fallback) {
    const found = parseInt(value(General, key, String(fallback)), 10);
    return Number.isNaN(found) ? fallback : found;
}

// Saves choices, keeping everything else in the file as it is; null takes a key away
async function saveMany(section, values, { quiet = false } = {}) {
    try {
        await cockpit.spawn(["mkdir", "-p", `${user.home}/.config/github.com`]);
        settings = parseIni(await settingsFile.read());
        const keys = Object.assign({}, settings[section]);
        for (const [key, newValue] of Object.entries(values)) {
            if (newValue === null) delete keys[key];
            else keys[key] = typeof newValue === "string" ? qtText(newValue) : String(newValue);
        }
        settings[section] = keys;
        await settingsFile.replace(writeIni(settings));
        if (running) changedWhileOpen = true;
        if (!quiet) {
            showAlert(running ? "Saved. Plank Stream is open, so it applies after a restart, or the next time it opens."
                : "Saved. It applies the next time Plank Stream opens.", "success");
            setTimeout(() => { if ($("#alert").classList.contains("success")) $("#alert").hidden = true; }, 4000);
        }
        return true;
    } catch (ex) {
        showAlert(`Couldn't save: ${ex.message || ex}`);
        return false;
    }
}

// --- The user's session --------------------------------------------------------------------------

async function inSession(args) {
    return cockpit.spawn(args, { err: "message", environ: userEnviron });
}

async function checkRunning() {
    try {
        await inSession(["busctl", "--user", "--no-pager", "status", Service]);
        running = true;
        remoteService = true;
        return;
    } catch {
        remoteService = false;
    }
    try {
        await cockpit.spawn(["pgrep", "-u", String(user.id), "-x", "plank-stream"], { err: "ignore" });
        running = true;
    } catch {
        running = false;
    }
    if (!running) changedWhileOpen = false;
}

async function waitUntil(condition, seconds) {
    for (let i = 0; i < seconds * 4; ++i) {
        await checkRunning();
        if (condition()) return true;
        await new Promise(resolve => setTimeout(resolve, 250));
    }
    return false;
}

async function openApp() {
    try {
        // Through the user's service manager, so it gets the desktop session's surroundings
        await inSession(["systemd-run", "--user", "--collect", "--quiet", "--", "plank-stream"]);
        await waitUntil(() => running, 10);
        showAlert(running ? "Plank Stream is open on the TV." : "Plank Stream didn't open. Is someone signed in to the TV?",
                  running ? "success" : "warning");
    } catch (ex) {
        showAlert(`Couldn't open Plank Stream: ${ex.message || ex}`);
    }
    await render();
}

async function closeApp() {
    try {
        if (remoteService) {
            await inSession(["busctl", "--user", "call", Service, "/PlankStream", Service, "Quit"]);
        } else {
            await cockpit.spawn(["pkill", "-TERM", "-u", String(user.id), "-x", "plank-stream"], { err: "message" });
        }
        await waitUntil(() => !running, 10);
        showAlert(running ? "Plank Stream is still open." : "Plank Stream is closed.", running ? "warning" : "success");
    } catch (ex) {
        showAlert(`Couldn't close Plank Stream: ${ex.message || ex}`);
    }
    await render();
}

async function restartApp() {
    try {
        if (remoteService) {
            await inSession(["busctl", "--user", "call", Service, "/PlankStream", Service, "Restart"]);
            // Gone, then back
            await new Promise(resolve => setTimeout(resolve, 1500));
            await waitUntil(() => running, 10);
            changedWhileOpen = false;
            showAlert(running ? "Plank Stream has started again." : "Plank Stream didn't start again. Open it from here or the TV.",
                      running ? "success" : "warning");
            await render();
        } else {
            await closeApp();
            if (!running) await openApp();
        }
    } catch (ex) {
        showAlert(`Couldn't restart Plank Stream: ${ex.message || ex}`);
        await render();
    }
}

// --- Now playing ---------------------------------------------------------------------------------

// busctl's JSON for a D-Bus value, as plain values
function plain(item) {
    if (item === null || typeof item !== "object" || !("data" in item)) return item;
    const data = item.data;
    if (item.type === "a{sv}") {
        return Object.fromEntries(Object.entries(data).map(([key, inner]) => [key, plain(inner)]));
    }
    return data;
}

async function playerState() {
    try {
        const out = await inSession(["busctl", "--user", "--json=short", "get-property", Mpris, MprisPath, PlayerInterface,
                                     "PlaybackStatus", "Metadata", "Position", "CanGoNext", "CanGoPrevious", "CanSeek"]);
        const [status, metadata, position, canNext, canPrevious, canSeek] =
            out.split("\n").filter(line => line.trim().length > 0).map(line => plain(JSON.parse(line)));
        return { status, metadata: metadata || {}, position: Number(position) || 0, canNext, canPrevious, canSeek };
    } catch {
        return null;
    }
}

async function player(method, ...args) {
    try {
        // After --, so a backwards seek isn't read as an option
        await inSession(["busctl", "--user", "call", "--", Mpris, MprisPath, PlayerInterface, method, ...args]);
        setTimeout(refreshPlaying, 300);
    } catch (ex) {
        showAlert(`The player didn't answer: ${ex.message || ex}`);
    }
}

// The cover or poster, as a data: address, as the page can't load pictures from elsewhere
async function artData(address) {
    if (!address) return "";
    if (artCache.has(address)) return artCache.get(address);
    let data = "";
    try {
        let base64;
        if (address.startsWith("file://")) {
            base64 = await cockpit.spawn(["base64", "-w0", decodeURIComponent(address.slice(7))], { err: "ignore" });
        } else if (/^https?:\/\//.test(address)) {
            base64 = await cockpit.spawn(["sh", "-c", 'curl -fsL --max-time 8 "$1" | base64 -w0', "-", address], { err: "ignore" });
        }
        if (base64 && base64.trim().length > 0) data = `data:image/jpeg;base64,${base64.trim()}`;
    } catch {
        data = "";
    }
    artCache.set(address, data);
    return data;
}

function time(microseconds) {
    const total = Math.max(0, Math.round(microseconds / 1e6));
    const h = Math.floor(total / 3600);
    const m = Math.floor((total % 3600) / 60);
    const s = String(total % 60).padStart(2, "0");
    return h > 0 ? `${h}:${String(m).padStart(2, "0")}:${s}` : `${m}:${s}`;
}

async function refreshPlaying() {
    const state = running ? await playerState() : null;
    const card = $("#playing-card");
    if (!state || !state.metadata["xesam:title"]) {
        card.hidden = !running;
        $("#playing").replaceChildren(element("p", { class: "muted" }, "Nothing is playing."));
        return;
    }
    card.hidden = false;
    const meta = state.metadata;
    const length = Number(meta["mpris:length"]) || 0;
    const artist = Array.isArray(meta["xesam:artist"]) ? meta["xesam:artist"].join(", ") : (meta["xesam:artist"] || "");
    const art = await artData(meta["mpris:artUrl"]);
    const playing = state.status === "Playing";

    $("#playing").replaceChildren(
        element("div", { class: "playing" },
            art ? element("img", { class: "art", src: art, alt: "" }) : element("div", { class: "art" }),
            element("div", { class: "what" },
                element("div", { class: "title" }, meta["xesam:title"]),
                artist ? element("div", { class: "muted" }, artist) : null,
                length > 0 ? element("div", { class: "progress" },
                    element("div", { style: `width: ${Math.min(100, state.position / length * 100)}%` })) : null,
                element("div", { class: "muted small" },
                    playing ? "Playing" : state.status === "Paused" ? "Paused" : state.status,
                    length > 0 ? ` · ${time(state.position)} of ${time(length)}` : ""))),
        element("div", { class: "transport" },
            element("button", { class: "btn", disabled: !state.canPrevious, onclick: () => player("Previous") }, "⏮ Previous"),
            element("button", { class: "btn", disabled: !state.canSeek, onclick: () => player("Seek", "x", "-10000000") }, "↺ 10 s"),
            element("button", { class: "btn primary", onclick: () => player("PlayPause") }, playing ? "⏸ Pause" : "▶ Play"),
            element("button", { class: "btn", disabled: !state.canSeek, onclick: () => player("Seek", "x", "30000000") }, "30 s ↻"),
            element("button", { class: "btn", disabled: !state.canNext, onclick: () => player("Next") }, "Next ⏭")));
}

// --- The media server ----------------------------------------------------------------------------

function normalizeServer(text) {
    let address = text.trim().replace(/\/+$/, "");
    if (address.length > 0 && !/^https?:\/\//i.test(address)) address = "http://" + address;
    return address;
}

function deviceId() {
    let id = value("Jellyfin", "deviceId", "");
    if (!id) {
        const bytes = new Uint8Array(16);
        crypto.getRandomValues(bytes);
        id = Array.from(bytes, b => b.toString(16).padStart(2, "0")).join("");
    }
    return id;
}

// Like the app's own requests, so the server lists the TV as Plank Stream
function authorization(id, token = "") {
    const quote = text => `"${String(text).replace(/"/g, "")}"`;
    const device = hostName ? `Plank Stream - ${hostName}` : "Plank Stream";
    let header = `MediaBrowser Client=${quote("Plank Stream")}, Device=${quote(device)}, DeviceId=${quote(id)}, Version=${quote(appVersion || "1.0")}`;
    if (token) header += `, Token=${quote(token)}`;
    return header;
}

function serverClient(address) {
    const url = new URL(address);
    const tls = url.protocol === "https:";
    const options = { address: url.hostname, port: Number(url.port) || (tls ? 443 : 80) };
    if (tls) options.tls = {};
    return { http: cockpit.http(options), base: url.pathname.replace(/\/+$/, "") };
}

async function signIn(serverText, userName, password) {
    const address = normalizeServer(serverText);
    if (!address) {
        showAlert("Type the server's address, such as 192.168.1.11:8096.", "warning");
        return;
    }
    let client;
    try {
        client = serverClient(address);
    } catch {
        showAlert(`${serverText} isn't an address.`, "warning");
        return;
    }
    const id = deviceId();
    let result;
    try {
        const body = await client.http.post(`${client.base}/Users/AuthenticateByName`,
                                            JSON.stringify({ Username: userName, Pw: password }),
                                            { "Content-Type": "application/json", Authorization: authorization(id) });
        result = JSON.parse(body);
    } catch (ex) {
        const status = ex.status || 0;
        showAlert(status === 401 ? "The user name or password is wrong."
            : status > 0 ? `The server answered with an error (${status}).`
            : "Can't reach the server. Check the address and that the server is running.", "warning");
        return;
    }
    if (!result?.AccessToken || !result?.User?.Id) {
        showAlert("This doesn't look like a Jellyfin server.", "warning");
        return;
    }
    let serverName = "";
    try {
        serverName = JSON.parse(await client.http.get(`${client.base}/System/Info/Public`))?.ServerName || "";
    } catch {
        serverName = "";
    }
    const saved = await saveMany("Jellyfin", {
        server: address,
        serverName,
        userId: result.User.Id,
        userName: result.User.Name || userName,
        token: result.AccessToken,
        deviceId: id,
    }, { quiet: true });
    if (saved) {
        showAlert(running ? `Signed in to ${serverName || address}. Restart Plank Stream to use it now.`
            : `Signed in to ${serverName || address}.`, "success");
    }
    await render();
}

async function signOut() {
    const address = value("Jellyfin", "server", "");
    const token = value("Jellyfin", "token", "");
    // The server forgets the token too, when it can be reached
    if (address && token) {
        try {
            const client = serverClient(address);
            await client.http.post(`${client.base}/Sessions/Logout`, "", { Authorization: authorization(deviceId(), token) });
        } catch {
            // Signed out here anyway
        }
    }
    const saved = await saveMany("Jellyfin", { token: "", userId: "", userName: "" }, { quiet: true });
    if (saved) showAlert(running ? "Signed out. Restart Plank Stream for it to notice." : "Signed out.", "success");
    await render();
}

// --- Showing -------------------------------------------------------------------------------------

function element(tag, attributes = {}, ...children) {
    const node = document.createElement(tag);
    for (const [key, attribute] of Object.entries(attributes)) {
        if (key === "class") node.className = attribute;
        else if (key.startsWith("on")) node.addEventListener(key.slice(2), attribute);
        else if (attribute === true) node.setAttribute(key, "");
        else if (attribute !== false && attribute !== null && attribute !== undefined) node.setAttribute(key, attribute);
    }
    for (const child of children.flat()) {
        if (child !== null && child !== undefined && child !== false)
            node.append(child instanceof Node ? child : document.createTextNode(String(child)));
    }
    return node;
}

function rowText(title, description) {
    return element("span", { class: "row-text" },
        element("span", { class: "row-title" }, title),
        description ? element("span", { class: "muted small" }, description) : null);
}

function switchRow({ title, description = "", checked, onChange }) {
    const input = element("input", { type: "checkbox", class: "switch" });
    input.checked = checked;
    input.addEventListener("change", () => onChange(input.checked));
    return element("label", { class: "row" }, rowText(title, description), input);
}

function selectRow({ title, description = "", options, selected, onChange }) {
    const select = element("select", { class: "filter narrow" },
        options.map(([optionValue, label]) => element("option", { value: optionValue, selected: String(optionValue) === String(selected) }, label)));
    select.addEventListener("change", () => onChange(select.value));
    return element("div", { class: "row" }, rowText(title, description), select);
}

function showAlert(text, kind = "danger") {
    $("#alert").className = `alert ${kind}`;
    $("#alert-text").textContent = text;
    $("#alert").hidden = false;
}

function renderApp() {
    const buttons = running
        ? [element("button", { class: "btn", onclick: restartApp }, "Restart"),
           element("button", { class: "btn danger-outline", onclick: closeApp }, "Close")]
        : [element("button", { class: "btn primary", onclick: openApp }, "Open")];
    $("#app").replaceChildren(
        element("div", { class: "row" },
            rowText(running ? "Plank Stream is open" : "Plank Stream isn't open",
                    running ? (changedWhileOpen ? "Settings have changed since it opened: restart it to use them. A restart stops what's playing."
                        : "Closing it works like quitting on the TV; restarting opens it again")
                        : "Opening it here shows it on the TV"),
            element("span", { class: "toolbar" }, ...buttons)));
}

function renderServer() {
    const server = value("Jellyfin", "server", "");
    const token = value("Jellyfin", "token", "");
    const signedIn = server.length > 0 && token.length > 0 && value("Jellyfin", "userId", "").length > 0;
    if (signedIn) {
        const name = value("Jellyfin", "serverName", "");
        $("#server").replaceChildren(
            element("div", { class: "row" },
                rowText(`Signed in to ${name || server}`, `${name ? server + " · " : ""}as ${value("Jellyfin", "userName", "?")}`),
                element("button", { class: "btn danger-outline", onclick: signOut }, "Sign out")));
        return;
    }
    const serverInput = element("input", { class: "filter", type: "text", value: server, placeholder: "192.168.1.11:8096", autocomplete: "off" });
    const userInput = element("input", { class: "filter", type: "text", value: value("Jellyfin", "userName", ""), autocomplete: "username" });
    const passwordInput = element("input", { class: "filter", type: "password", autocomplete: "current-password" });
    const button = element("button", { class: "btn primary" }, "Sign in");
    const submit = async event => {
        event.preventDefault();
        button.disabled = true;
        button.textContent = "Signing in…";
        await signIn(serverInput.value, userInput.value.trim(), passwordInput.value);
        button.disabled = false;
        button.textContent = "Sign in";
    };
    $("#server").replaceChildren(
        element("div", { class: "row" }, rowText("Not signed in",
            "Sign in to your Jellyfin server to play from it on the TV. The password goes only to the server; Plank Stream keeps the token it gives.")),
        element("form", { class: "signin", onsubmit: submit },
            element("label", {}, "Server"), serverInput,
            element("label", {}, "User name"), userInput,
            element("label", {}, "Password"), passwordInput,
            element("span", {}), element("span", {}, button)));
}

function renderSettings() {
    const save = (key, newValue) => saveMany(General, { [key]: newValue }).then(renderApp);
    const minutes = m => m === 0 ? "Never" : m === 1 ? "1 minute" : `${m} minutes`;
    const seconds = s => s === 0 ? "Off" : `${s} seconds`;
    const showLibrary = flag("showLibrary", true);
    $("#settings").replaceChildren(
        selectRow({ title: "Buffer ahead", description: "How much of a media server's video is read ahead, so a busy server doesn't pause the picture",
                    options: [0, 10, 30, 60].map(s => [s, seconds(s)]), selected: number("bufferSeconds", 30),
                    onChange: s => save("bufferSeconds", Number(s)) }),
        switchRow({ title: "Show Library", description: "The tab for files on the TV itself; off for a TV that only plays from a media server",
                    checked: showLibrary, onChange: on => save("showLibrary", on).then(renderSettings) }),
        switchRow({ title: "Show Favorites", description: "A row of the media server's favorites on Home",
                    checked: flag("showFavorites", true), onChange: on => save("showFavorites", on) }),
        selectRow({ title: "Start on", description: "The tab Plank Stream opens on",
                    options: [["last", "Last tab used"], ["home", "Home"], ...(showLibrary ? [["library", "Library"]] : []), ["mediaServer", "Media Server"]],
                    selected: value(General, "startTab", "home"), onChange: t => save("startTab", t) }),
        selectRow({ title: "Screen saver", description: "Plank Stream's own, while it's open and nothing is pressed",
                    options: [0, 1, 5, 10].map(m => [m, minutes(m)]), selected: number("screenSaverMinutes", 5),
                    onChange: m => save("screenSaverMinutes", Number(m)) }),
        selectRow({ title: "Screen saver shows", options: [["scenes", "Animated scenes"], ["pictures", "Your pictures"], ["both", "Both, taking turns"]],
                    selected: value(General, "screenSaverShows", "scenes"), onChange: s => save("screenSaverShows", s) }),
        switchRow({ title: "Match the video's frame rate", description: "Switches the TV to 24 Hz for films and so on; it's black for a moment at each switch",
                    checked: flag("matchFrameRate", false), onChange: on => save("matchFrameRate", on) }),
        switchRow({ title: "Surround sound to a soundbar or receiver", description: "Dolby and DTS sound goes to it untouched",
                    checked: flag("passthrough", false), onChange: on => save("passthrough", on) }),
        switchRow({ title: "Ask before closing", description: "Back on the tab bar asks first; off closes it at once",
                    checked: flag("confirmQuit", true), onChange: on => save("confirmQuit", on) }));
}

async function render() {
    await checkRunning();
    renderApp();
    renderServer();
    renderSettings();
    await refreshPlaying();
}

// While the page shows: what's playing every two seconds, and whether it's open every ten
function startPolling() {
    if (pollTimer) clearInterval(pollTimer);
    let tick = 0;
    pollTimer = setInterval(async () => {
        if (document.hidden) return;
        if (++tick % 5 === 0) {
            const wasRunning = running;
            await checkRunning();
            if (wasRunning !== running) renderApp();
        }
        if (running) await refreshPlaying();
        else $("#playing-card").hidden = true;
    }, 2000);
}

async function load() {
    $("#loading").hidden = false;
    $("#content").hidden = true;
    try {
        user = await cockpit.user();
        $("#user").textContent = user.name;
        const runtime = `/run/user/${user.id}`;
        userEnviron = [`XDG_RUNTIME_DIR=${runtime}`, `DBUS_SESSION_BUS_ADDRESS=unix:path=${runtime}/bus`];
        hostName = (await cockpit.spawn(["hostname"], { err: "ignore" }).catch(() => "")).trim();
        // rpm fails when it isn't installed from a package, such as a build of one's own
        appVersion = (await cockpit.spawn(["rpm", "-q", "--qf", "%{VERSION}", "plank-stream"], { err: "ignore" })
            .catch(() => "")).trim().replace(/\+.*/, "");
        if (settingsFile) settingsFile.close();
        settingsFile = cockpit.file(`${user.home}/.config/github.com/plank-stream.conf`);
        settings = parseIni(await settingsFile.read());
        await render();
        $("#content").hidden = false;
        startPolling();
    } catch (ex) {
        showAlert(String(ex.message || ex.problem || ex));
    } finally {
        $("#loading").hidden = true;
    }
}

$("#reload").addEventListener("click", load);
$("#alert-close").addEventListener("click", () => { $("#alert").hidden = true; });
load();
