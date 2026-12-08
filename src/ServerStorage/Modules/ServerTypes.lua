local RS = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local ClientTypes = require(RS.Modules.ClientTypes)
local DataManager = require(ServerScriptService.Data.Modules.DataManager)
local Template = require(ServerScriptService.Data.Template)

local module = {}


-- Re-export shared base types
export type MovementObjData = ClientTypes.MovementObjData
export type MovementObjMethods = ClientTypes.MovementObjMethods
export type MovementObj = ClientTypes.MovementObj

---------------------------------------------
-- Element
---------------------------------------------

export type ElementBase<Data = { [string]: any }> = {
	Name: string,
	Data: Data,
	R: (self: ElementBase<Data>, char: Model) -> (),
	Z: (self: ElementBase<Data>, char: Model) -> (),
	X: (self: ElementBase<Data>, char: Model) -> (),
	C: (self: ElementBase<Data>, char: Model) -> (),
	V: (self: ElementBase<Data>, char: Model) -> (),
	Innate: ((self: ElementBase<Data>, char: Model) -> ())?,
	Mode1Init: ((self: ElementBase<Data>, char: Model) -> ())?,
	Mode2Init: ((self: ElementBase<Data>, char: Model) -> ())?,
	Destory: ((self: ElementBase<Data>, char: Model) -> ())?,
	GetState: (self: ElementBase<Data>, char: Model) -> { [string]: any }?,
}



export type ElementObject = ElementBase<any>


-------------------------------------------------

-- Resonators
-------------------------------------------------


type PhysDamage = "Slash" | "Pierce" | "Blunt"

export type WeaponParent = {
	WeaponArt: (self: WeaponParent, char: Model) -> (),
	Taunt: (self: WeaponParent, char: Model) -> (),
}


export type ResonatorData ={
	HitboxSize:Vector3,
	HitboxOffset: CFrame,
	Assets: {
		Animations :{
			Blink: Animation?,
			Blocked: Animation,
			Blocking: Animation,			
			Idle: Animation,
			UnEquip:Animation?, --- Not all of them have UnEquips (The Vessels)
			Equip: Animation,
			UpperCut: Animation?,
			TryParry : Animation,
			HyprParryLanded: Animation, 
			Hypr_Recover: Animation,
			HyprParryStagger: Animation?,
			ParryLanded: Animation,
			RevengeCounter: Animation,
			GuardBreak:Animation,
			GotParried:Animation,
			Swing: {
				["1"] : Animation,
				["2"] : Animation,
				["3"] : Animation,
				["4"] : Animation,
			},
			Hit: {
				["1"] : Animation,
				["2"] : Animation,
				["3"] : Animation,
				["4"] : Animation,
			},
			Movement: {
				WalkCycles : {
					IsLow: {
						WalkForward: Animation,
						WalkBack: Animation,
						WalkLeft: Animation,
						WalkRight: Animation,
						Sprint: Animation,
					},
					Normal : {
						WalkForward: Animation,
						WalkBack: Animation,
						WalkLeft: Animation,
						WalkRight: Animation,
						Sprint: Animation,
					}

				},

				Dodging : {
					DodgeCancel: Animation,
					InAir : {
						W : Animation,
						A : Animation,
						S : Animation,
						D : Animation,
					},
					Grounded: {
						W : Animation,
						A : Animation,
						S : Animation,
						D : Animation,
						None: Animation,
					},
				}
				
			}
		},

		SFX : {
			Equip: Sound,
			UnEquip:Sound,
			Swing : Sound,
			HyprParrySFX: Sound,
			Hit :Sound,
			Parry: Sound,
			GuardBreak: Sound,
			BlockingStart: Sound,
			BlockingStop:Sound,
			Blocked: Sound,
			Blink: Sound?,
		},

		VFX: {
			Swing: {
				["1"] : Instance,
				["2"] : Instance,
				["3"] : Instance,
				["4"] : Instance,
			},
		},

		Welds :{
			HoldingWeaponWeld :Motor6D,
			IdleWeaponWeld:Motor6D?,
			--- The SecondWeld template is not needed as its kept in the model of the weapon that needs it so it doesnt need to be normalised in a sense
		},

		Model :Instance,
		Model_Broken: Instance?, -- Its ? becuase not a weapons (The Vessels) dont have a _BrokenModel
		

	},


	BaseDamage:number,
	DamageType: {
		Elem : string?,
		Phys: PhysDamage?,
	},
	Durability: number, 
	MaxDurability: number, 
	BlockDmg:number,
	SwingReset:number,
	SwingFade:number,
	Super: WeaponParent?,
	BonusSubStats: {
		PhysPEN: number,
		MagicPEN: number,
		PhysArmour: number,
		MagicArmour: number,
		MaxStamina: number,
		MaxMana: number,
		MaxMF: number,
		CritRate: number,
		CritDmg: number,
		LuckBonus: number,
		SpeedBonus: number,
	},
	Proficiency:string,
	ProficiencyLevel:number,
	WeaponLevel:number,
}

