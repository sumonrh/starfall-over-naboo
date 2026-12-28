# STARFALL OVER KESSARA — X-Wing Dogfight

A 3D arcade dogfighting game set on the alien planet **Kessara Prime**. You fly a T-65 X-wing
against waves of Imperial **kamikaze drones**, **TIE fighters**, and crimson **Elite interceptors**
over violet crystal canyons, glowing lakes, floating islands and lava pools — beneath a ringed
giant planet and twin moons.

![Menu](assets_preview/menu_preview.png)
![Gameplay](assets_preview/gameplay_preview.png)
![Enemies](assets_preview/enemies_preview.png)

## How to play

**Ready-to-play build:** double-click **`dist/StarfallOverKessara.exe`** (single file, ~107 MB,
game embedded — no Godot install needed). It's unsigned, so Windows SmartScreen may warn on
first launch: click **More info → Run anyway**.

**From the project:** open `project.godot` in **Godot 4.7** (Forward+) and press **F5 / F6**, or run:

```
godot --path .
```

### Controls

| Input | Action |
|---|---|
| `W` / `S` or `↑` / `↓` | Climb / dive |
| `A` / `D` or `←` / ` →` | Roll |
| `Q` / `E` | Yaw left / right |
| Mouse (captured) | Steer |
| `Shift` | Boost (drains boost meter, FOV kick) |
| `Ctrl` | Brake |
| `Space` or left mouse button | Quad laser cannons (watch heat!) |
| `F` | Homing proton torpedo (locks nearest bandit ahead; restocks each wave + slowly recharges) |
| `X` | Open/close **S-foils** — +damage, tighter turns, slightly slower |
| `P` / `Esc` | Pause |
| `M` | Mute |
| `R` | Restart (from pause / game over) |

### Enemies & waves

- **Drones** — fast, fragile, weave hard and try to kamikaze you. Break away when they close in.
- **TIE fighters** — proper dogfighters: pursuit with lead targeting, banking, burst lasers.
- **Elite interceptors** (wave 4+) — crimson, heavily armoured, very accurate.
- Clear **wave 5** to liberate Kessara Prime (+2000 pts), then endless patrol waves keep scaling.
- Chain kills within 4 s to build a score combo multiplier (up to ×8). Between waves the
  nanodrones patch +25 hull and restock torpedoes. Shields regenerate after 4 s without damage.

## Highlights

- **Blender-built ships** (`tools/blender_build_models.py` → `models/*.glb`): X-wing with animated
  S-foil wing pivots and wing-tip cannons, hexagonal-panel TIE fighter, spiky drone. Rebuild with:
  ```
  blender --background --python tools/blender_build_models.py
  ```
  (Blender's live MCP server wasn't connected in the build environment, so models were built with
  Blender 5.3 headless and exported as GLB for Godot — same result.)
- **Alien world**: procedural heightfield terrain with vertex-colour biome blending, emissive
  crystal clusters (MultiMesh), alien trees, rock spires, floating islands, asteroids, Imperial
  outpost towers, a glowing lake and lava pools — all collidable.
- **Sky**: procedural gradient sky, ringed planet with custom band/fresnel shader, ring with
  Cassini-style gap, twin moons, sun disc + halo, 850 stars, exponential height fog.
- **Rendering**: ACES tonemapping, bloom, SSAO/SSIL, MSAA 4×, shadowed directional sun +
  teal/magenta fills.
- **Combat feel**: chase camera with lag/roll blending, boost FOV kick, damage shake, hitmarkers,
  target brackets + off-screen edge indicators, tactical radar, kill feed, wave banners,
  engine trails, damage smoke, particle explosions with debris and dynamic light.
- **Procedural audio**: laser zaps, explosions, torpedo whoosh, engine loop and an ambient pad —
  all synthesized in code at startup (`scripts/audio_factory.gd`), no audio files needed.
- If a `.glb` model fails to import, the game falls back to built-in primitive ship models.

## Project structure

```
project.godot            Godot 4.7 project (Forward+)
scenes/main.tscn         Bootstrap scene (script builds everything else)
scripts/main.gd          World generation, waves, camera, scoring, game states
scripts/player.gd        X-wing flight model, weapons, S-foils, shields/hull
scripts/enemy.gd         Drone / TIE / Elite AI
scripts/projectile.gd    Laser bolts & homing torpedoes
scripts/explosion.gd     Particle explosions, debris, flash light
scripts/hud.gd           HUD, radar, target markers, menus
scripts/audio_factory.gd Procedural WAV synthesis
models/                  Blender-exported xwing.glb, tie_fighter.glb, drone.glb
tools/blender_build_models.py   Blender model builder (also renders assets_preview/preview_xwing.png)
tools/test_gameplay.gd   Headless gameplay smoke test (launch → kills → torpedo → pause → death)
tools/capture_preview.gd Windowed screenshot capture for visual QA
assets_preview/          Screenshots (menu/gameplay/enemies/xwing render)
```

## Tests

```
godot --headless --import --path .                                   # import assets, check scripts
godot --headless --path . --script res://tools/test_gameplay.gd      # full gameplay autotest (prints PASS/FAIL)
godot --path . --script res://tools/capture_preview.gd               # regenerates assets_preview/*.png
```

Verified during development: clean import, full autotest pass (waves spawn, laser/torpedo kills,
S-foils, pause/resume, death → game over), and rendered screenshots of menu, gameplay, TIE + drone.
