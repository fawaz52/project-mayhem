# CHANGES: lobby menu dismissible (Studio playtest bug)
Bug: "PROJECT MAYHEM" lobby menu could not be closed; "Got it" appeared to do nothing.
- Lobby.luau: added a "Close menu (M)" button; "Got it" now sets a local `helpDismissed` flag so ProfileSync snapshots (guest mode never persists tutorialDone, snapshot resets it) no longer re-show the card.
- UIMain.luau: `menuOpen` state; M or Escape toggles the menu in Lobby/Intermission (not while Settings is open); menu is forced hidden in Countdown/Active and reopens on Lobby/Intermission/Results. Closed menu = layer Visible=false, so it blocks no input.
- ContractAdapter.luau: client "waiting for players X of N" now shows 1 when Config.Match.DevSolo is true (mirrors MatchMachine:MinPlayers).
- Mirrored identically in bot4/src. No contract/remote changes. UNTESTED in Studio.
Solo testing: set `Config.Match.DevSolo = true` in src/ReplicatedStorage/Shared/Config.luau (revert to false for live).
