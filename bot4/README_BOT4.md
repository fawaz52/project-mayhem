# Bot 4 — UI, progression, player data (PROJECT MAYHEM) — bound to SHARED_CONTRACT v1.2.1 + Bot 1 rulings (v1.3.0 in progress)
Everything here is UNTESTED in Roblox Studio (none on the box). Only the pure-Luau data/layout logic was run (29 tests, below).

## Box audit (first thing done)
At start: no SHARED_CONTRACT.md, design bible or attachments existed in /workspace, /home/box (only agent tooling). Contract v1.1.0 → v1.2.0 → v1.2.1 appeared later in /workspace/mayhem; adapter was remapped each time. No design bible exists, so hero names beyond contract §5 are not verified.

## Files → Explorer locations (paths = OWNERSHIP.md owner paths; copy into /workspace/mayhem/src, Bot 1 merges)
| File (under bot4/src) | Explorer |
|---|---|
| ReplicatedStorage/Shared/UI/ContractAdapter.luau | ReplicatedStorage/Shared/UI/ContractAdapter (ModuleScript). **Only file that knows other bots' names.** |
| .../Shared/UI/Theme.luau, LayoutRules.luau | ReplicatedStorage/Shared/UI/{Theme,LayoutRules} |
| .../Shared/Data/Schema.luau, Progression.luau | ReplicatedStorage/Shared/Data/{Schema,Progression} |
| ServerScriptService/Server/Data/PlayerData.luau, ReceiptProcessor.luau | ServerScriptService/Server/Data/ (ModuleScripts, no Roblox requires: injectable) |
| ServerScriptService/Server/Services/DataService.luau, ShopService.luau | ServerScriptService/Server/Services/ (lifecycle tables) |
| StarterPlayer/StarterPlayerScripts/Client/UI/{UIMain,Root,Kit,Motion,InputDevice}.luau | StarterPlayerScripts/Client/UI/ |
| .../Client/UI/Screens/{Hud,Scoreboard,Results,Lobby}.luau, Client/UI/Input/{TouchButtons,ControllerFocus}.luau | StarterPlayerScripts/Client/UI/Screens, /Input |
| .../Client/Settings/{Prefs,SettingsMenu}.luau | StarterPlayerScripts/Client/Settings/ |
| dev/HudPreview.client.luau, proposed/Config_Economy_section.luau, default.project.json, tests/ | NOT part of build (dev smoke test, Config patch, preview Rojo project, tests) |

**Integration steps for Bot 1:** (1) in `init.server.luau` list append `require(Services.DataService)` then `require(Services.ShopService)` AFTER MatchService/ScoreService (DataService reads `services.MatchService/ScoreService`); `ServiceLoader.destroy` → `DataService:Destroy()` runs BindToClose-safe shutdown (≤25 s). (2) `Client/init.client.luau`: `require(script.UI.UIMain).start()`. (3) Apply `proposed/Config_Economy_section.luau` to `Config.Economy`. (4) Do not assign `MarketplaceService.ProcessReceipt` anywhere else (ShopService owns it). (5) Optional Studio smoke: `dev/HudPreview.client.luau`.

## Contract mapping (v1.2.1) — see ContractAdapter.luau, every tag there
Bound: remotes in `ReplicatedStorage/Remotes` (MatchStateChanged, ScoreUpdated, EliminationFeed, MatchResults, TeamAssigned, RespawnTimer); states Lobby/Intermission/Countdown/Active/Results; teams Red/Blue (+Spectator); `Mayhem_*` actions; IDs `hero_vanguard`, `hero_eclipse_reaper`, `rifle_r1`, `sword_s1`, `reaper_*`; schema §8; reasons TargetScore/TimeUp/EmptyTeam/Aborted/BothTeamsEmpty; ScoreLimit 75, MaxPlayers 12.
Combat data is read-only from Bot 2: `Client/Combat/CombatState` signals (preferred) or `ReplicatedStorage/CombatPresentation` Bindables (fallback). Health comes from the local Humanoid (no health remote exists).
**CONFIRMED by Bot 2:** Recoil(pitchDeg, yawDeg) in degrees, DryFire(weaponId), AimChanged(isAiming) are local BindableEvents in `ReplicatedStorage/CombatPresentation` (bound nil-safe, retried until present, independent of CombatState). **CR-5 confirmed:** `PlayerScripts/Client/Combat/InputActions`, `Trigger(name, state)`; Crouch = hold on keyboard/controller, toggle on touch; crouch while sprinting starts the slide. Sprint/Crouch/Jump/ShoulderSwap handlers pending (milestone 2): touch buttons show "SOON", send nothing (`Adapter.ActionHandlers`, flip to true when shipped). **Still ASSUMED:** AmmoSync ackSeq unused by HUD; `CombatState` DamageTaken/AbilityCooldown signals (hooked if present).

