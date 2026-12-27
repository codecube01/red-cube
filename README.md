# RedCube

A macOS menu bar app that checks your addresses in the background. The cube turns red and an alert drops from it when something goes down. Click the cube to see the last hour.

<picture>
  <source srcset="docs/promo.gif" type="image/gif">
  <img src="docs/promo.png" width="720" height="405" alt="RedCube in 20 seconds: the cube turns red, an alert drops from it, the history shows what went down">
</picture>

## Features

- **Single addresses**: any `http` or `https` URL, with the response time and the reason when it fails: timeout, DNS, TLS, HTTP status and so on.
- **Lists of URLs**: put many hosts into one target and see how many of them respond, for example `16/19`. Point at a bar to see which ones failed and why.
- **Lists from a command**: a shell command prints the hosts, RedCube runs it every 5 minutes and checks whatever it returned.
- **Proxy per target**: `http`, `https`, `socks5` or `socks5h`, so one target can go through a tunnel and the rest directly.
- **Alerts your way**: a window under the cube that stays until everything is back, or a macOS notification.
- **The last hour at a glance**: a strip per target, with the details of every check.
- **Your own limits**: check every 5 seconds to 1 hour, and choose what counts as slow.
- **Import and export**: move all settings to another Mac in one JSON file. Commands from a file run only after you confirm them.
- **Light and native**: no Dock icon, no dependencies, no accounts, no analytics. Checks run with the `curl` that comes with macOS. It starts at login and begins checking right away; both can be turned off in the settings.
- **Updates itself**: new versions install in the background while no RedCube window is open. The history, the pause and the current outages survive the restart.
- **English and Russian**, light and dark.

## The cube

| Cube | Meaning |
|---|---|
| Green | everything responds |
| Yellow | something is slow (1500 ms by default) |
| Violet | only a part of a host group responds |
| Red | an address or a whole group is down |
| Only edges, plain like other icons | paused, no targets, or no results yet |

You get one alert when a target goes down and one when it is back: a small window under the cube that stays until everything is back, or a macOS notification if you choose so in the settings. Yellow and violet only change the cube.

<img src="docs/screenshot.png" width="405" alt="The RedCube window: git is not responding, other targets are fine">

The window shows one strip per target and one bar per check, newest on the right. Point at a bar to see that check, scroll left to go back through the hour.

## Install

1. Download the `.dmg` from [Releases](https://github.com/codecube01/red-cube/releases/latest), open it and drag RedCube to Applications. You need macOS 14 or later and Apple silicon.
2. Open RedCube. macOS blocks the first start, because the app is not notarized by Apple.
3. Go to System Settings → Privacy & Security, scroll down and click **Open Anyway** next to RedCube. This is needed once: later versions come by themselves.

RedCube has no Dock icon: look for the cube in the menu bar. If you prefer not to trust a ready-made file, build it yourself.

## Build

You need macOS 14 or later, Apple silicon and the Command Line Tools (`xcode-select --install`). Xcode is not required.

```sh
scripts/build.sh          # makes build/RedCube.app
open build/RedCube.app
scripts/package.sh        # packs it into build/RedCube-<version>-arm64.dmg
```

Move the app to `/Applications` before the first start: RedCube adds itself to the login items then. You can turn this off in the settings. Run the tests with `scripts/test.sh`.

If you chose macOS notifications and dismissed the prompt, turn notifications on in System Settings → Notifications → RedCube.

## Updates

A new version is installed only if it is signed with the project's Ed25519 key; the public half is in `Resources/Info.plist`. If it does not start, the previous one comes back. Version 0.1.0 cannot update itself: install the next one by hand.

Maintainers publish with `scripts/release.sh <version>` from `main`. The secret key is in the login keychain as `red-cube-update-key`. Keep a copy: without it installed apps accept no more updates.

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
  "checkOnLaunch": true,
  "autoUpdate": true,
  "targets": [
    { "name": "ya", "enabled": true, "type": "url", "url": "https://ya.ru" },
    { "name": "git", "enabled": true, "type": "url", "url": "https://git.example.com", "proxy": "socks5h://127.0.0.1:1080" },
    { "name": "grp", "enabled": true, "type": "group", "command": "/usr/local/bin/list-hosts" },
    { "name": "grp2", "enabled": false, "type": "group", "hosts": ["a.example.com", "b.example.com"] }
  ]
}
```

- `alertStyle` is `popup` or `system`.
- `checkOnLaunch` is `true` by default; with `false` RedCube starts paused.
- `autoUpdate` is `true` by default. RedCube then asks GitHub for a new version every 6 hours; with `false` it does so only when you click **Check Now**.
- Use full paths in commands: the app does not see the `PATH` of your terminal.
- Import shows every command in the file and runs nothing until you confirm.
- A password inside a proxy address is stored as plain text, is included in exports, and is visible to other processes on your Mac while a check runs.

## По-русски

RedCube живёт в строке меню macOS и в фоне проверяет ваши адреса. Если что-то упало, кубик заливается красным и из-под него выезжает окно с причиной. Оно висит, пока цель не поднимется. Вместо окна можно выбрать уведомления macOS. По клику видна история за последний час.

Что умеет:

- **Отдельные адреса**: время ответа и причина, если не отвечает: таймаут, DNS, TLS, код HTTP.
- **Списки URL**: много хостов в одной цели, видно, сколько отвечает (`16/19`) и какие упали.
- **Списки из команды**: команда печатает хосты, RedCube запускает её каждые 5 минут и проверяет то, что она вернула.
- **Прокси для каждой цели**: `http`, `https`, `socks5`, `socks5h`.
- **Свои пороги**: проверка раз в 5 секунд или реже, до часа, и своя граница «медленно».
- **Импорт и экспорт** настроек одним файлом JSON.
- **Ничего лишнего**: без иконки в Dock, зависимостей, аккаунтов и аналитики.

Установка: скачайте `.dmg` из [Releases](https://github.com/codecube01/red-cube/releases/latest) и перетащите RedCube в «Программы». Первый запуск macOS заблокирует, потому что приложение не заверено в Apple: откройте Системные настройки → Конфиденциальность и безопасность и нажмите «Всё равно открыть».

Сборка без Xcode, нужны только Command Line Tools: `scripts/build.sh`, готовое приложение появится в `build/RedCube.app`. Интерфейс на русском или английском, по языку системы.

## License

[MIT](LICENSE)
