--!strict
-- Studio debug cash is a display bonus. The persisted cash never includes it,
-- so a save writes the pre-grant amount. Live servers pass inStudio = false.

local StudioCash = {}

export type Wallet = {
	persisted: number,
	bonus: number,
}

function StudioCash.wallet(persisted: number, grant: number, inStudio: boolean): Wallet
	if not inStudio or grant <= 0 or persisted >= grant then
		return { persisted = persisted, bonus = 0 }
	end
	return { persisted = persisted, bonus = grant - persisted }
end

function StudioCash.display(wallet: Wallet): number
	return wallet.persisted + wallet.bonus
end

function StudioCash.spend(wallet: Wallet, amount: number): Wallet?
	if amount < 0 or wallet.persisted + wallet.bonus < amount then
		return nil
	end
	local fromBonus = math.min(wallet.bonus, amount)
	return {
		persisted = wallet.persisted - (amount - fromBonus),
		bonus = wallet.bonus - fromBonus,
	}
end

function StudioCash.savedCash(wallet: Wallet): number
	return wallet.persisted
end

return table.freeze(StudioCash)
