-- PROPOSED patch for Bot 1 (CR-6): replace `Config.Economy = {}` in Shared/Config.luau with this section (Bot 4's section).
Config.Economy = {
	CreditsPerElimination = 10,
	CreditsWinBonus = 50,
	CreditsLossBonus = 20,
	CreditsMatchCap = 400, -- server-side per-match sanity cap
}
