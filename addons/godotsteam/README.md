# GodotSteam (not committed)

`godot_env.ps1` (`Install-GodotSteam`) fills this folder, from the first of:
- `MPT_GODOTSTEAM_FROM`: a local `addons/godotsteam` folder (e.g. `..\cast\addons\godotsteam`) or a GodotSteam
  GDExtension plugin zip;
- `godotsteam.url` in `godot.manifest`: the pinned plugin zip (`sha256.godotsteam`, recorded by `tools/pin_deps.ps1`).

With neither, the folder stays empty and the game runs without Steam (solo and ENet). Network code reaches Steam only
by string name from `scripts/net/` (`Engine.get_singleton("Steam")`), so the project parses and runs either way.
App id: always 480 (Spacewar), `steam_appid.txt` (docs/SPEC.md section 7.2).