## UI behaviour summary
- HUD: health (bar+number+"LOW"), ammo/reload/melee/EMPTY cue, score Red●/Blue◆ with labels, timer, "First to 75 · tie = Draw", respawn banner (all states except Results), spectator banner for the 12-player overflow, kill feed (suicide rows show no killer/credit), damage-direction markers (static under Reduced Effects), connection loading/error strip. Centre stays empty. Ability slots Q/E/X are DISABLED "Soon (1b)" until a real cooldown event arrives (CooldownSync deferred).
- Scoreboard (hold Tab / Select / tap score bar): roster only; K/D shown "–" until CR-4.
- Results: winner badge+label, reason text (TargetScore, TimeUp tie=Draw, EmptyTeam forfeit, Aborted), per-player K/D, credits delta from server profile, Play Again disabled+honest label ("queued automatically") until CR-2.
- Lobby: Play (disabled, honest), hero select (Eclipse Reaper disabled: abilities 1b), loadout display, Shop/Quests/Ranked disabled with reasons, help card, Settings; save-status warnings.
- Settings: sensitivity, aim sensitivity, master/sfx/music, UI size, Reduced Motion, Reduced Effects, invert Y, crouch toggle, kill feed, shoulder, touch layout editor. Says "NOT saved" until CR-1.
- Touch buttons: Fire/Aim/Jump/Reload/Swap/Melee/Sprint/Crouch/Q/E/X/ShoulderSwap, movable (Fire too), size +/-, saved layout, **clear-centre rule** (`LayoutRules`, applied to defaults, saved layouts and drags), no combat logic; inert (not crashing) if Bot 2's module is absent.
- Team cues are shape + label (Red circle, Blue diamond); safe area via `ScreenGui.ScreenInsets = DeviceSafeInsets`; UIScale by viewport height with min text/touch floors; controller focus via GuiService.SelectedObject, focus ring on every widget.

## Player data
DataStore `PlayerData_v1`, key `Player_<UserId>`. Stored record (envelope = CR-3): `{recordVersion=1, lock={sessionId,jobId,t}|nil, profile={...}}`.
Profile (contract §8, schemaVersion 1): `credits, stats{eliminations,deaths,matches,wins}, settings{sensitivity,aimSensitivity,invertY,toggleCrouchPC,touchLayout?,shoulder,master,sfx,music}, loadout{hero,primary,melee}, inventory{cosmetics,equipped}, tutorialDone, lastSaved` **plus CR-3 additions** `settings.{reducedMotion,reducedEffects,uiScale,showKillFeed}`, `transactions{ids,order}`, `receipts{ids,order}` (additive, filled by defaults).
Migrations: `Schema.MIGRATIONS[n]` n→n+1, pure; unversioned or FUTURE version → load refused, guest read-only, **nothing written** (contract: read-only, never overwrite). Retired ids `rifle_basic/sword_basic` → `rifle_r1/sword_s1` remapped on load (no version bump). No v0/v1 production data exists; the migration machinery is tested with a derived v2 fixture schema, not a fake shipped version.
Safety: UpdateAsync-only; lock via sessionId with 180 s stale takeover and 60 s heartbeat; load failure ⇒ guest defaults in memory, `persistable=false`, every write path refuses; per-key FIFO queue (a save retries to completion before the next starts); budget wait via `GetRequestBudgetForRequestType(UpdateAsync)`; exponential backoff 1,2,4,8,16 s; autosave 30 s; `Destroy`/BindToClose releases all in parallel ≤25 s; rewards idempotent via txId `match:<matchId>:<userId>` (bounded 200 window); receipts keyed by PurchaseId (bounded 500), saved before `PurchaseGranted`, cosmetics-only enforced, **disabled** (`Adapter.Commerce.LivePurchasesEnabled=false`, no real product IDs). No pay for Aborted/BothTeamsEmpty/EmptyTeam.

