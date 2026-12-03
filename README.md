<p align="center">
  <img src="Resources/AppIcon.png" width="128" alt="PortMonitor icon">
</p>

<h1 align="center">PortMonitor</h1>

<p align="center">
  A native macOS menu bar app that finds <b>the dev servers you started</b> — no port ranges to configure —<br>
  and lets you open, copy or stop them in one click.
</p>

<p align="center">
  <a href="https://github.com/coldlose/portmonitor/releases/latest/download/PortMonitor.dmg"><b>Download</b></a> ·
  <a href="README.ko.md">한국어</a>
</p>

<p align="center">
  <img src="docs/screenshot.png" width="314" alt="PortMonitor menu">
</p>

## Install

1. Download **[PortMonitor.dmg](https://github.com/coldlose/portmonitor/releases/latest/download/PortMonitor.dmg)** (or pick a version from [Releases](https://github.com/coldlose/portmonitor/releases)).
2. Open it and drag **PortMonitor** to **Applications**.
3. The app is not notarized, so macOS blocks the first launch. Run this once, then open it:
   ```sh
   xattr -dr com.apple.quarantine /Applications/PortMonitor.app
   ```

Requires macOS 13 or later (Apple Silicon and Intel).

<details>
<summary>Build from source</summary>

Needs the Xcode Command Line Tools (`xcode-select --install`). No other dependencies.

```sh
git clone https://github.com/coldlose/portmonitor.git
cd portmonitor
./build.sh --run        # also: --universal, --dmg, --zip, --version 1.2.3
```
</details>

## Features

- **Only your dev servers.** Detected by process (node, python, ruby, go, java, postgres, redis, …) on any port. System services and other apps' helpers stay hidden.
- **Know what's running.** Shows the real tool (`vite`, `next`, `uvicorn`) and the project folder. Servers from the same repo and its Docker Compose containers are grouped.
- **Containers and services.** Docker Desktop, OrbStack, Colima, Rancher Desktop and Podman. `brew services` are stopped the right way.
- **Tunnels.** `kubectl port-forward`, SSH tunnels, ngrok and cloudflared, with their public URLs.
- **One-click actions.** Open in browser, copy the URL or a LAN URL for your phone, open the project in your editor or Finder.
- **Safe stop.** Hold **⌥ Option** and click to stop. Terminal jobs like `npm run dev` stop like Ctrl+C, and a recycled PID is never killed.
- **Housekeeping.** Find forgotten servers, get notified when a server stops unexpectedly, launch at login.

## Configuration

**Settings → Open Config File…** creates `~/.config/portmonitor/config.json`. Every key is optional and changes apply immediately.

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

`terminateTimeout` is how long to wait before force-killing. `staleAfterHours` marks a server as forgotten (`0` turns it off). `editor` defaults to the first installed of Cursor, VS Code, Windsurf, Zed, ….

## How it works

PortMonitor reads listening sockets with `lsof`, keeps processes whose executable is a known dev runtime, and adds details from `ps`, `docker ps`, `podman ps`, `launchctl` and the local ngrok/cloudflared APIs. It only sees processes owned by your user, so it never needs `sudo`.

## Contributing

Runtimes, tool names and other built-in lists are at the top of [`Sources/Config.swift`](Sources/Config.swift). Adding one is usually a one-line PR. Run `./test.sh` before sending changes (CI runs it too).

## License

[MIT](LICENSE)
