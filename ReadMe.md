![Build](https://github.com/NLipatov/TunGo/actions/workflows/main.yml/badge.svg)
[![codecov](https://codecov.io/gh/NLipatov/TunGo/branch/main/graph/badge.svg)](https://codecov.io/gh/NLipatov/TunGo)
[![License](https://img.shields.io/badge/license-AGPL--3.0--only-blue.svg?style=plastic)](./LICENSE)
![Stars](https://img.shields.io/github/stars/nlipatov/tungo.svg)
![Forks](https://img.shields.io/github/forks/NLipatov/TunGo.svg)
![Issues](https://img.shields.io/github/issues/NLipatov/TunGo.svg)

# TunGo

<p align="center">
  <img alt="TunGo running on a retro CRT terminal" src="docs/TunGo/static/img/tungo-crt.svg" width="100%"/>
</p>

**TunGo** is a lightweight VPN designed for modern needs: **fast**, **secure**, and **open-source**.

<p align="center">
  <a href="https://tungo.ethacore.com/docs/QuickStart"><strong>Install and configure</strong></a>
  ·
  <a href="https://github.com/NLipatov/TunGo/releases/latest">Download binaries</a>
  ·
  <a href="https://tungo.ethacore.com">Documentation</a>
</p>

## Features

- UDP, TCP and WebSocket transports
- **0 allocs/packet** on the dataplane hot path
- Interactive TUI for Linux, macOS and Windows

## Application layout

| Path | Responsibility |
| --- | --- |
| `src/` | Go module: existing VPN core, CLI/TUI and desktop platform implementations. |
| `src/internal/localapi/` | Shared binary local commands, replies and state events. |
| `src/cmd/ui-backend/` | Independent user-level desktop backend and profile store. |
| `src/cmd/android-library/` | Go/JNI backend hosted by the Android VPN service. |
| `src/cmd/desktop-worker/` | Privileged network worker; no UI or profile-store API. |
| `ui-godot/` | Godot project for the shared application interface. |
| `ui-godot/native/` | C IPC GDExtension, Godot Android plugin and Godot SDK headers. |
| `platform/android/` | Native Android `VpnService`, TUN and foreground lifecycle. |
| `.github/workflows/` | Existing Go checks and release workflows. |

Run Go commands from `src/`. Open `ui-godot/project.godot` in Godot;
all `res://` paths are relative to `ui-godot/`, not the repository root.
The shared GUI contract is specified in the Godot project's
[architecture](ui-godot/docs/ARCHITECTURE.ru.md),
[business terminology](ui-godot/docs/BUSINESS_ENTITIES.ru.md) and
[data contracts](ui-godot/docs/RESOURCES.ru.md).

Keep VPN packet processing and desktop network configuration in Go. The Godot
interface controls the runtime; Android-specific VPN lifecycle and socket
protection belong in the Android integration.
