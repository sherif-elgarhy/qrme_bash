# QRMe

**Terminal-native QR code generator and ad-hoc file / chat sharing — single bash script, busybox HTTP backend.**

By [Sherif ElGarhy](https://github.com/sherif-elgarhy). Pure bash, no Python, no `dialog`. Runs on **Termux**, Linux, and macOS.

---

## Why

If you live in a terminal (especially Termux on Android), you probably want to:

- Paste a WiFi / website / location / contact / event and get a scannable QR in one step
- Drop a file or folder and share it on your LAN via a short-lived HTTP server with a QR to open it
- Serve a PDF library with previews and per-file downloads
- Stand up a quick chat room on your network
- Optionally expose any of the above to the public internet via a Cloudflare tunnel

QRMe does all of the above from one `./qrme.sh` with no GUI and no cloud account.

---

## Features

### QR generation
- **WiFi** — SSID + WPA/WEP/open → scannable join code
- **Website** — any URL
- **Location** — Google Maps URL → geo QR
- **Clipboard** — arbitrary text
- **Contact** — vCard (.vcf), import existing or build inline
- **Event** — iCalendar (.ics), import existing or build inline
- **Social / Follow-me page** — grouped profiles with a generated landing page
- **Business card** — combined contact QR

### File & media sharing
- **Single file** — direct download URL + QR
- **Folder** — static HTML index + QR
- **PDF library** — dynamic index with per-file preview toggle, QR, password-protected
- **Smart recursive gallery** — image/video previews, zip bundles per directory
- **Share box** — drop files in a known folder, serve them immediately

### Network plumbing
- **LAN mode** — serves on your WiFi / hotspot IP
- **Public mode** — wraps the local server in a Cloudflare quick tunnel (`cloudflared`)
- **Server analytics** — per-log overview, top paths, top visitor IPs, status codes, method mix, hourly histogram
- **Unified server manager** — list, kill, or keep-alive any running QRMe server or tunnel

### Chat
- Simple HTTP-polling chat room served from any directory
- Persistent log with auto-rotation
- No WebSockets, no dependencies beyond busybox + bash

---

## Requirements

```
busybox qrencode flock ip lsof fuser cloudflared w3m zip pdfinfo
```

**Termux:**
```bash
pkg install busybox libqrencode util-linux iproute2 proot \
            cloudflared w3m zip poppler lsof
```

**Debian / Ubuntu:**
```bash
sudo apt install busybox qrencode util-linux iproute2 psmisc \
                 cloudflared w3m zip poppler-utils lsof
```

**macOS (Homebrew):**
```bash
brew install busybox qrencode flock iproute2mac psmisc \
             cloudflare/cloudflare/cloudflared w3m zip poppler lsof
```

The script's first run will check dependencies and offer to install the missing ones (Termux only).

---

## Install

```bash
git clone https://github.com/sherif-elgarhy/qrme_bash.git
cd qrme_bash
chmod +x qrme.sh
./qrme.sh
```

Or drop `qrme.sh` anywhere on your `$PATH` and run `qrme`.

---

## Usage

Launch `./qrme.sh` and pick a category from the main menu:

```
1️⃣   🔗  Connectivity & Networking
2️⃣   🪪  Personal & Identity
3️⃣   📤  Files & Media Sharing
4️⃣   🧰  Tools & Utilities
```

Each submenu uses a simple numbered list — `1..N` to pick, `0` to go back, `Q` to exit at the top level. No `dialog` dependency, no TUI weirdness.

Workspace lives under `~/QRMe/` (or `$SHARED/QRMe/` on Android) and is auto-organised by tool.

---

## Design notes

- **Pure bash.** No Python runtime anywhere. All dynamic servers are busybox httpd + small bash CGI scripts.
- **No `dialog`.** The UI layer is a small set of ANSI-coloured helpers (`ui_menu`, `ui_yesno`, `ui_inputbox`, `ui_fselect`, `ui_editbox`, `ui_msgbox`). Easy to read, easy to modify.
- **Busybox CGI for dynamic features.** The PDF server and file browser regenerate their listings on every request, so the tree is always current.
- **HTTP polling for chat.** WebSockets aren't feasible in pure bash — polling every 1.5 s is the pragmatic alternative and more than fast enough for a LAN chat room.
- **Simplifications (vs. earlier Python-backed versions).** File upload, ZIP-bundle download, typing indicators, and rate-limiting are intentionally dropped — they required non-trivial multipart / WebSocket handling that doesn't belong in a shell script.

---

## Project status

Single-file, single-author, actively used. Issues and PRs welcome. Distribution is deliberately one self-contained script — install is "copy one file."

---

## Licence

MIT. See `LICENSE`.