## Tests actually run (luau from github.com/luau-lang/luau release, `tools/luau tests/run.luau`)
Saved in tests/last_run.txt: **37 passed, 0 failed** — migration, future/unversioned refusal, load-failure no-overwrite, backoff timing, duplicate reward, bounded dedup, duplicate receipt, receipt save-failure redelivery, retry ordering, budget wait, lock contention, stale takeover/LockLost, shutdown + deadline, settings/loadout/equip sanitizers, retired-id remap, reward cap, touch clear-centre rule (grid × 5 viewports + default layout). Also `luau-compile` on every src file (syntax OK) and `luau-analyze` (only Roblox-global "unknown" noise + style lints).
**UNTESTED (need Studio):** all client UI rendering/layout/scaling, safe-area insets, controller focus, touch dragging/editor, input-device switching, ContractAdapter binding to real remotes/CombatState, DataService against a real DataStore (Studio API access), ProcessReceipt wiring, BindToClose timing, `GuiService`/`UserInputService` members (docs pages were unreachable; written from memory), Enum.DataStoreRequestType.UpdateAsync (confirmed to exist in docs). Docs verified: MarketplaceService receipt pattern (PurchaseId via UpdateAsync, NotProcessedYet), ProductPurchaseDecision, ScreenInsets enum, DataStore limits/error codes.

