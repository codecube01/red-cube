# RedCube

A macOS menu bar app that checks your addresses in the background. The cube turns red and an alert drops from it when something goes down. Click the cube to see the last hour.

<img src="docs/screenshot.png" width="405" alt="The RedCube window: git is not responding, other targets are fine">

| Cube | Meaning |
|---|---|
| Green | everything responds |
| Yellow | something is slow (1500 ms by default), or only a part of a host group responds |
| Red | an address or a whole group is down |
| Only edges, plain like other icons | paused, no targets, or no results yet |

You get one alert when a target goes down and one when it is back: a small window under the cube that stays until everything is back, or a macOS notification if you choose so in the settings. Yellow and violet only change the cube.

## Build

You need macOS 14 or later, Apple silicon and the Command Line Tools (`xcode-select --install`). Xcode is not required.

```sh
scripts/build.sh          # makes build/RedCube.app
open build/RedCube.app
scripts/package.sh        # packs it into build/RedCube-<version>-arm64.dmg
```

Move the app to `/Applications` before you turn on "Start at login". Run the tests with `scripts/test.sh`.

If you chose macOS notifications and dismissed the prompt, turn notifications on in System Settings → Notifications → RedCube.

## Targets

- **Address**: fine when `curl` succeeds and the final HTTP status is below 400.
- **Group**: many hosts in one line, from a list or from a shell command that prints one host per line. Any HTTP answer except 403 counts, because a group checks reachability: 403 usually means the request did not go through the right VPN.

Checks run the system `/usr/bin/curl` with a 10 s limit. `~/.curlrc` and `*_PROXY` variables are ignored; set a proxy per target instead (`http`, `https`, `socks5`, `socks5h`).

## Config

Settings live in `~/Library/Application Support/RedCube/config.json`. Import and export use the same format:

```json
{
  "version": 1,
  "intervalSeconds": 10,
  "slowThresholdMs": 1500,
  "alertStyle": "popup",
  "targets": [
    { "name": "ya", "enabled": true, "type": "url", "url": "https://ya.ru" },
    { "name": "git", "enabled": true, "type": "url", "url": "https://git.example.com", "proxy": "socks5h://127.0.0.1:1080" },
    { "name": "grp", "enabled": true, "type": "group", "command": "/usr/local/bin/list-hosts" },
    { "name": "grp2", "enabled": false, "type": "group", "hosts": ["a.example.com", "b.example.com"] }
  ]
}
```

- `alertStyle` is `popup` or `system`.
- Use full paths in commands: the app does not see the `PATH` of your terminal.
- Import shows every command in the file and runs nothing until you confirm.
- A password inside a proxy address is stored as plain text, is included in exports, and is visible to other processes on your Mac while a check runs.

## По-русски

RedCube живёт в строке меню macOS и в фоне проверяет ваши адреса. Если что-то упало, кубик заливается красным и из-под него выезжает окно с причиной. Оно висит, пока цель не поднимется. Вместо окна можно выбрать уведомления macOS. По клику видна история за последний час, цели меняются в настройках.

Сборка без Xcode, нужны только Command Line Tools: `scripts/build.sh`, готовое приложение появится в `build/RedCube.app`. Интерфейс на русском или английском, по языку системы.

## License

[MIT](LICENSE)
