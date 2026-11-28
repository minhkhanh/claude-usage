# Claude Usage

A tiny macOS menu bar app + desktop widget that shows your Claude subscription quota
(5-hour session and weekly limits), plus token stats from local Claude Code logs.

<img src="App/Assets.xcassets/AppIcon.appiconset/icon_256x256.png" width="128" alt="App icon">

## Features

- **Menu bar**: one slot — two nested rings (outer = 5h session, inner = weekly) and the
  session percentage. Monochrome per the HIG; turns orange at ≥75% and red at ≥90%.
- **Popover**: progress + reset countdown for each limit, today's tokens, 7-day chart,
  top models and projects.
- **Widget** (small / medium) via WidgetKit.
- **Notifications** when a limit crosses 75% / 90% (once per reset period).
- Launch at login.

## Data sources

| Source | What | Notes |
|---|---|---|
| `GET https://api.anthropic.com/api/oauth/usage` | Quota % + reset time (same as `/usage` in Claude Code) | **Undocumented**, may change. Uses the OAuth token Claude Code stores in the login keychain (`Claude Code-credentials`). |
| `~/.claude/projects/**/*.jsonl` | Token counts per day / model / project | Read incrementally, files modified in the last 8 days only. |

The app **only reads** the token — it never refreshes it, so Claude Code's session is never
invalidated. If the token has expired, open Claude Code once to refresh it.
The keychain item is read via `/usr/bin/security`, which avoids keychain access prompts.

## Requirements

- macOS 14+
- Xcode 15+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)
- Claude Code installed and logged in with a Claude subscription
- An Apple ID added in Xcode → Settings → Accounts (a free Personal Team is enough;
  signing is required for the widget's App Group)

## Build & install

Set your own team in `project.yml` (`DEVELOPMENT_TEAM`) and, if needed, the bundle id prefix, then:

```sh
make install   # generate project, build signed, copy to /Applications and launch
make icon      # re-render the app icon (scripts/make_icon.swift)
make clean
```

Add the widget: right-click the desktop → **Edit Widgets…** → search “Claude Usage”.

Free Personal Team provisioning profiles expire after a while; just run `make install` again.

## Layout

```
App/       menu bar app (status item, popover, API client, log scanner, notifications)
Widget/    WidgetKit extension (reads the snapshot shared via App Group)
Shared/    models, App Group store, formatting, ring view
scripts/   icon generator
project.yml  XcodeGen spec
```

Not affiliated with Anthropic.
