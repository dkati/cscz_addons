# CS:CZ Greek Mod

A mod pack for Counter-Strike: Condition Zero (GoldSrc) played with friends and bots on a listen
server. Greek text, sounds and taunts, custom maps, AMX Mod X plugins. The repo is the source of
truth; the game is changed only through the installer.

- Game folder: `C:\Program Files (x86)\Steam\steamapps\common\Half-Life`
- Modding tools: `C:\Users\Administrator\Desktop\cs modding` (map decompiler, Crowbar, texture tools;
  the `compile` folder is empty, so there are no map compile tools)

## Layout

```
mod_pack/                 everything that goes into the game
  czero_addon/          -> czero/            maps, models, sounds, sprites, resource, titles.txt
  cstrike_addon/        -> cstrike/
  czero_downloads/      -> czero_downloads/
  amx/addons/           -> czero/addons/     Metamod + AMX Mod X
  amx/liblist.gam       -> czero/liblist.gam (loads Metamod)
  COPY TO ROOT/         -> Half-Life/
  COPY TO ROOT VALVE/   -> valve/
  COPY TO ROOT CZERO/   -> czero/            applied last, wins over czero_addon duplicates
install.bat / uninstall.bat / update.bat
scripts/cscz-mod.ps1      the installer (mapping table $Mappings at the top)
scripts/update.ps1        the GitHub updater (OTA)
```

## Installer (scripts/cscz-mod.ps1)

- Install backs up every game file it replaces to `Half-Life\_cscz_mod_backup\` and records added
  files/folders in a manifest; uninstall deletes what was added and restores the originals.
- Re-running install uninstalls first, so mod edits (including newly overridden stock files) are
  always applied against the original game files. Never hardcode file lists.
- `config.cfg` (player keys, sensitivity, name) is never copied or touched. Mod settings belong in
  `mod_pack/czero_addon/userconfig.cfg`.
- `czero\settings.scr` holds the player's server name/password/options and is rewritten by the game, so
  it is never replaced: the installer only adds/removes our `amx_*` entries (`Add-ServerOptions`),
  keeping the player's last choice across reinstalls.
- Skipped repo junk: `*.ztmp`, `custom_DELETE*`, `tempdecal_moveToCzeroRoot.wad`.
- Check changes with `install.bat -DryRun` (changes nothing). Test installer changes on a fake game
  folder (copies of only the affected files + `hl.exe`) and compare hashes after uninstall,
  never on the real game first.
- After any mod change the user runs `install.bat` themself.
- Install refuses a game that was never started (no `czero\config.cfg`): on the first start Steam can
  still put its original files back over replaced ones (seen: `titles.txt` radio texts, menu
  background tiles). `-Force` skips the check. After big Steam updates, reinstall for the same reason.

## Changelog

- `CHANGELOG.md` (repo root): newest version first, `## <version>` then `- ` bullets, short and in
  plain words. After every install the installer prints every version of the current major
  release (all 5.x.x now), plus versions newer than the previously installed one if that was an
  older major; versions newer than the previous install are marked "(new)". It saves the version in `Half-Life\_cscz_mod_backup\version.txt` (shown by `-Action Status`).
