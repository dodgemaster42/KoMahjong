<div align="center">

# 🀄 KoMahjong

**A touch-first, grayscale Riichi Mahjong table for KOReader — built for Kindle and other e-ink devices.**

[![Version](https://img.shields.io/badge/version-2.1.0-1f6feb)](CHANGELOG.md)
[![Platform](https://img.shields.io/badge/platform-KOReader-2ea043)](https://koreader.rocks/)
[![Language](https://img.shields.io/badge/lua-5.1-000080?logo=lua&logoColor=white)](https://www.lua.org/)
[![License](https://img.shields.io/badge/license-MIT-yellow)](LICENSE)

*Full four-player Riichi. No network, no accounts, no colour. Just tiles.*

</div>

---

## What it is

KoMahjong is a standalone Lua port of the desktop *Pixel Table* edition, redrawn
for a compact e-ink screen. It runs entirely inside KOReader — the same app you
already read on — with a touch interface sized for slow-refresh grayscale panels.

Everything runs on-device. No server, no internet, no telemetry.

```
┌─────────────────────────────────────────┐
│              ▲  BOT (North)             │
│                                         │
│   ◀ BOT              wall 42     BOT ▶  │
│    (West)            dora 🀆     (East)  │
│                                         │
│         🀇🀈🀉 🀔🀕🀖 🀙🀚 🀟🀟   🀃      │
│              YOU (South)         [riichi]│
└─────────────────────────────────────────┘
```

## Install

### Kindle / Kobo / any KOReader device

1. Connect the device by USB.
2. Copy the whole **`KoMahjong.koplugin`** directory into `koreader/plugins/`.
3. Eject, then restart KOReader.
4. Open **KoMahjong** from the *Tools* menu.

```bash
# from a shell, with the device mounted
cp -r KoMahjong.koplugin /path/to/device/koreader/plugins/
```

> KOReader loads any directory ending in `.koplugin`. Do **not** rename it.

### Desktop KOReader (for testing)

| OS | Plugin path |
|---|---|
| Linux | `~/.config/koreader/plugins/` |
| macOS | `~/Library/Application Support/koreader/plugins/` |
| Windows | `<koreader>/plugins/` |

Requires a current KOReader build. No external Lua dependencies.

## Features

### Rules engine

| | |
|---|---|
| **Table** | 4 players, 136 tiles, dead wall, dora, kan-dora, ura-dora |
| **Length** | East game (4 hands) or South game (8 hands), chosen before play |
| **Sanma** | Optional 3-player mode with a reduced manzu set |
| **Calls** | Chi, pon, open kan, concealed kan, added kan — for you and the bots |
| **Wins** | Riichi, tsumo, ron, multi-ron, full standard yaku catalogue |
| **Scoring** | Fu/han with standard limit tiers, plus a hand-detail popup |
| **Furiten** | Permanent and temporary furiten, correctly enforced |
| **Draws** | Exhaustive draw with 3,000-point tenpai/noten payments |
| **Aborts** | Four winds, four riichi |
| **Carryover** | Dealer repeats, honba counters, kyotaku, pao, chombo |
| **House rules** | Red fives, open tanyao (off by default), kiriage mangan |

### Bots

Per-seat **easy / normal / hard** difficulty. Hard bots read the board:

- hand-shape-aware chi/pon/kan decisions instead of greedy calling
- defensive discards using **furiten, suji, dead tiles, and kabe** safety
- optional *slower bots* setting so e-ink refreshes stay readable

### Interface

- High-resolution SVG-backed tile faces, adapted from the pixel-tile style
- Side-seat open melds rotated toward their seat, with called-tile wind markers
- Drawn tile separated at the right edge of your hand
- Transient feedback for draws, calls, riichi, and discards
- Compact wall counter and ren/honba indicator for narrow screens
- Winning-hand screen with full ron/tsumo payment breakdown
- Match history: hand results, yaku summaries, score snapshots
- Replay review with PREV/NEXT event paging
- Final standings screen at match end
- Multi-page yaku reference and an expanded official-rules reference

### Settings screen

Larger text/tiles · higher contrast · slower bots · reduced flicker ·
**SAVE** · **RESTART** · **EXIT**

## Saves and sleep

The plugin writes a versioned save file and keeps one backup generation, so a
Kindle suspending mid-hand does not cost you the game. `SAVE` and `NEW` are
explicit controls — nothing is overwritten behind your back.

## Current limits

The standard yaku catalogue, situational riichi bonuses, kan-dora, ura-dora,
aka-dora, temporary furiten, save/restore, defensive bots, multi-ron, and the
common abortive draws are all implemented.

Rare house-rule **yakuman variants** remain optional future work.

## Layout

```
KoMahjong/
├── KoMahjong.koplugin/     ← copy this to koreader/plugins/
│   ├── _meta.lua           plugin metadata KOReader reads at startup
│   ├── main.lua            UI, table rendering, menus, input, saves
│   └── game.lua            rules engine, scoring, bot logic
├── CHANGELOG.md
├── VERSION
└── README.md
```

## Contributing

Issues and pull requests welcome. Keep changes e-ink-friendly: no colour
dependence, no animation-reliant UI, and mind the refresh cost of full-screen
redraws.

## License

[MIT](LICENSE) © dodgemaster42
