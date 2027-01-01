# Folio for Mac

[Folio](https://github.com/spirosrap/folio), the self-hosted portfolio dashboard, as a Mac app: the same dashboard in a window of its own, with its server inside. There is nothing to start by hand and no browser tab to keep open.

![Folio in its Mac window, showing a made-up portfolio](docs/folio-mac.png)

It is the same Folio, not a rewrite. `Upstream/` holds Folio's `server.py`, `index.html` and `icon.svg` exactly as its own repository has them (`Upstream/SOURCE` names the commit, and the build stops if a file differs). The app runs that server as its child and shows that page. Every page, key and figure is Folio's own, so [Folio's README](https://github.com/spirosrap/folio#readme) is the description of what the app does. This repository holds only what a Mac needs around it.

## What the Mac adds

- A window whose frame takes the page's colour, and follows the page's light or dark theme (or the Mac's, while the page is set to follow the system)
- A **Go** menu with Folio's pages (`⌘1` to `⌘9` for the first nine), built from the page's own tabs, so a new Folio page appears there by itself. Folio's own keys work as everywhere: `O`, `J`, `X` and the rest, `⌘K` or `/` for the search
- **View** menu: zoom the page (`⌘+`, `⌘-`, `⌘0`), reload it (`⌘R`), full screen
- Price alerts arrive as Mac notifications, and clicking one opens Folio at that note (from Folio 19.0). The Mac asks whether Folio may show them when the first alert fires
- The exports and the journey's picture are saved through a save panel; a broker's screenshot is chosen in an open panel, dropped on the window or pasted
- Links to news and to a company's site open in your browser
- The wall display (`F`) fills the screen and keeps it awake
- **Folio › Show Data Folder** and **Show Log**

Closing the window leaves Folio running in the Dock: it goes on recording the portfolio's value and watching your alerts, as the Linux service does. `⌘Q` quits it and stops its server.

## Install

You need macOS 13 or later and Apple's developer tools (Xcode, or `xcode-select --install` for the command line tools). They build the app, and they bring the Python that Folio's server runs on. Any Python from 3.9 works; the app uses the newest it finds, so a newer one from Homebrew is picked up by itself.

```sh
git clone https://github.com/spirosrap/folio-macos
cd folio-macos
zsh Scripts/install.sh --open
```

This builds `Folio.app` and puts it in `/Applications`. The app is signed for the Mac that built it, so build it on the Mac that will run it. Then use **+ Trade** to record your first deposit and buy.

## Your data

Everything is kept in `~/Library/Application Support/Folio/`: the ledger `portfolio.json` and, beside it, the same files the Linux version keeps in its `data/` folder (Folio's README lists them). **Folio › Show Data Folder** opens it. Nothing is written inside the app.

To move a ledger over from the Linux version, quit Folio and copy the files from its `data/` folder into that folder. The two are then separate copies: what you record on one computer is not on the other, unless this Folio follows the other one (below).

Older trading from a broker's statement is brought in as on Linux, with the app's copy of the server:

```sh
FOLIO_DATA=~/Library/Application\ Support/Folio/portfolio.json \
  python3 /Applications/Folio.app/Contents/Resources/folio/server.py --import-revolut statement.csv
```

## Following another Folio

If you record your trades in a Folio on another computer (the Linux one, say), the Mac app can keep a copy of that one's data, so that both show the same portfolio:

```sh
defaults write com.spiros.folio follow "laptop:folio/data"
```

`laptop` is the other computer as `ssh` knows it, and it must let this Mac in with a key, without asking for a password. `folio/data` is the folder there that holds `portfolio.json`. A folder on this Mac works as well, such as one on a shared disk.

Folio reads that folder on launch and checks for changes every five minutes, even when the window is minimized. Closing the window pauses automatic fetches. Bringing Folio to the front or reopening it from the Dock also checks for changes if a fetch is due. **Folio › Fetch Ledger Now** does the same when asked, and the line above it says when the last fetch was. The other Folio is only ever read. Nothing is sent to it.

The first fetch brings over the inbox and its settings. After that, new notices still arrive, but anything you read or clear on the Mac stays read or cleared here. You can change notification settings on the Mac independently. For desktop alerts, open the bell, choose **Settings** and select **Also show these as desktop notifications**. Allow notifications for Folio in macOS **System Settings → Notifications**.

So the other Folio is the place to record. An entry recorded on the Mac is replaced at the next fetch. When that happens Folio says so and keeps the ledger as it was in the `backups` folder. If the other computer cannot be reached when Folio opens, it opens with the copy from the last fetch and says so.

The devices paired with the other Folio (its `devices.json`) are not copied. Who may open a Folio is decided on the computer it runs on, so a phone is paired with the Folio where trades are recorded. **Settings › Phones and other devices** on the Mac does that for you: it lists the other Folio's devices and makes its pairing code, over the same SSH connection, by asking the other computer's Folio on its own port (8791, or `follow_port`).

`defaults delete com.spiros.folio follow` stops following and leaves the data as it is.

## Settings

Open **Folio → Settings…** (`⌘,`) for the AI provider, theme, accent and wall display. Advanced settings can be changed in Terminal and take effect when Folio opens. For example, this sets the port to 8800.

```sh
defaults write com.spiros.folio port 8800
```

| Key | Default | Meaning |
|---|---|---|
| `port` | `8791` | The port the server listens on. If another program holds it, Folio takes the next free one |
| `host` | `127.0.0.1` | Who can reach the server: this Mac only. With `0.0.0.0`, a phone or another computer can open Folio at `http://<this Mac>:8791` once it is paired in **Settings › Phones and other devices** |
| `data` | `~/Library/Application Support/Folio/portfolio.json` | Where the ledger is |
| `follow` | none | Another Folio's data folder to keep a copy of (see above) |
| `follow_port` | `8791` | The port the followed Folio listens on, for pairing devices with it |
| `python` | the newest Python 3 found | The Python that runs the server |
| `claude` | `claude`, as your login shell finds it | The Claude Code command |
| `model` | Folio's own choice | The model Claude Code is asked for |
| `inspect` | off | `-bool YES` lets Safari's Web Inspector look into the page |

`defaults delete com.spiros.folio <key>` puts a setting back. The environment variables Folio reads on Linux (`FOLIO_PORT`, `FOLIO_HOST`, `FOLIO_DATA`, `FOLIO_PAIR_VIA`, `FOLIO_CLAUDE`, `FOLIO_CLAUDE_MODEL`, `FOLIO_CODEX`, `FOLIO_CODEX_MODEL`) win over these when the app is started with them, as does `FOLIO_FOLLOW`.

## AI provider

Choose **Claude** or **Codex** in Settings. Folio shows the model and checks the local sign-in for each installed CLI. New requests use the selected provider, including questions, analyses and screenshot imports. The requested data goes to Anthropic or OpenAI respectively. Failed requests stay with that provider. If you switch, automatic lessons and Next updates for the previous provider pause until you switch back or enable them for the new provider.

This Mac keeps its choice in `ai-provider` beside the ledger. Following another computer leaves that choice alone. A sync keeps newer local AI results, including a Next analysis and its follow-ups, and imports newer results from the source. Trades still follow the source ledger. The Mac uses its own [Claude Code](https://claude.com/claude-code) or [Codex CLI](https://developers.openai.com/codex/noninteractive/) sign-in. Claude defaults to Opus 5.5. Codex uses the top-level model in its configuration or its CLI default. The rest of Folio works without either CLI.

## How it differs from the Linux version

Folio's files are the same; three things around them are not.

- **Who can reach it.** On Linux the server listens on every network interface unless told otherwise. The Mac app keeps it to this Mac unless `host` is set.
- **Notifications.** The server announces an alert by running `notify-send`. The app puts a small program of that name in the server's path (`Support/notify-send`), which hands the title, the text and the note's link (the hint `x-folio-link`, `#/inbox/<id>`) to the app, and the app shows them; clicking one opens the page at that note.
- **Stopping.** On Linux systemd keeps the server running. Here the server belongs to the app: `Support/launch.py` starts it and stops it if the app is gone, even after a crash or a force quit.

The page itself is not changed in any way: `Support/bridge.js` only tells the app what the window needs to know (the page's colours, its list of pages, when the wall display is on).

## A new version of Folio

```sh
sh Scripts/sync_folio.sh        # from ../folio if it is there, else the newest from GitHub
zsh Scripts/check.sh
zsh Scripts/install.sh
```

`sync_folio.sh` copies Folio's three files into `Upstream/` and records their commit. The app's version is Folio's version.

## Checking it

`zsh Scripts/check.sh` opens the built app off the screen on a made-up ledger (`Tests/demo-ledger.json`), opens every page, presses keys, switches the theme and saves an export, and fails if anything goes wrong in the page. It uses the app's own `--drive` mode, which carries out a list of steps in the page and reports each as a line of JSON (`Sources/Folio/Driver.swift` describes the steps). It needs the network, since prices come from Yahoo.

`sh Tests/server.sh dist/Folio.app` checks, without network or screen, that the server starts the way the app starts it and stops when its parent is gone.

`zsh Tests/follow.sh` checks following another Folio with the window visible and minimized, using made-up ledgers in a temporary folder.

Compile and run the offline AI history checks with `swiftc Sources/Folio/AIHistory.swift Tests/ai-history.swift -o .build/test-ai && .build/test-ai` after building the app.

`python3 Tests/inbox.py dist/Folio.app` checks the bell, Clear and new notices across fetches and relaunch with two temporary folders.

## What is where

| | |
|---|---|
| `Upstream/` | Folio itself, unchanged |
| `Sources/Folio/` | The app: `FolioServer` runs the server, `MainWindow` shows the page, `Notifier` shows alerts, `Follow` keeps a copy of another Folio's data, `AppDelegate` holds the menus, `Driver` is the checking mode |
| `Support/` | What goes into the app beside Folio: `launch.py`, `notify-send`, `bridge.js` |
| `Scripts/` | `build_app.sh`, `install.sh`, `sync_folio.sh`, `check.sh`, `make_icon.swift` |
| `Tests/` | The steps and the made-up ledger for `check.sh`, `server.sh` and `follow.sh` |

The log is `~/Library/Logs/Folio/folio.log`: what the server prints and anything that goes wrong in the page.

## Licence

MIT, as Folio.
