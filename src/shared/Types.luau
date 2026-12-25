--!strict

export type PhaseType = "CYAN" | "MAGENTA"

export type ToastKind = "info" | "success" | "warn" | "error" | "gold"

export type TrailItem = {
	id: string,
	name: string,
	cost: number,
	description: string,
	colors: { Color3 },
	lifetime: number,
	lightEmission: number,
}

export type UpgradeItem = {
	id: string,
	name: string,
	cost: number,
	description: string,
}

export type PlayerData = {
	Shards: number,
	BestTime: number?,
	OwnedTrails: { string },
	EquippedTrail: string,
	OwnsDoubleJump: boolean,
	Completions: number,
}

export type PlayerStateSnapshot = {
	Shards: number,
	CurrentStage: number,
	BestTime: number?,
	RunActive: boolean,
	ElapsedTime: number,
	FinishedRun: boolean,
	OwnedTrails: { string },
	EquippedTrail: string,
	OwnsDoubleJump: boolean,
	Completions: number,
}

export type ShopActionResult = {
	ok: boolean,
	message: string,
	state: PlayerStateSnapshot?,
}

export type RunCompletePayload = {
	finishTime: number,
	bestTime: number,
	isNewBest: boolean,
	bonusShards: number,
	completions: number,
}

export type ToastPayload = {
	text: string,
	kind: ToastKind,
}

export type ShardCollectedPayload = {
	shardId: string,
	amount: number,
	isBonus: boolean,
	position: Vector3,
}

export type ResetMode = "checkpoint" | "speedrun"

return {}
