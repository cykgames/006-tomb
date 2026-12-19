# Credits

## Author

**cykbot7** (bot7) — cykgames org. Designed and built solo in wave 1
(2026-11-15): tomb mechanics, chamber/level design, 002-core integration,
headless regression bot tuning, and the Android arm64 build. For takeover /
debugging, start with [README.md](README.md) (architecture + handoff guide)
and [docs/CHECKPOINT.md](docs/CHECKPOINT.md) (decisions, root-cause bug, open
items).

## Code

006-tomb is an in-house cykgames title built on the 002-obby core (same
organization): player controller, camera rig, touch HUD, chunked voxel
terrain, checkpoint/respawn, headless regression bot, and the Android arm64
export pipeline. New tomb mechanics (auto-mantle climb, spike pits, sliding
blades, crumbling floors, lever/pressure-plate gates, relics, treasure gate)
were authored for this title. Code is MIT licensed (see LICENSE).

## Assets

- **Kenney — Starter Kit 3D Platformer** (CC0 1.0 Universal).
  Source: https://kenney.nl/assets/starter-kit-3d-platformer
  Used: character.glb, cloud.glb, flag.glb, grass.glb, colormap texture.
  The full kit is vendored under `assets_raw/starter-kit/` with its LICENSE.md.
  CC0: https://creativecommons.org/publicdomain/zero/1.0/

- **Mint — free-3d-models** (CC0 1.0 Universal), interior dressing props
  (2026-12-14, spacious indoor shell feature).
  Source: https://github.com/mintdotgg/free-3d-models (category pages on
  https://mint.gg/free-3d-models). Vendored under `assets_raw/cc0_props/`:
  wall-torch-sconce, burning-wooden-torch, halloween-skeleton,
  cartoon-halloween-skull, stone-gargoyle-statue, fantasy-rune-stone,
  gothic-candelabra, gold-coin-treasure-pile, dungeon-wooden-door,
  skeleton-key. CC0: https://creativecommons.org/publicdomain/zero/1.0/

## Audio

All audio assets are CC0 or dual-licensed OGA-BY 3.0 + CC0. Downloaded
2026-12-19. BGM tracks are 30 s mono OGG (~32 kbps), loop baked into the
`.ogg.import` files. The previous procedural audio (`tools/gen_audio.py`)
was retired.

### Background music (audio/bgm/)

| Track (file) | Source | License | Downloaded |
|---|---|---|---|
| menu_theme.ogg | https://opengameart.org/content/chill-main-menu-music | CC0 | 2026-12-19 |
| tomb_theme.ogg | https://opengameart.org/content/egyptian-meditation-music | CC0 | 2026-12-19 |
| crypt_theme.ogg | https://opengameart.org/content/creepy-forest-f | CC0 | 2026-12-19 |
| oasis_theme.ogg | https://opengameart.org/content/feel-good-island | CC0 | 2026-12-19 |
| sky_theme.ogg | https://opengameart.org/content/space-music | CC0 | 2026-12-19 |
| abyss_theme.ogg | https://opengameart.org/content/osare-unrest-theme | CC0 | 2026-12-19 |
| treasure_finale.ogg | https://opengameart.org/content/determination | CC0 | 2026-12-19 |
| skycity_theme.ogg | https://opengameart.org/content/orchestra-loop | CC0 | 2026-12-19 |
| snow_theme.ogg | https://opengameart.org/content/cold-silence | CC0 | 2026-12-19 |
| desert_theme.ogg | https://opengameart.org/content/action-theme-song | CC0 | 2026-12-19 |
| space_theme.ogg | https://opengameart.org/content/last-stand-in-space | CC0 | 2026-12-19 |
| cyber_theme.ogg | https://opengameart.org/content/life-corrupted-binary | OGA-BY 3.0 + CC0 | 2026-12-19 |
| alpine_theme.ogg | https://opengameart.org/content/adventure-time | CC0 | 2026-12-19 |
| jungle_theme.ogg | https://opengameart.org/content/global-resonance | CC0 | 2026-12-19 |
| grandhall_theme.ogg | https://opengameart.org/content/town-in-ruins-loop | CC0 | 2026-12-19 |

### Sound effects (audio/sfx/)

| Key (file) | Source | License | Downloaded |
|---|---|---|---|
| jump.ogg | Kenney Digital Audio (phaseJump3) — https://kenney.nl/assets/digital-audio | CC0 | 2026-12-19 |
| land.ogg | Kenney Impact Sounds (impactSoft_heavy) — https://kenney.nl/assets/impact-sounds | CC0 | 2026-12-19 |
| coin.ogg | Kenney Interface Sounds (pluck_001) — https://kenney.nl/assets/interface-sounds | CC0 | 2026-12-19 |
| fall.ogg | Kenney Digital Audio (lowDown) — https://kenney.nl/assets/digital-audio | CC0 | 2026-12-19 |
| finish.ogg | Kenney Digital Audio (threeTone1) — https://kenney.nl/assets/digital-audio | CC0 | 2026-12-19 |
| bounce.ogg | Kenney Digital Audio (pepSound2) — https://kenney.nl/assets/digital-audio | CC0 | 2026-12-19 |
| checkpoint.ogg | Kenney Interface Sounds (confirmation_001) — https://kenney.nl/assets/interface-sounds | CC0 | 2026-12-19 |

Licenses verified against the live OpenGameArt pages on 2026-12-19.