## Update 2 — Bot 1 rulings applied (CR-1..CR-7)
| CR | Ruling | What changed |
|---|---|---|
| CR-1 | Approved | `Approved.Bot4Remotes=true`. Server validates: rate (token bucket), payload size/shape (`Schema.isSmallTable`, string/arg-count checks), catalog IDs, ownership, known cosmetic slot. |
| CR-2 | Deferred | No Play / Play Again buttons. Lobby: "Waiting for players X of 2". Results: "Next round starts automatically — back to lobby in N s". `RequestPlay` + `Adapter.requestPlay` removed; `Approved.PlayRequest` stays false. |
| CR-3 | Approved | Store name: SSS attribute `MayhemDataStoreName` > `Config.Data.StoreName` > `PlayerData_v1` (`_STUDIO` suffix in Studio). Key prefix `Config.Data.KeyPrefix`. Tests must set a separate name. |
| CR-4 | Approved | `Approved.LiveScoreboard=true`; client accepts Bot 1's bare list `{userId,team,kills,deaths}` (or `{rows=}`), names resolved from Players, capped 24 rows. |
| CR-5 | Confirmed by Bot 2 | see "CONFIRMED by Bot 2" above; Sprint/Crouch/Jump/ShoulderSwap handlers pending (milestone 2). |
| CR-6 | Provisional | Economy values labelled provisional placeholders. |
| CR-7 | Approved | `Client/Settings/Prefs` (`Prefs.settings`, `Prefs.Changed`) is the published read API. |
- **Guest mode:** failed/locked/incompatible load or lost lock ⇒ read-only guest, never kicked (the old lock-lost kick was removed), nothing written, no rewards; Lobby text + a global top banner (`Root.guestBanner`) say so.
- **Health** = local `Humanoid.Health` (unchanged). **Rewards:** `Progression.paysCredits` whitelist: only TargetScore and TimeUp pay; Aborted, BothTeamsEmpty, EmptyTeam and unknown reasons pay nothing.
- **Placeholder cosmetic catalog** in `Adapter.Catalog.Cosmetics` (5 entries, names prefixed `[PLACEHOLDER]`, `cosmeticOnly=true`, no stat fields, credit prices provisional) + `CosmeticSlots`. Shop button stays disabled; `Commerce.LivePurchasesEnabled=false`, `Products` empty. Real art/IDs/prices and the Eclipse Reaper unlock rule await the design bible and real product IDs.
- **Review findings:** (superseded: Bot 5 posted `mayhem-qa/REVIEW_bot4_v1.md`; see "Review v1 fixes" below.) Bot 5's combat review N-12 (old weapon IDs) is already fixed in code (`rifle_r1/sword_s1`, retired IDs remapped on load; the README/ids in old text above are stale). Own audit found and fixed: `validateEquip` accepted any slot name (now must be a known `CosmeticSlots` entry, also for unequip); DataService LockLost kicked the player (now read-only guest + banner); SettingsUpdate/LoadoutUpdate had no payload-size guard; reward reasons were a blacklist (now whitelist).
- **Tests:** tests/*.luau previously required `../../src` (Bot 1's merged copy /workspace/mayhem/src), not bot4/src. Bot 1 later merged everything into /workspace/mayhem/src (now the source of truth); tests run against it again (`../../src`).

## Open change requests / questions
CR-5 (Bot 2). Cosmetic catalog/product IDs/Eclipse Reaper unlock rule (design bible). Place max players must be set to 12 manually (Bot 1).

## Review v1 fixes (Bot 5 REVIEW_bot4_v1.md) — edited in /workspace/mayhem/src, mirrored to bot4/src
| ID | Status | What |
|---|---|---|
| B4-01 | Bot 4 side done; uniqueness is Bot 1's | Key stays `match:<matchId>:<userId>`. `Progression.rewardTxId` treats matchId as an OPAQUE non-empty string (number tolerated); over-long or odd-character ids are replaced by a deterministic hash so the key is always a valid <=64 char id; empty id => no payout. |
| B4-02 | Fixed | `validateLoadout` checks ownership: catalog `starter=true` or `inventory.heroes/weapons[id]==true` (new additive inventory maps, filled on load). Error `NotOwned`. |
| B4-03 | Fixed | `PlayerData:loadWithRetry`: Locked/Failed re-loaded every 30 s for 5 min (not Corrupt/Incompatible); stops on leave/shutdown; DataService pushes ProfileSync after each retry. Never writes defaults. |
| B4-04 | Fixed | Save retries (`abortOnClose`): at shutdown no budget wait, no backoff, one attempt; sleeps are sliced so an in-flight retry stops within ~one request. Non-shutdown schedule 1+2+4+8 s (+budget waits) unchanged. |
| B4-05 | Decided + documented | **Payout rule:** a player is paid after TargetScore/TimeUp iff present on Red/Blue when Results begins AND has a writable profile. Kills/deaths default 0, so a present player with no stat row gets the loss (or win) bonus and `matches+1`. Not paid: leavers, Spectators/overflow, guests, forfeit/aborted endings. Idle-but-present players get the loss bonus (as an idle player with one death did before); values are provisional CR-6. `Progression.settleMatch`. |
| B4-06 | Bot 1's (no action) | |
| B4-07 | Fixed | `resolveStoreName`: in Studio any name equal to the production default (attribute, Config, or default) is forced to `<name>_STUDIO`; other names (test stores) are allowed. |
| B4-08 | Fixed | `isSmallTable` also rejects string keys > 64 chars and NaN/inf numbers. |
| B4-09 | Fixed | `Prefs`: changes made while the profile is not writable are queued (`Prefs._pending`), guest/loading snapshots no longer overwrite local settings, queue is flushed as one SettingsUpdate when the server reports persistable. |
| B4-10 | Partly | recordVersion now validated (missing => Corrupt guest, future => Incompatible, nothing written). Contract §5/§8 text and combat files still saying `rifle_basic` are Bot 1 / Bot 2 (N-12, MC-05). |
| B4-11 | Not Bot 4 | Combat merge into src: Bot 1 / Bot 2. |
Schema note for Bot 1 (additive, no version bump): `inventory.heroes = {}` and `inventory.weapons = {}` (unlocked non-starter ids).
Tests: `cd bot4 && ../tools/luau tests/run.luau` => 49 passed (last_run.txt).