- With every release (the user's "uprev to v.X.Y.Z" commits): add the version's section at the top
  of CHANGELOG.md and update the version text in the menu background tile `800_1_d`.

## Updater (OTA): update.bat + scripts/update.ps1

- `update.bat` downloads the newest `scripts/update.ps1` from
  `raw.githubusercontent.com/dkati/cscz_addons/main` and runs it, so the updater logic is always the
  pushed version. update.ps1 asks the GitHub API for the latest commit on `main`, compares it with
  `Half-Life\_cscz_mod_backup\commit.txt`, and if different downloads
  `codeload.github.com/dkati/cscz_addons/zip/<sha>` (~100 MB), unpacks it to `%TEMP%` and runs that
  version's `scripts/cscz-mod.ps1 -Action Install`, then writes `commit.txt` (`<sha7> <date> <title>`).
  It asks for admin rights itself before installing. Test offline with `-ZipFile <zip> -Commit <x>`.
- The updater never installs over a newer version: it compares `version.txt` with the top version in
  GitHub's CHANGELOG.md (`-Force` overrides), so the changelog must be right in every release. It
  unpacks without the zip's top folder to keep paths under 260 characters, and must stop early with
  `exit $exitCode` (`return` would lose the code).
- The installer exits with code 2 when it refuses (never-started game) so the updater doesn't record
  a version. `-Action Status` shows the recorded GitHub version.
- The installer clears read-only on every file it copies (zips and git checkouts don't keep that
  flag anyway); `$ReadOnlyDest` is empty since the spray rework.
- Players only get what is committed and pushed to `main`.

## How we work

- The user changes maps only through the in-game menu (Create Server), never via console or AMX.
  Do not add AMX plugins or commands to guard map changes.
- Do not touch AMX plugins unless asked.
- Commit only when the user asks.
- The old C# installer was deleted on purpose; do not recreate it.
- Things that can only be checked in-game (HUD layout, sounds, map behaviour) are not verified until
  the user tries them; say so.

## AMX Mod X plugins

- Sources: `mod_pack/amx/addons/amxmodx/scripting/*.sma` (UTF-8, CRLF, Greek strings).
- Compile from that folder: `./amxxpc.exe name.sma -ocompiled/name.amxx`, then copy the `.amxx` to
  `../plugins/`. Keep `plugins/` and `scripting/compiled/` identical. Enable in `configs/plugins.ini`.
- Custom plugins:
  - `kill_puns` – random Greek taunt to a human killer (center text)
  - `stats` – one green box top-left (channel 1), sent per human player: own team's round wins +
    enemies alive, then CT headshots/kills with %, then "== Όπλα ==": the viewer's OWN kills per
    weapon, one weapon per line, all of them, most first (weapon = the game's death-message name,
    shortened; reset on game restart). J (`weapons_table`) opens a menu of every player (both teams, bots too,
    "[CT] name (kills)", most kills first); picking one shows that player's kills,
    headshots and kills per weapon as a text menu, one weapon per line (9 = back, 0 = exit). It was a
    MOTD window (`show_motd`) until the game crashed right after picking a player; don't use it here. Replaced the HE-kills part. Kills come from
    `get_user_frags()` so they match the scoreboard; team kills don't count as headshot/HE. Cvar
    `amx_hudcol_y` = top of the box (the key list follows below it). O (`data_toggle`) is per player:
    hides the kill/headshot/weapon part and the key list, leaving the team lines plus "Press O to show
    data"; public `stats_hidden(id)` tells hotkeys_hud. (Replaces the old
    `showenemies` + `headshot_pun`.)
  - `wallhack` – distance/direction to the last <5 enemies (center, channel 3, updated every 0.1 s)
  - `last_breath` – CT at <=10 HP (`amx_lastbreath_hp`, default 10) for >3 s can't die this round, until
    healed above it again (e.g. by life steal), then a new countdown is needed; big DHUD message
    "Α Λ Ι Μ Ο Ν Ο...εκδικηση στην αδικια" + sound `misc/alimono.wav` (cvars `amx_lastbreath_hp`,
    `amx_lastbreath_time`). On/off: cvar `amx_undead_on` (default 1).
  - `security_cams` – dead human players watch the map's fixed cameras (left/right click = next/prev
    camera; big DHUD title "1/6 Place" top center, re-sent every 0.1 s with a short hold),
    until respawn. On/off: cvar `amx_cams_on` (default 1); off = the game's normal spectator view.
    Cameras are made in-game with `amx_cam_add <place>`
    (also `amx_cam_list`, `amx_cam_del <n>`, `amx_cam_view <n>`), saved to
    `czero/security_cams/<map>.ini` (outside mod folders so reinstall never deletes them); copy that
    file into `mod_pack/czero_addon/security_cams/` to keep it. Overrides CZ's spectator mode by
    resetting `pev_iuser1` and hiding the dead player's buttons from the game. Whenever the cameras
    take the view, it sends an empty `StatusText` so the followed player's name from chase cam
    doesn't stay stuck in the middle of the screen. Clicks are read two ways: as buttons in
    PlayerPreThink, and as the spectator commands the client sends instead whenever it thinks it is
    spectating (`follownext 0/1` = left/right click, `specmode` = jump; both blocked while on the
    cameras). A second switch within 0.15 s is ignored so one click never skips two cameras. L (`cam_chase`)
    switches a dead player between the cameras and the game's free chase cam (OBS_CHASE_FREE) and
    back; the choice is remembered per player until reconnect. Yellow DHUD hint on the right:
    "Click: Change camera / L: Free chase camera" (cameras) or "L: Security cameras" (chase cam).
    Nothing on maps without cameras.
  - `hotkeys_hud` – sticky key list on the left, right below the stats box, for alive humans, small
    normal HUD text. It uses the stats box's position (`amx_hudcol_y`) and starts with as many empty
    lines as that player's stats box has (+1 gap), read from stats' public `stats_lines(id)` via
    `callfunc`; refreshed every 0.25 s so it follows the box. Each line is green when
    its script is on, red when off (no On/Off words): green lines in channel 2, red lines in channel 4,
    same position, empty lines as placeholders:
    "Pause Script (P)", "Camera Script (I) (click change camera)", "Undead Script (K)",
    "Lifesteal Script (amx_lifesteal_pct 3)" (shows the current value; green while > 0),
    "Hide Data (O)" (always green), "Player Weapons (J)". Not shown to players who hid the data with O. A `%d` in
    `g_Keys` is replaced by that line's cvar value.
    It only reads the other scripts' on/off cvars; a new script gets a line in its `g_Label/g_Cvar/
    g_Keys` tables.
  - `lifesteal` – every player (bots too) heals `amx_lifesteal_pct` % (default 3; 0 = off, set it in the console) of the
    damage they really deal to enemies (victim's actual health loss, so no overkill), capped at max
    health, fractions carried over. No team/self damage. Humans see a green DHUD "+N" next to the (cvars `amx_lifesteal_x/y`, default 0.51)
    crosshair (0.5 s, then 0.5 s fade; hits within 0.15 s summed). No hotkey (J was
    dropped: setting the cvar to 0 already turns it off). Healing above 10 HP ends last_breath's countdown or its
    protection (last_breath checks the health itself). Nothing happens at full health. `amx_lifesteal_debug 1` explains every hit in the bottom-left text area and the console
    (damage, heal, or why there was no heal).
  - `blood_hits` – blood size by body part: headshot `amx_blood_head` (22, one big burst per shot), body at
    most `amx_blood_body` (9), legs at most `amx_blood_legs` (3); `amx_blood_on 0` = the game's own sizes.
    During `Ham_TraceAttack` it rewrites the size in the game's `TE_BLOODSPRITE` message. Headshots on a
    helmet (sparks, no blood in the game) get a burst sent by the plugin. Hooks bots separately.
  - `round_modes` – "Σαψαλικο mode": bonus rounds between the normal ones, chosen in Create Server > Game tab
    before the map starts, with one list = cvar `amx_bonus`: 0 off, else 1 + mode * 4 + frequency (mode 0
    1HP + grenades only, 1 1HP + a random pistol per player; the game uses the number as
    the list position: no gaps, and rename the cvar when the list changes (it was `amx_saps`), else old choices show blank; frequency 0-3 = after
    2/3/5/10 normal rounds; the bonus round itself isn't counted). Each player's gear is saved at the start
    of the bonus round and given back in the next one, dead or alive; no buying and no knife in it. A CT win scores as usual; a terrorist win gives no point
    (`m_iNumTerroristWins` is put back, only if it matches the score just sent) and shows "Αχρηστοι...". Grenades
    and spare pistol ammo never run out and the round's weapon can't be dropped; CZ bots don't throw them by themselves, so the plugin aims and throws for bots
    (`fw_cmdstart`). One list on purpose: that screen can't hide,
    disable or separate rows (no dividers), every row is a setting. The entry lives in
    `mod_pack/server_options.scr` (numbers must match the plugin), their texts are `Cscz_*` in
    `czero_english.txt`. The game writes the choice to `czero/settings.scr` just before starting the map;
    the plugin reads it from there whenever the file changed (its cvars don't exist yet on the first map).
    1 HP rounds set max health to 1, which stops lifesteal and makes last_breath skip the player.
  - `bounty` – every round a random T bot is wanted (glows red, name shown to CTs at the start); the CT who kills him with
    a headshot gets `amx_bounty_money` (3000). On/off = cvar `amx_bounty`, a checkbox in Create Server > Game tab.
  - `revenge` – the enemy who killed a human is remembered for the next round; killing him in it with a headshot
    gives `amx_revenge_hp` (50) health, also above 100. On/off = cvar `amx_revenge`, a checkbox in the same tab. Neither runs in bonus rounds (they ask
    round_modes' public `bonus_round()`, so keep them after it in plugins.ini); a grudge waits for the round after.
    Until then he glows green only on that player's screen (`FM_AddToFullPack`, hooked only while a grudge is open);
    if he is also the bounty, red and green alternate.
  - `streak` – a human's headshots on enemies in a row, until death, also across rounds: 2 = +500$, 3 = +25 health,
    5 = message to all + gold glow until death. Other kills neither count nor break it; bonus rounds are ignored
    (a death there keeps the streak). On/off = cvar `amx_streak`, a checkbox in the same tab.
  - `surprise_box` – a dead bot leaves a box with `amx_box_chance` % (20), at most 3 per round, none in bonus rounds. The
    first human over it gets one of five equally likely gifts: +10 health, +2000$, all grenades, speed x1.6 for the
    round (re-applied in PreThink because the game resets it; `sv_maxspeed` 400 in listenserver.cfg caps it, and so does the client's own `cl_forwardspeed` 400), or "Μαλλιά" = nothing.
    Model `w_weaponbox.mdl` from Half-Life. On/off = cvar `amx_box`, a checkbox in the same tab.
  - Glow colors: bounty red, revenge green, streak gold, box light blue.
  - Checkboxes in the Game tab also set how a map starts for `amx_cams_on`, `amx_undead_on` and `amx_weapons_on`
    (the J menu, in stats); I and K still switch the first two during play.
  - In Greek texts a headshot is called "τίμπα" (not "κεφαλιά").
  - Choices of the Game tab are read with `include/cscz_menu.inc` (`cscz_read_menu_choice`); it also has `cscz_is_bonus_round()`.
  - `sequentialkills` – disabled; its `misc/*kill.wav` sounds don't exist
- Extra keys are bound in `mod_pack/czero_addon/userconfig.cfg`: P = `pause_toggle`, I = `cams_toggle`,
  K = `undead_toggle`, J = `weapons_table` (pick a player, see their kills per weapon; J was lifesteal_toggle and CZ's "cheer" before), L = `cam_chase`, O = `data_toggle` (each player hides/shows their own
  kill stats + key list; O used to be an unused "next camera" key). Every player can use all of them (no host/admin check). I and K turn
  a script on/off for everyone and show a big DHUD "Camera Script: On/Off (name)" / "Undead Script:
  On/Off (name)" to all. Turning undead off removes active protection. The on/off cvars keep their
  value across map changes. P (`pause_toggle`, in hotkeys_hud) announces "* name pressed Pause" and
  makes the host (player 1, the listen-server admin) run `amx_pause`, which needs admin rights.
  Plugins can't see keys that aren't game actions; bind them to a plugin command instead.
- HUD channels (only 4 exist, one color per message): 1 stats, 2 hotkeys_hud green lines,
  3 wallhack, 4 hotkeys_hud red lines. A message can't mix colors, so lines of two colors need two
  channels. Other text (last_breath, security_cams title and key hint, lifesteal "+N", on/off messages) uses DHUD
  (big text, fixed size, separate 8 slots, re-sent periodically because it can't be updated in place).
- CZ bots are a separate player class (CCSBot) with their own virtual functions: `RegisterHam(..., "player")`
  only hooks humans. To catch events on bots too (e.g. damage TO a bot), also call
  `RegisterHamFromEntity` on the first bot that joins (see lifesteal `hook_bots`).
- Always print prepared text with a format: `show_hudmessage(id, "%s", buf)`. Passing the buffer as
  the format eats `%` signs and breaks on names containing `%`.

## Network (LAN games)

- The engine defaults (`sv_maxupdaterate 30`, client `rate 30000`) choke on busy open maps like
  `fy_$2000$` (~140 entities in view + 20 players): friends on the LAN see stutter, while the host
  (no network) doesn't. `COPY TO ROOT CZERO/listenserver.cfg` (run at every map start) sets
  `sv_maxrate 100000`, `sv_minrate 25000`, `sv_maxupdaterate 100`, `sv_minupdaterate 30`;
  `userconfig.cfg` sets `rate 100000`, `cl_updaterate 100`, `cl_cmdrate 100` for every player.
- To check a lag report: `net_graph 3` on the lagging player's PC; "choke" or "loss" above 0 means
  network limits, a low fps value means drawing/CPU.

## Sounds

- WAV, PCM 16-bit, mono, 22050 Hz, short; lowercase ASCII file names.
- A plugin must `precache_sound()` it in `plugin_precache` and play it with `client_cmd(0, "spk ...")`.
- Hostage voices: `czero/sound/hostage/<situation>/`. The mod replaces all of them with `nenene.wav`
  (made +6 dB louder with a soft limiter: average -13 -> -7.6 dBFS, peaks just under full scale)
  except `hpain`, `hgrenade`, `hflash`, `hsmoke` (those stay original).
- "Fire in the hole" = `sound/radio/ct_fireinhole.wav` (used by both teams).

## Text

- Radio menus and radio chat lines: `mod_pack/czero_addon/titles.txt` (UTF-8). A radio phrase appears
  twice: in the menu block (e.g. `RadioC`) and in its message block (e.g. `Enemy_spotted`); edit both.

## Maps

- Map names must keep their game-mode prefix (`de_`, `cs_`, `fy_`, ...): the client buy menu shows
  the defuse kit only on `de_` maps (`de_useonly` in `resource/UI/BuyEquipment_CT.res`). A `0_`
  prefix for sorting was tried and dropped for this reason. Favourites: `fy_$2000$`,
  `cs_apartments`, `fy_iceworld`, `cs_minitaly_fixed`, `cs_minitaly_dafto`, `de_truth`.
  When renaming a map, rename all its files (`.bsp .nav .res .txt _detail.txt overviews/*`,
  `security_cams/*.ini`) and fix names inside `.res` and overview `.txt` files.
- Every map needs a `.nav` for CZ bots, otherwise bots "learn" the map during play and it lags.
  Generate: load the map without bots and run `bot_add` (not `bot_nav_analyze`, which only works on
  an existing nav), wait until it saves `czero/maps/<map>.nav`, then copy it into the repo.
- A `.nav` is tied to the exact `.bsp` file size. Edit a `.bsp` only in place with the same size
  (e.g. entity text padded with spaces outside quotes), or regenerate the nav afterwards.
- `fy_$2000$` sky was changed from the missing `catalane` to `dust`.
- `cs_minitaly_dafto` is a remix of minitaly (the user preferred this over a generated map: it keeps
  minitaly's look). `scripts/mapgen/minitaly_remix.py` decompiles `cs_minitaly_fixed.bsp` (Unified
  SDK MapDecompiler in the `cs modding` folder) into `scripts/mapgen/build/remix/base.map`, applies
  the changes in `apply_changes()`, compiles with VHLT (`C:\Program Files\J.A.C.K\halflife`) and
  copies the `.bsp` into `mod_pack`. Run: `python -I scripts/mapgen/minitaly_remix.py`.
  - Changes so far: two-floor middle house carved out of the solid block between the west street
    and the T square (4 hostages, ground floor -4, upper floor 96), wooden bridge from its upper
    door across the T square to the east walkway (z 96), and a closed house front across the west
    street at y ≈ -1216. The original single hostage is removed.
  - Tools in the script: `carve_world(box, wall, floor, ceil)` cuts empty space out of any brushes
    (convex CSG subtraction), `add(box(...))` adds Valve-220 brushes, `stairs(...)`, `light(...)`.
  - Decompiler quirks handled in the script: the welcome `game_text` (`http://` read as a comment)
    and duplicate door origins. Decompiled brush points are ~1e6 away; use `brush_bounds()`.
  - Every rebuild changes the `.bsp` size, so its `.nav` must be regenerated in-game afterwards.
- Checking maps without the game: `scripts/mapgen/bsp_probe.py` (floor heights at points / as a
  grid) and `scripts/mapgen/bsp_topdown.py` (top-down floor image, `ZLO`/`ZCUT` height band).

## Spray logo

- Source picture: `art/spray_julmaya.png` (64×64, bright = logo, black = transparent).
  `python -I scripts/make_spray.py` builds from it, the same way the game's options menu does:
  - `czero_addon/logos/julmaya.bmp` – grayscale logo (palette entry i = gray i): shows in
    Options > Multiplayer with a preview
  - `czero_addon/logos/remapped.bmp` and `COPY TO ROOT CZERO/tempdecal.wad` – the logo in the chosen
    color: palette entry i = int(color * i / 256), measured on the game's own files (Orange =
    255 120 24; Light blue "#Valve_Ltblue" = 0 167 255 is used). tempdecal.wad = one lump `LOGO`,
    type `0x40`, 6296 bytes, same layout as the game writes.
- `userconfig.cfg` sets `cl_logofile "julmaya"` and `cl_logocolor "#Valve_Ltblue"`, so pressing OK in
  Options rebuilds exactly the shipped spray. Nothing is read-only any more: the old read-only
  tempdecal trick caused "could not save" errors. The installer clears read-only on everything it
  copies (`$ReadOnlyDest` is empty).
- Removed on purpose: `pldecal.wad` (the game ships none; the mod's had the broken `{NEW`/0x43 format),
  the old `COPY TO ROOT CZERO/logos/remapped.bmp` (a different picture), duplicate tempdecal copies.
- Game logos are always one color (the menu tints a gray ramp), so a multi-color spray isn't possible
  through the menu.
- `custom.hpk` is the game's spray cache; keep it writable.

## Blood

- Blood in the air on a hit: `czero_addon/sprites/bloodspray.spr` (burst) + `blood.spr` (drops), made by
  `python scripts/make_blood.py` (needs numpy, so no `-I`). They override the originals in `valve/sprites`. The engine
  takes the speed from the frame count (keep it) and the on-screen size from the frame size. `DARK` = how dark the red is.
- Blood on walls: the `{blood*` decals in `czero_addon/decals.wad` (separate, already realistic).

## Images

- Menu background: `czero_addon/resource/background/800_<row>_<col>_loading.tga`, a 4×3 grid of
  256×256 tiles drawn at 1024×768 (`czero/resource/BackgroundLayout.txt`). Tiles the mod doesn't
  ship come from the game. The version text ("Version: 5.0.0") is in `800_1_d`.
- TGAs are RLE (type 10), 24/32-bit. No Pillow installed; use a small pure-Python TGA reader/writer
  and keep the original type, bit depth and trailer when writing back.
