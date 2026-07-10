# KoMahjong for KOReader

KoMahjong is a touch-first, grayscale Riichi Mahjong game for KOReader on
Kindle and other e-ink devices. It is a standalone Lua port of the desktop
Pixel Table edition, adapted to a compact e-ink table.

## Install on Kindle

1. Connect the Kindle by USB.
2. Copy the entire `KoMahjong.koplugin` directory into
   `koreader/plugins/` on the device.
3. Restart KOReader.
4. Open **KoMahjong** from KOReader's Tools menu.

## Included gameplay

- Four players, 136 tiles, dead wall, dora, kan-dora, and eight East/South hands
- Touch tile selection and a separated right-most drawn tile
- Riichi, tsumo, ron, permanent furiten, basic yaku, and score transfers
- Human chi, pon, open kan, and concealed-kan prompts; bots stay closed-hand
- Exhaustive-draw tenpai detection with standard 3,000-point noten payments
- Full multi-page yaku reference
- Manual EXIT control and a compact wall counter for narrow e-ink screens
- High-resolution SVG image-backed tile faces, adapted from the Python pixel-tile style

## Current limits

The port follows the same practical rules scope as the Python edition:
common yaku and standard score tiers are implemented, while added-kan,
red fives, ippatsu, temporary furiten, and the full fu/yaku catalogue are
still future work.

This plugin needs a current KOReader installation. KOReader loads external
plugins from directories whose names end in `.koplugin`; this project uses the
standard `_meta.lua` plugin metadata and a main-menu entry.
