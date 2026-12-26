# MacPower — Apple Silicon Hardware Power Rail Desktop Widget

Native macOS (SwiftUI + AppKit + IOKit + SQLite) live desktop widget and menu bar monitor for Apple Silicon MacBook Pro hardware power rails, statistics, and historical graphs — requiring **no `sudo` or root privileges**.

## Features

- **80+ Hardware Power Rails (`AppleSMC` + `IOReport` + `AppleSmartBattery`)**
  - Reads matched `(Power W, Voltage V, Current A)` triplets directly from `AppleSMC` in < 1 ms per sample, alongside `IOReport` (`Energy Model` GPU energy) and `AppleSmartBattery` USB-PD / battery telemetry.
  - Grouped into collapsible categories:
    - **System & Power Delivery**: Instantaneous System Load, SMC `PSTR`, USB-C PD / MagSafe Wall DC-In (`PDTR`, `VD0R`, `ID0R`, adapter wattage & % load), Battery Net Charge/Discharge (`PPBR`, `VP0R`, `IPBR`, SoC %, temperature, cycle count).
    - **SoC Compute & Memory**: CPU Compute Package (`PHPC`), SoC Core VRM (`PSVR`), GPU Core & Aux PMIC Bucks (`PR1b`, `PR4b`, `PR0b`, `PR7b`) + `IOReport` GPU Energy (`IGPU`), Unified DRAM (`PPMC`), SoC Fabric / SLC (`PPSC`).
    - **Display, Storage & Board I/O**: Liquid Retina XDR mini-LED Backlight (`PDBR`), NVMe NAND SSD (`PN00`), 3.8V Wireless (`P3F2`), 5V System (`P5SR`), 13.2V Audio/Boost (`Pb0f`), Thunderbolt / USB-C / HDMI / Trackpad / Keyboard Backlight rails.
    - **PMIC Buck & LDO Regulators**: All Primary (`PP*`), GPU/Right (`PR*`), and Secondary/SoC (`PS*`) step-down buck phases and LDO linear regulators with live V / A / W readings.
    - **Power Zones & Hardware Caps**: Thermal/power zones (`PZC0`, `PZC1`, `PZD1`, `PTHS`) and hardware power caps (`PHPB` 200W, `PZT0` 343W, flagged as `CAP` so they never distort active wattage charts).
- **Interactive History Graphs (`1m`, `15m`, `1h`, `6h`, `24h`)**
  - **Subsystems**: Stacked area chart across CPU, GPU, Display, Memory & SLC, SSD & I/O, and Board/Other.
  - **Load vs Wall**: System Load vs Wall DC-In (`PDTR`) overlay with cursor scrub readout.
  - **Selected Rail Drill-Down**: Click any of the ~80 hardware rails in the inspector to plot its dedicated historical wattage curve and stats.
- **Statistics & Persistent SQLite History**
  - Computes **Min, Mean (Avg), StdDev, P95, Peak (Max), and Cumulative Energy (`Wh` / `mWh`)** + subsystem energy share (`%` and `Wh`).
  - Persists locally in `~/Library/Application Support/MacPower/power_history.sqlite` (survives restarts; automatic 7-day summary / 24h per-rail retention; CSV export built in).
- **Desktop Widget Placement Modes & Menu Bar Extra**
  - **Desktop Pin** (default — pins right onto the desktop wallpaper above icons across all Spaces like a native widget), **Standard Window**, or **Always on Top** HUD.
  - Switch between **Compact Desktop Widget** and **Full Inspector** views anytime, plus live `⚡ W` readout in the macOS Menu Bar.

## Prebuilt Binary & Disk Image (`dist/`)

Prebuilt Apple Silicon (`arm64`) artifacts are included directly in `dist/`:
- `dist/MacPower.app` — Ready-to-run macOS application bundle (`open dist/MacPower.app` or drag to `/Applications`).
- `dist/MacPower.dmg` — Compressed macOS disk image installer.

## Build & Run from Source

```bash
# Build dist/MacPower.app and dist/MacPower.dmg
./scripts/build_app.sh

# Launch the Desktop Widget + Menu Bar app
open dist/MacPower.app

# Optional: copy to /Applications
cp -R dist/MacPower.app /Applications/

# CLI hardware rail snapshot & SQLite verification
./dist/MacPower.app/Contents/MacOS/MacPower --dump
```
