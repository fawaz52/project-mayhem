# PROJECT MAYHEM - Studio Test Guide (beginner)
**Status: everything here is UNTESTED.** Nothing has ever run in Studio. Expect errors; reporting them is the point.
**Use a NEW test place only.** File > New > Baseplate, then File > Save to Roblox As... name it `Mayhem TEST`. Never use your live game.
Repo: github.com/fawaz52/project-mayhem (or the `/workspace/mayhem` folder). Work from a download of it.

## 0. Layout (from default.project.json)
- `src/ReplicatedStorage/Shared` -> ReplicatedStorage.Shared
- `src/ReplicatedStorage/Combat` -> ReplicatedStorage.Combat
- `src/ServerScriptService/Server` -> ServerScriptService.Server (a Script, from `init.server.luau`, with ModuleScripts inside)
- `src/StarterPlayer/StarterPlayerScripts/Client` -> StarterPlayerScripts.Client (a LocalScript, from `init.client.luau`)
- `map/SnowdaySuburb_Graybox.lua` is NOT synced; you run it by hand (step 2).
- `tests/`, `tools/`, `bot4/`, `assets/` are not needed in Studio.

## 1A. Install with Rojo (recommended if you can install tools)
1. Install Rojo 7 (rojo.space/docs) and the Rojo Studio plugin (Plugins tab > Manage Plugins, or Creator Store "Rojo").
2. In a terminal: `cd project-mayhem` then `rojo serve`. It prints a port (usually 34872).
3. In Studio (test place) click Plugins > Rojo > Connect, then Sync In.
4. Check Explorer matches section 0. Folders/scripts missing = report it.
(Untested: Rojo version compatibility with `.luau` files; use Rojo 7.4+.)

## 1B. Install manually (no tools)
Create the items in Explorer (right-click > Insert Object), paste each file's contents into the script (double-click it, Ctrl+A, paste). Names have no `.luau`.
1. ReplicatedStorage: insert Folder `Shared` and Folder `Combat`. Mirror the subfolders (`Data`, `UI`) as Folders.
   Every file under `Shared/` and `Combat/` = **ModuleScript** with the file name (e.g. `Config`, `Remotes`, `Contract`).
2. ServerScriptService: insert a **Script** named `Server`, paste `init.server.luau` into it. **Parent the following under that Script**: folders `Core`, `Logic`, `Services`, `Data`, `Combat`; every `.luau` in them is a **ModuleScript** (e.g. Services > `MatchService`).
3. StarterPlayer > StarterPlayerScripts: insert a **LocalScript** named `Client`, paste `init.client.luau`. Under it put folders `UI` (with `Screens`, `Input`), `Settings`, `Combat`; every file is a **ModuleScript**, EXCEPT `Combat/WeaponController.client.luau` which is a **LocalScript** named `WeaponController`.
4. Keep the nesting exact: scripts find each other by path (e.g. ServerScriptService.Server.Services.TeamService). A wrong place causes "not a valid member" errors.
There are ~45 scripts; this takes a while. Rojo is much easier.

## 2. Build the map
1. View > Command Bar (opens at bottom).
2. Open `map/SnowdaySuburb_Graybox.lua` in a text editor, copy everything, paste into the Command Bar, press Enter.
3. Expect Output line: `[Bot3] Built Map: ... blockers, ... decor, ... spawn markers`. Expected spawns include Spawn_Red_##, Spawn_Blue_##, Spawn_Lobby_01..12. (UNTESTED; claimed 226 parts.)
4. Check Workspace > Map exists. Do this once, in Edit mode (before pressing Play). Delete the default Baseplate's SpawnLocation if it exists.
5. Save the place (Ctrl+S).

## 3. Set Max Players to 12 (manual)
Home tab > Game Settings > Players (or File > Game Settings > Players) > Max Players = 12. Save. Note: for an unpublished local test this may not matter, but set it anyway.

## 4. Run a multi-player test
1. Test tab > Clients and Servers > set **Players = 2** (try 4 if your PC copes) > click **Start** (local server + 2 clients).
2. Three windows open: Server and two clients. Use `MinPlayersToStart = 2`, so a match should start after ~15 s intermission + 5 s countdown (proposed values).
3. Controls: Left mouse = fire, Right mouse = aim, R = reload, 1 = rifle, 2 = sword, F = melee, Tab = scoreboard.
4. Open the **Output** window (View > Output) in the server window AND each client; look for red errors and yellow warnings.
5. Solo fallback: only if 2 players fail, set `DevSolo = true` in `ReplicatedStorage.Shared.Config`, and report that you did.

## 5. Checklist (note PASS / FAIL / NOT SEEN for each)
1. Output on start: any red errors/yellow warnings? Copy exact text (first 10). Expected line: `[Mayhem] server bootstrapped`.
2. Spawns: do players appear on the raised lobby pad (Spawn_Lobby)? Then on Red/Blue spawns when the match starts?
3. Teams: are the 2 players on opposite teams (Red vs Blue)? What does `MayhemTeam` show (select Player in Explorer during play)?
4. Rifle: does it fire, show ammo, reload? Does the sword swing (key 2, then click)?
5. Hit registration: shoot the other player in the **head** and in the **body**; does their health drop, are head hits larger? Also hit them through cover (should be blocked) and a teammate (should not hurt).
6. **N-03 / N-18 hitbox check:** In the server window, expand Workspace > [other player's character]. Is there `Hitbox_Head` (under/welded to Head) and `Hitbox_Body` (welded to UpperTorso)? Do they follow the character when it walks and after respawn? Are there duplicates or a "missing Hitbox" warning (N-17) after respawn? Does a shot at the character's edges register or miss unfairly? (Hitbox sizes are ASSUMED.)
7. Score: does the HUD/scoreboard (Tab) show kills? Play until the score nears 75 or 7 minutes pass (ScoreLimit = 75; do not edit scripts to speed this up unless you note it). Does the match end at 75 or 7 minutes, with the right winner?
8. Results screen: appears? Winner correct? Does it return to the lobby and start a new round?
9. Respawn: after dying, do you respawn at a team spawn, with brief protection (ForceField), and with the weapon again?
10. Anything odd: stuck, invisible walls, can't move, UI overlapping, lag.

## 6. Paste results back (copy this template)
```
STUDIO TEST RESULT
Date/Studio version:
Install path used (A Rojo / B manual):  Players tested:  DevSolo used (y/n):
1 Output errors/warnings (paste text):
2 Lobby spawns / match spawns:
3 Teams:
4 Rifle / sword:
5 Head hit / body hit / cover / teammate:
6 N-03 N-18 hitboxes (present? follow? duplicates?):
7 Score reached / match end:
8 Results screen / next round:
9 Respawn:
10 Other notes (screenshots welcome; no passwords/keys):
```
Safety: do not publish this place or paste any keys. Everything above is UNTESTED.
