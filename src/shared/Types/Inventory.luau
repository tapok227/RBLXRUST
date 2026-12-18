--!strict
-- Типы домена (реэкспортируются из Types/init.luau; импортируй через Shared.Types).

export type ItemType = "Resource" | "Tool" | "Consumable" | "Blueprint"

export type ItemConfig = {
	Name: string,
	Type: ItemType,
	MaxStack: number,
}

export type ItemId = string

export type Slot = {
	Id: ItemId,
	Count: number,
	-- Патроны в магазине огнестрела (только сервер, клиенту не отправляется); nil = пусто.
	Mag: number?,
}

export type InventorySlot = Slot

export type Inventory = { [number]: Slot? }

export type EquipmentMap = { [string]: InventorySlot? }

export type ContainerData = {
	ContainerId: string,
	OwnerUserId: number?,
	OwnerName: string,
	MaxSlots: number,
	Slots: Inventory,
	ExpiresAt: number?,
	IsPersistent: boolean?,
}

export type SurvivalStats = {
	Health: number,
	Hunger: number,
	Thirst: number,
	WellFedEndTime: number?,
	WellFedStaminaMult: number?,
}

export type ConsumableConfig = {
	Health: number,
	Hunger: number,
	Thirst: number,
	Stamina: number?,
	UseCooldown: number,
	BuffDuration: number?,
	MaxStaminaBonus: number?,
}

export type LootContainerState = {
	ContainerId: string,
	OwnerName: string,
	Slots: Inventory,
	ExpiresAt: number,
}

export type ItemBatchEntry = {
	Id: string,
	Count: number,
}

export type ToolCategory = "Tree" | "Rock" | "Ore" | "Build"

export type ToolConfig = {
	Power: number,
	Cooldown: number,
	PreferredNodeType: ToolCategory,
	BonusMultiplier: number,
}

export type NodeType = "tree" | "stone_node" | "metal_node"

export type NodeConfig = {
	Name: string,
	Category: ToolCategory,
	MaxHp: number,
	ResourceId: string,
	YieldPerHit: number,
	BonusOnDestroy: number,
	RespawnTime: number,
}

export type NodeClientState = {
	Hp: number,
	MaxHp: number,
	Depleted: boolean,
}

export type Ingredient = {
	Id: string,
	Count: number,
}

export type RecipeConfig = {
	Id: string,
	ResultId: string,
	ResultCount: number,
	CraftTime: number,
	RequiredWorkbench: number,
	Station: string?,
	RequiresBlueprint: boolean,
	ResearchCost: number,
	Ingredients: { Ingredient },
}

export type CraftingState = {
	RecipeId: string,
	StartTime: number,
	EndTime: number,
}

export type RecycleOutputEntry = {
	Id: string,
	Count: number,
}

export type RecyclerState = {
	RecyclerId: string,
	Name: string,
	EfficiencyMultiplier: number,
	IsRunning: boolean,
	InputSlots: Inventory,
	OutputSlots: Inventory,
	Progress: number,
	Position: Vector3,
}

export type ResearchTableState = {
	TableId: string,
	Name: string,
	Position: Vector3,
}

export type ResearchFeedback = {
	Success: boolean,
	Message: string,
	RecipeId: string?,
}

export type VendorId = "recycler" | "weaponsmith" | "quartermaster"

export type VendorOfferMode = "Buy" | "Sell"

export type VendorOffer = {
	OfferId: string,
	Mode: VendorOfferMode,
	GiveId: string,
	GiveCount: number,
	ReceiveId: string,
	ReceiveCount: number,
}

export type VendorConfig = {
	Id: VendorId,
	Name: string,
	RoleTitle: string,
	AccentColor: Color3,
	Description: string,
	Offers: { VendorOffer },
}

export type VendorTradeFeedback = {
	Success: boolean,
	Message: string,
	VendorId: string?,
	OfferId: string?,
}

return {}