export type ResonatorMethods = {
	WeaponArt: (self:Resonator) -> (),
	Taunt: (self:Resonator) -> (),
	OnM1Hit: (self:Resonator) -> (),
	DamageDurablity: (self:Resonator, Action : string) -> (),
	BreakWeapon:(self:Resonator) ->(),
	RepairWeapon:(self:Resonator) ->(),
	ReturnDmg:(self:Resonator) -> number, --> this might not be need as we just do ResonatorMethods.
	Z: (self:Resonator) -> (),
	X: (self:Resonator) -> (),
	C: (self:Resonator) -> (),
	V:  (self: Resonator) -> (),
}


export type Resonator = ResonatorData & ResonatorMethods

export type WeaponEntry = {
	Name: string,
	WeaponLevel: number?,
	Durability: number?,
	Proficiency: string?,
	ProficiencyLevel: number?,
}


---------------------------------------------
-- PLR
---------------------------------------------

export type PLRData = {
	_cleaned: boolean?,
	Party: PartyInfo?,
	IsReady: boolean,
	Highlight: Highlight?,
	HasMoved: boolean,
	Player: Player,
	Data: DataManager.SlotData,
	GlobalData: DataManager.GenData,
	Settings: DataManager.Settings,
	Character: Model,
	CurrentSlot: string,
	FirstName: string,
	LastName: string,
	HairColor: Color3,
	Weapon: Resonator,
	Element: ElementObject,
	MovementObj: MovementObj,
	Intent: string,
	Stats: {
		VIT: number,
		END: number,
		STR: number,
		SPT: number,
		DEX: number,
		AGL: number,
		WPN: number,
	},
	SubStats: {
		PhysPEN: number,
		MagicPEN: number,
		PhysArmour: number,
		MagicArmour: number,
		MaxStamina: number,
		MaxMana: number,
		MaxMF: number,
		CritRate: number,
		CritDmg: number,
		LuckBonus: number,
		SpeedBonus: number,
	},
	Talents: {},
	Skills: {},
}

export type PLRMethods = {
	Cleanup: (self: PLR) -> (),
	Destroy: (self: PLR) -> (),
	ChangeElement: (self: PLR, newElementName: string) -> boolean,
	IncreaseStat: (self: PLR, statName: string, amount: number) -> (),
	LevelUp: (self: PLR) -> (),
	EquipAccessory: (self: PLR, accessoryType: string, accessoryItem: Template.ItemData?) -> (),
	UnequipAccessory: (self: PLR, accessoryType: string) -> (),
	FirstMovement: (self: PLR) -> (),
}

export type PLR = PLRData & PLRMethods

---------------------------------------------
-- Party (session-only, owned by PartyService)
---------------------------------------------

export type PartyInfo = {
	ID: string,
	IsOwner: boolean,
}

---------------------------------------------
-- NPC
---------------------------------------------

export type NPCData = {
	FirstName: string,
	LastName: string,
	Difficulty: string,
	MobType: string,
	Character: Model,
	Element: ElementObject?,
	Weapon: Resonator,
	Brain: Script,
	Talents: {},
	Skills: {},
	Stats: {},
	SubStats: {
		PhysPEN: number,
		MagicPEN: number,
		PhysArmour: number,
		MagicArmour: number,
		MaxStamina: number,
		MaxMana: number,
		MaxMF: number,
		CritRate: number,
		CritDmg: number,
		LuckBonus: number,
		SpeedBonus: number,
	},
	drops: {},
	MovementObj: MovementObj,
	Intent: string,
	AIObject: {}?,
	_cleaned: boolean?,
	_phaseConn: RBXScriptConnection?,
}

export type NPCMethods = {
	Destroy: (self: NPC) -> (),
	EquipWeapon: (self: NPC) -> (),
	UnequipWeapon: (self: NPC) -> (),
	Start: (self: NPC) -> (),
	Idle: (self: NPC) -> (),
	Attack: (self: NPC) -> (),
	Block: (self: NPC) -> (),
	Unblock: (self: NPC) -> (),
	Dodge: (self: NPC) -> (),
	Parry: (self: NPC) -> (),
	ProgressPhase: (self: NPC) -> (),
	CancelAttack: (self: NPC) -> (),
	CastAblity: (self: NPC) -> (),
	Climb: (self: NPC) -> (),
	WallRun: (self: NPC) -> (),
	AssignGroup: (self: NPC, groupName: string, role: string?) -> (),
	GetGroupName: (self: NPC) -> string?,
}

export type NPC = NPCData & NPCMethods

---------------------------------------------
-- Status check options (combat states)
---------------------------------------------

export type StatusCheckOptions = {
	CheckBlocking: boolean?,
	CheckParrying: boolean?,
	CheckDodging: boolean?,
	CheckHyprParry: boolean?,
	CheckHyprArmour: boolean?,
	CheckSuperArmour: boolean?,
}

return module
