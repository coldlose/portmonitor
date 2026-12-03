# PortMonitor

A tiny native macOS menu bar app that shows **only your local dev servers** — the ports opened by `node`, `python`, `vite`, `rails`, Docker containers, `kubectl port-forward` and friends — and lets you open, copy or kill them in one click.

No system daemons, no Chrome/Slack/Spotify helper ports. Just the stuff you started.

[한국어 README](README.ko.md)

<img src="docs/screenshot.png" width="314" alt="PortMonitor menu">

The menu bar shows a server icon and the number of dev ports.

Hover a server to see its details and actions:

```
PID 48213
~/code/dashboard
node ~/code/dashboard/node_modules/.bin/next
Uptime 2h 14m · Memory 182 MB
Exposed to network (0.0.0.0)
──────────────────────────────────────
Open in Browser
Copy URL
Copy LAN URL (http://192.168.1.5:3000)
Open in Cursor
Show in Finder
──────────────────────────────────────
Kill Process
```

Servers from the same repo — and its Docker Compose containers — are grouped (here `shop`):

```
5173   vite (apps/web)                ›
8000   uvicorn (apps/api)             ›
5432   postgres (postgres:16-alpine)  ›
──────────────────────────────────────
Open in Cursor
Show in Finder
──────────────────────────────────────
Stop All
```

Hold **⌥ Option** while the menu is open and every row turns into a one‑click **Kill** / **Stop**.

## Features

- **Dev servers only.** Allow-list of runtimes (node, deno, bun, python, ruby, php, java, go, dotnet, postgres, redis, mysql, nginx, …). Executables inside other `.app` bundles (Electron apps, Chrome, etc.) and macOS services like ControlCenter/AirPlay (port 5000/7000) are hidden.
- **Readable names.** `node` running Vite shows as `vite`, `python -m uvicorn` as `uvicorn`, and each row shows the **project folder** it was started from.
- **Projects are grouped.** Servers from the same git repo (e.g. a monorepo's `apps/web` + `apps/api`) and Docker Compose projects collapse into one row with a submenu. Compose containers are merged with the repo's own servers.
- **Containers.** Docker Desktop, OrbStack, Colima, Rancher Desktop (via the `docker` CLI) and Podman. Stopping a container uses `docker stop`, never kills the Docker engine.
- **Homebrew services.** `postgres`, `redis`, … started with `brew services` are stopped with `brew services stop` (killing them would just get them restarted by launchd).
- **Tunnels.** `kubectl port-forward` (shows `svc/api · namespace`), SSH tunnels (`→ db.internal:5432 via bastion`), ngrok and cloudflared quick tunnels — with the **public URL** attached to the local port it exposes.
- **Per-port actions.** Open in browser, copy `localhost` URL, copy **LAN URL** for testing on your phone (only when the server listens on `0.0.0.0`), copy public tunnel URL, open the project in your editor (Cursor, VS Code, Windsurf, Zed, … auto-detected), reveal in Finder.
- **Details at a glance.** The top of each submenu shows PID, working directory, full command, uptime, memory, and whether the port is exposed to your network.
- **Forgotten servers.** Servers whose terminal was closed (orphaned) or that have been running longer than 24 h are listed under *Clean Up Forgotten Servers* with a *Kill All* button.
- **Exit notifications** (opt-in). Get notified when a server stops without you stopping it.
- **Launch at login**, English / Korean UI (follows system language).
- **Zero dependencies.** Plain Swift + AppKit, built with `swiftc`. No Xcode project.

## Install

### Download

Download `PortMonitor-x.y.z.dmg` from [Releases](https://github.com/coldlose/portmonitor/releases), open it, and drag **PortMonitor** onto the **Applications** folder. (A `.zip` of the same app is attached too.)

The app is ad-hoc signed, not notarized. On first launch macOS will block it; either right-click → **Open**, allow it in **System Settings → Privacy & Security**, or run:

```sh
xattr -dr com.apple.quarantine /Applications/PortMonitor.app
```

### Build from source

Requires macOS 13+ and the Xcode Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/coldlose/portmonitor.git
cd portmonitor
./build.sh --run          # build/PortMonitor.app, then launch it
```

Other options: `--universal` (arm64 + x86_64), `--version 1.2.3`, `--dmg`, `--zip`.

## Configuration

*Settings → Open Config File…* creates `~/.config/portmonitor/config.json`. Changes are picked up automatically. Every key is optional:

```json
{
  "includeProcesses": ["air", "hugo"],
  "excludeProcesses": ["java"],
  "hidePorts": [5432],
  "refreshInterval": 5,
  "terminateTimeout": 2,
  "staleAfterHours": 24,
  "editor": "Cursor"
}
```

| Key | Default | Meaning |
| --- | --- | --- |
| `includeProcesses` | `[]` | Extra executable names to show |
| `excludeProcesses` | `[]` | Executable names to hide (wins over the built-in list) |
| `hidePorts` | `[]` | Ports to never show |
| `refreshInterval` | `5` | Seconds between background refreshes |
| `terminateTimeout` | `2` | Seconds to wait after `SIGTERM` before `SIGKILL` |
| `staleAfterHours` | `24` | Uptime after which a server counts as "forgotten" (`0` disables) |
| `editor` | auto | App name used for *Open in …* |

## How it works

1. `lsof +c 0 -iTCP -sTCP:LISTEN -n -P -F pcn` lists listening sockets.
2. Each PID's executable path (`proc_pidpath`) is checked against the allow-list; anything inside a foreign `.app` bundle is dropped.
3. `ps` adds the command line, parent PID, uptime and memory; `lsof -d cwd` adds the working directory; the nearest `.git` folder decides the project group.
4. `docker ps` / `podman ps` add containers (compose labels give the project), `launchctl list` identifies `brew services`, and the local ngrok / cloudflared APIs give public URLs.
5. Before killing, the PID's start time is checked again so a recycled PID is never hit. A server started from a terminal job (`npm run dev`, `uvicorn --reload`, …) is stopped like **Ctrl+C**: `SIGINT` to its process group — but only when that group is a single chain from the job leader to the server, so a server launched by an IDE or agent never takes its parent down. Otherwise just the server gets `SIGTERM`. Anything still alive after `terminateTimeout` gets `SIGKILL`.

Only processes owned by your user are visible (no `sudo`), which is exactly the set of dev servers you can stop anyway.

## Contributing

The built-in lists (runtimes, tool names, non-HTTP ports) live at the top of [`Sources/Config.swift`](Sources/Config.swift) — adding a runtime or framework is usually a one-line PR.

Run the tests with `./test.sh` (no dependencies; CI runs them on every push).

```
Sources/
  main.swift              app entry
  MenuController.swift    menu bar UI
  MenuViews.swift         custom "Refresh" row that keeps the menu open
  Scanner.swift           merges all sources
  ProcessScanner.swift    lsof / ps / cwd / brew services
  Containers.swift        docker / podman
  Tunnels.swift           kubectl, ssh, ngrok, cloudflared parsing
  Actions.swift           stop / open / copy, editor detection, LAN IP
  ProcessControl.swift    safe kill: PID reuse check, Ctrl+C-style group stop
  SystemIntegration.swift launch at login, notifications
  Config.swift            built-in lists + config file
  Localization.swift      English / Korean strings
```

## License

[MIT](LICENSE)
