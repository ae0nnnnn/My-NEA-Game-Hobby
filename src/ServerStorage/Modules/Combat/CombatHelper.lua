local module = {}
local RS = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local SS = game:GetService("ServerStorage")
local SoundService = game:GetService("SoundService")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local WeaponEffects = RS.Effects.Weapons
local WeaponSounds = SoundService.SFX.Weapons
local SSModules = SS.Modules
local AnimationsFolder = RS.Animations
local WeaponsAnimations = AnimationsFolder.Weapons

local SoundsModule = require(RS.Modules.Combat.SoundsModule)
local ServerCombatModule = require(SSModules.CombatModule)
local HitServiceModule = require(SSModules.HitService)
local MuchachoHitbox = require(SSModules.Hitboxes.MuchachoHitbox)
local WeaponsStatsModule = require(SSModules.Dictionaries.WeaponStats)
local HelpfullModule = require(SSModules.Other.Helpful)
local Combat_Data = require(ServerStorage.Modules.Combat.Data.CombatData)
local IntentService = require(SSModules.Combat.IntentService)
local CooldownManager = require(SSModules.Combat.CooldownManager)
local Cast = require(RS.Modules.Cast)
local EffectsModule = require(RS.Modules.Combat.EffectsModule)
local MovementData = require(RS.Modules.Movement.Data)
local MovementValidator = require(SSModules.Movement.MovementValidator)

-- Mirrors Keybinds' AirBorneStates: player swings are grounded-only.
local AIRBORNE_STATES = {
	[Enum.HumanoidStateType.Jumping] = true,
	[Enum.HumanoidStateType.Freefall] = true,
	[Enum.HumanoidStateType.FallingDown] = true,
}

-- Stage 1 ByteNet migration: Events.VFX string actions → Net/VFX packets.
local VFX = require(RS.Modules.Net.VFX)
local Net = require(RS.Modules.Net.NetworkModule)

local Connections = {}

local MaxCombo = 4

local FeintFlags = {}
local HitBoxes = {}
local SwingHitLog = {} -- per-swing dedupe: {[Identifier] = {[Humanoid]=true}} — works around MuchachoHitbox multi-part same-frame bug without touching vendored
-- M1 input buffer: single slot per fighter, {[Identifier] = tick stamp}.
-- Mash and hold both funnel here; spam only overwrites. Drained in
-- cleanupSwing if fresher than the window.
local SwingQueue = {}
local SWING_BUFFER_WINDOW = 0.2

-- LANDING-WINDOW BUFFER KILL (2026-11-05): a player who just landed from a
-- qualifying fall (inside GroundBounceLandingWindow with LastFallSpeed >=
-- GroundBounceFallThreshold) must not buffer or drain M1s -- the bounce owns
-- that window, and a queued swing used to refill mid-swing and drain straight
-- through it. The client already stops sending Swing while airborne; this is
-- the server-side lock for holds/mashes that arrive once the player is
-- grounded again. Players only (NPC AI passes npc; never lands bounces).
local function LandingWindowLocksQueue(plr: Player?): boolean
	if not plr then
		return false
	end
	local inWindow, fallSpeed = MovementValidator.WasRecentlyLanded(plr)
	return inWindow and fallSpeed >= MovementData.Data.GroundBounceFallThreshold
end

function module.Attack(char, npc)
	if not char or not char:FindFirstChild("Humanoid") then
		return
	end
	local hum = char.Humanoid
	local HRP = char:FindFirstChild("HumanoidRootPart")
	local torso = char:FindFirstChild("Torso")
	local plr = Players:GetPlayerFromCharacter(char)
	local Identifier = plr or npc

	if not HRP or not torso then
		return
	end

	local RevengeFlag = char:GetAttribute("CanRevenge")

	if RevengeFlag then
		print("I crave revenge")
		module.RevengeCounter(char, npc)
		return
	end

	-- NO AIRBORNE M1 (players only -- NPC AI passes npc and is unaffected):
	-- while airborne a swing must neither execute nor buffer into
	-- SwingQueue (the refill gate below never runs). An air press feeds only
	-- the GroundBounce stamp/wind-up in Keybinds; the client stops sending
	-- Swing while airborne too, so this is the authoritative drop for races
	-- and stale clients. Grounded = the client's AirBorneStates OR real
	-- floor contact: FloorMaterial == Air closes the ledge-frame race where
	-- the humanoid state still reads Landed/Running for a frame after the
	-- feet leave the ground (2026-11-05).
	if plr then
		local humState = hum:GetState()
		if AIRBORNE_STATES[humState] or hum.FloorMaterial == Enum.Material.Air then
			if MovementData.Data.GroundBounceDebug then
				local why = AIRBORNE_STATES[humState] and humState.Name or "no floor"
				warn(string.format(
					"[GroundBounce] server dropped airborne swing for %s (%s)",
					plr.Name,
					why
				))
			end
			return
		end
	end

	if HelpfullModule.CheckForAttributes(char, true, true, true, true, true, true, true, nil, true, true) then
		-- M1 buffer: busy-refusals (mid-swing) queue one swing for the drain
		-- in cleanupSwing. Hard states (stun/ragdoll/death) drop — no
		-- buffering through punish. Feints keep the queue (cancel pressure).
		local busy = char:GetAttribute("Attacking") == true or char:GetAttribute("Swing") == true
		local out = char:GetAttribute("Stunned") == true or char:GetAttribute("IsRagdoll") == true
		-- GROUND BOUNCE OWNS THE RIG: the bounce cleared this queue on start
		-- (MovementServer branch); a resend landing mid-bounce would refill it
		-- and drain a swing straight through the bounce. Drop, don't queue.
		-- The landing-window lock covers the gap BEFORE GroundBouncing is
		-- set: a mashing press on the landing frame of a qualifying fall
		-- queued here and drained through the window (2026-11-05).
		local bouncing = char:GetAttribute("GroundBouncing") == true
		local landingLock = LandingWindowLocksQueue(plr)
		if busy and not out and not bouncing and hum.Health > 0 and Identifier then
			if landingLock then
				if MovementData.Data.GroundBounceDebug then
					warn(string.format(
						"[GroundBounce] buffer refused during landing window for %s",
						plr.Name
					))
				end
			else
				SwingQueue[Identifier] = tick()
			end
		end
		return
	end
	if HelpfullModule.ManageStamina(char, "Swing") then
		return
	end

	-- Punish-cancel: an accepted swing kills leftover parry flavor. The
	-- ParryLanded track dies in stopAnims below; slow/flags die here via the
	-- explicit clearer (no Ended reliance). Guards ran first so a refused
	-- swing never eats its own parry window.
	do
		local ok, parryMod = pcall(require, SSModules.Parrying)
		if ok and parryMod and parryMod.ClearParryState then
			pcall(function()
				parryMod.ClearParryState(char, npc)
			end)
		end
	end

	-- Punish-mark consume (pass §3): banked Spot/Manual copied to the swing
	-- for talent procs; whiff wastes it. Mark cleared + ver bumped so stale
	-- 1.0s timeouts can't clear a newer window.
	local dodgeMark = char:GetAttribute("PostDodgeMark")
	if dodgeMark == "Spot" or dodgeMark == "Manual" then
		char:SetAttribute("PostDodgeSwing", dodgeMark)
	else
		char:SetAttribute("PostDodgeSwing", nil)
	end
	char:SetAttribute("PostDodgeMark", nil)
	char:SetAttribute("PostDodgeVer", (char:GetAttribute("PostDodgeVer") or 0) + 1)

	IntentService.SetIntent(char, npc, "Swing")

	local currentWeapon = char:GetAttribute("CurrentWeapon")

	-- Begin swing
	char:SetAttribute("Attacking", true)
	char:SetAttribute("Swing", true)

	ServerCombatModule.ChangeCombo(char)
	ServerCombatModule.stopAnims(hum)

	-- Swing slow via GlobalSpeedMult (Flow-aware multiplicative stacking, restores via RemoveGlobalMult)
	HelpfullModule.ApplyGlobalMult(char, "swing", 0.45)
	hum.JumpHeight = 0

	local WeaponStats = WeaponsStatsModule.getStats(currentWeapon)
	local HitAnim = WeaponsAnimations[currentWeapon].Hit["Hit" .. char:GetAttribute("Combo")]
	local SwingEffect = WeaponEffects[currentWeapon].Swing["Swing" .. char:GetAttribute("Combo")]
	local SwingAnim = ServerCombatModule.getSwingAnims(char, currentWeapon)
	local playSwingAnimation = hum.Animator:LoadAnimation(SwingAnim) :: AnimationTrack
	local swingReset = WeaponStats.SwingReset
	local swingFade = WeaponStats.SwingFade
	local SpeedMods = require(RS.Modules.Movement.Ultils.Speed)
	local attackSpeed = SpeedMods.GetAttackSpeed(char)
	-- FLOW CHAIN (step 4): the swing snapshots the flow's chain bonus at
	-- windup -- chained movement pays into offense. Players read the
	-- client-synced bonus, NPCs their server Flow (Helpful's char resolver).
	attackSpeed *= HelpfullModule.GetCharFlowBonus(char)
	if attackSpeed < 0.08 then
		attackSpeed = 0.08
	end
	if swingReset / attackSpeed < 0.08 then
		warn(
			string.format(
				"[CombatHelper] SwingReset too low: %s %.3f / speed %.3f",
				currentWeapon,
				swingReset,
				attackSpeed
			)
		)
	end

	-- StatesViewer stamps (display-only, tick() base). HitEnd is extracted
	-- from the loaded track (per-weapon, ÷ live attackSpeed); falls back to
	-- track Length, then skips (viewer shows bool-only) with a warn.
	do
		local hitEndTime: number? = nil
		pcall(function()
			for _, m in playSwingAnimation:GetMarkers() do
				if m.Name == "HitEnd" then
					hitEndTime = m.Time
					break
				end
			end
		end)
		local base = hitEndTime or playSwingAnimation.Length
		if base and base > 0 then
			local swingDur = base / math.max(attackSpeed, 0.01)
			char:SetAttribute("SwingExpire", tick() + swingDur)
			local recovery = swingReset / attackSpeed
			if char:GetAttribute("Combo") == MaxCombo then
				recovery += 0.7
			end
			char:SetAttribute("AttackExpire", tick() + swingDur + recovery)
		else
			warn(
				string.format(
					"[StatesViewer] no HitEnd/Length for %s combo %s",
					tostring(currentWeapon),
					tostring(char:GetAttribute("Combo"))
				)
			)
		end
	end

	-- Disconnect any lingering connections from a previous swing
	if Connections[Identifier] then
		for _, conn in pairs(Connections[Identifier]) do
			if conn then
				conn:Disconnect()
			end
		end
	end

	Connections[Identifier] = {}

	-- Capture connections in locals so each handler always disconnects itself,
	-- not whatever the shared table holds at the time of firing (stale closure fix)
	local hitStartConn, hitEndConn, windupConn

	local function cleanupSwing()
		if hitStartConn then
			hitStartConn:Disconnect()
			hitStartConn = nil
			Connections[Identifier].HitStart = nil
		end
		if hitEndConn then
			hitEndConn:Disconnect()
			hitEndConn = nil
			Connections[Identifier].HitEnd = nil
		end

		if windupConn then
			windupConn:Disconnect()
			windupConn = nil
			Connections[Identifier].Windup = nil
		end
		HelpfullModule.RemoveGlobalMult(char, "swing")
		HelpfullModule.ResetMobility(char)
		if HitBoxes[Identifier] then
			pcall(function()
				HitBoxes[Identifier]:Stop()
			end)
			HitBoxes[Identifier] = nil
		end
		SwingHitLog[Identifier] = nil
		char:SetAttribute("Attacking", false)
		char:SetAttribute("Swing", false)
		char:SetAttribute("PostDodgeSwing", nil)
		FeintFlags[Identifier] = false
		IntentService.SetIntent(char, npc, "None")
		-- M1 buffer drain: a click/hold that landed mid-swing chains now if
		-- fresh. One-shot (slot cleared first); re-entry runs full gates, so
		-- broke/stunned/dead fighters fail here without requeueing.
		local stamp = SwingQueue[Identifier]
		SwingQueue[Identifier] = nil
		-- GroundBounce invariant: a bounce owns the rig for its Duration --
		-- never drain a queued swing into one (drop the slot, don't requeue).
		-- Landing-window lock: same rule as the refill gate -- a qualifying
		-- landing owns the window even before GroundBouncing is set.
		if stamp and tick() - stamp < SWING_BUFFER_WINDOW and char.Parent and hum.Health > 0
			and char:GetAttribute("GroundBouncing") ~= true then
			if LandingWindowLocksQueue(plr) then
				if MovementData.Data.GroundBounceDebug then
					warn(string.format(
						"[GroundBounce] queued swing dropped: landing window (%s)",
						plr.Name
					))
				end
			else
				module.Attack(char, npc)
			end
		end
	end

	hitStartConn = playSwingAnimation:GetMarkerReachedSignal("HitStart"):Connect(function()
		HitBoxes[Identifier] = MuchachoHitbox.CreateHitbox()
		HitBoxes[Identifier].Size = WeaponStats.HitboxSize
		HitBoxes[Identifier].CFrame = HRP
		HitBoxes[Identifier].AutoDestroy = false
		HitBoxes[Identifier].VelocityPrediction = true
		HitBoxes[Identifier].Visualizer = true
		HitBoxes[Identifier].Offset = WeaponStats.HitboxOffset
		HitBoxes[Identifier].DetectionMode = "Default"

		local params = OverlapParams.new()
		params.FilterDescendantsInstances = { char }
		params.FilterType = Enum.RaycastFilterType.Exclude
		-- Pack-only friendly fire: exclude same-group members (data lives in Combat_Data, no npc require needed)
		if npc then
			local groupName = npc:GetGroupName()
			if groupName then
				local packData = Combat_Data.ActiveGroups[groupName]
				if packData then
					for member in pairs(packData.Members) do
						if member.Character and member.Character ~= char then
							table.insert(params.FilterDescendantsInstances, member.Character)
						end
					end
				end
			end
		end
		HitBoxes[Identifier].OverlapParams = params

		HitBoxes[Identifier]:Start()

		SwingHitLog[Identifier] = {}
		HitBoxes[Identifier].Touched:Connect(function(hit, humanoid)
			if SwingHitLog[Identifier] and SwingHitLog[Identifier][humanoid] then
				return
			end
			if SwingHitLog[Identifier] then
				SwingHitLog[Identifier][humanoid] = true
			end
			local Result = HitServiceModule.Normal_Hitbox(char, currentWeapon, humanoid, npc, hit, HitAnim)
			print(Result)
		end)
		Net.SwingEffect({ effect = SwingEffect, char = char }, HRP.CFrame)

		hitStartConn:Disconnect()
		hitStartConn = nil
		Connections[Identifier].HitStart = nil
		FeintFlags[Identifier] = true
	end)

	windupConn = playSwingAnimation:GetMarkerReachedSignal("Windup"):Connect(function(weaponTarget: string?)
		if not weaponTarget or weaponTarget == "" or weaponTarget == "Windup" then
			weaponTarget = currentWeapon
		end
		Net.Windup({ char = char, weaponTarget = weaponTarget }, HRP.CFrame)
	end)

	hitEndConn = playSwingAnimation:GetMarkerReachedSignal("HitEnd"):Connect(function()
		if HitBoxes[Identifier] then
			pcall(function()
				HitBoxes[Identifier]:Stop()
			end)
			HitBoxes[Identifier] = nil -- Clear reference so it can't be stopped again
		end
		SwingHitLog[Identifier] = nil
		HelpfullModule.RemoveGlobalMult(char, "swing")
		char:SetAttribute("Swing", false)

		if char:GetAttribute("Combo") == MaxCombo then
			task.wait((swingReset / attackSpeed) + (attackSpeed ^ 0.5))
		else
			task.wait(swingReset / attackSpeed)
		end

		char:SetAttribute("Attacking", false)
		if hitEndConn then
			hitEndConn:Disconnect()
			hitEndConn = nil
		end

		Connections[Identifier].HitEnd = nil
		FeintFlags[Identifier] = false
	end)

	Connections[Identifier].HitStart = hitStartConn
	Connections[Identifier].HitEnd = hitEndConn
	Connections[Identifier].Windup = windupConn

	playSwingAnimation.Stopped:Connect(function()
		cleanupSwing()
	end)

	playSwingAnimation:Play(swingFade)
	SoundsModule.PlaySound(WeaponSounds[currentWeapon].Combat.Swing, torso)

	if plr then
		Net.CustomShake({ magnitude = 1, roughness = 2, fadeIn = 0, fadeOut = 0.7 }, plr)
	end
end

--- Drop a buffered M1. The queue is a 0.2s input buffer: a click that
--- landed mid-swing is held and drained when the swing ends. An interrupt -
--- a transform, or a movement action taking the character over - must not let
--- that buffered attack fire afterwards.
function module.ClearSwingQueue(identifier)
	if identifier == nil then
		return
	end
	SwingQueue[identifier] = nil
end

function module.CancelAttack(char, npc)
	local plr = Players:GetPlayerFromCharacter(char)
	local Identifier = plr or npc
	local hum = char.Humanoid
	local currentWeapon = char:GetAttribute("CurrentWeapon")
	local SwingEffect = WeaponEffects[currentWeapon].Swing["Swing" .. char:GetAttribute("Combo")]

	if FeintFlags[Identifier] or char:GetAttribute("Swing") == false then
		return
	end

	char:SetAttribute("Attacking", false)
	char:SetAttribute("Swing", false)
	-- The feint cuts the swing AND eats the buffered M1: if the queued attack
	-- survived, the player would swing straight after the feint, which defeats
	-- the point of feinting. (Interrupts that take the character over clear
	-- the queue separately, in their own paths.)
	module.ClearSwingQueue(Identifier)
	ServerCombatModule.stopAnims(hum)
	-- Kill pending marker connections now: Stopped -> cleanupSwing is async,
	-- and a Windup marker firing between stopAnims and Stopped would play
	-- phantom VFX for a feinted swing.
	if Connections[Identifier] then
		for _, key in ipairs({ "Windup", "HitStart", "HitEnd" }) do
			local conn = Connections[Identifier][key]
			if conn then
				pcall(function()
					conn:Disconnect()
				end)
				Connections[Identifier][key] = nil
			end
		end
	end
	if HitBoxes[Identifier] then
		pcall(function()
			HitBoxes[Identifier]:Stop()
		end)
		HitBoxes[Identifier] = nil
	end
	SwingHitLog[Identifier] = nil
	HelpfullModule.RemoveGlobalMult(char, "swing")
	HelpfullModule.ResetMobility(char)
	HelpfullModule.RefundStamina(char, "Swing")
	Net.DestroyVFX({ char = char, effect = SwingEffect }, HRP.CFrame)
	Net.Highlight({ char = char, duration = 0.15, fill = Color3.fromRGB(167, 166, 166), outline = Color3.fromRGB(167, 166, 166) }, HRP.CFrame)
	IntentService.SetIntent(char, npc, "Feint")

	task.delay(0.35, function()
		if char and char.Parent and IntentService.GetIntent(char, npc) == "Feint" then
			IntentService.SetIntent(char, npc, "None")
		end
	end)

	local sound = char:FindFirstChild("Swing", true)
	if sound then
		sound:Destroy()
	end
end

function module.RevengeCounter(char: Model, npc) -- TODO: Modify this to use the element obj rather than a general one
	local tag = char:FindFirstChild("RevengeTarget")
	if not tag then
		return
	end

	char:SetAttribute("CanRevenge", false)
	char:SetAttribute("Iframes", true)
	char:SetAttribute("Attacking", true)
	IntentService.SetIntent(char, npc, "RevengeCounter")

	local echar = tag.Value
	if not echar then
		return
	end

	local plr = Players:GetPlayerFromCharacter(char)
	local Identifier = plr or npc
	if Combat_Data.ActiveRecoveryTracks[Identifier] then
		Combat_Data.ActiveRecoveryTracks[Identifier]:Stop(0.1)
		Combat_Data.ActiveRecoveryTracks[Identifier] = nil
	end

	local EHRP = echar:FindFirstChild("HumanoidRootPart")
	local HRP = char:FindFirstChild("HumanoidRootPart")
	local hum = char:FindFirstChildOfClass("Humanoid")
	local currentWeapon = char:GetAttribute("CurrentWeapon")
	if not EHRP or not HRP or not hum then
		return
	end

	for _, item in pairs(char:GetDescendants()) do
		if item:IsA("BasePart") and item.Name ~= "HumanoidRootPart" then
			item.CanCollide = false
		end
	end

	HRP.AssemblyLinearVelocity = Vector3.zero
	HRP.AssemblyAngularVelocity = Vector3.zero

	for _, oldForce in ipairs(HRP:GetChildren()) do
		if oldForce:IsA("LinearVelocity") or oldForce:IsA("VectorForce") then
			oldForce:Destroy()
		end
	end

	local RevengeAnim = hum.Animator:LoadAnimation(WeaponsAnimations[currentWeapon].Combat.RevengeCounter)
	RevengeAnim:Play()

	Net.HyprIndicator({ char = char, cframe = HRP.CFrame }, HRP.CFrame)

	local REVENGE_CLOSE_DIST = 3.5

	local function restoreCollide()
		for _, item in pairs(char:GetDescendants()) do
			if item:IsA("BasePart") and item.Name ~= "HumanoidRootPart" then
				item.CanCollide = true
			end
		end
	end

	local function computeRevengeTarget(fromHRP: BasePart, toEHRP: BasePart, dist: number)
		local flatEnemy = Vector3.new(toEHRP.Position.X, fromHRP.Position.Y, toEHRP.Position.Z)
		local vec = flatEnemy - fromHRP.Position
		local dir = vec.Magnitude > 0 and vec.Unit or fromHRP.CFrame.LookVector
		local target = flatEnemy - (dir * dist)
		-- wall clamp same as lerp path so final snap doesn't clip through geometry
		local rayDir = target - fromHRP.Position
		local rayDist = rayDir.Magnitude
		if rayDist > 0 then
			local params = RaycastParams.new()
			params.FilterDescendantsInstances = { char, echar }
			params.FilterType = Enum.RaycastFilterType.Exclude
			local hit = workspace:Raycast(fromHRP.Position, rayDir.Unit * rayDist, params)
			if hit then
				target = hit.Position - (rayDir.Unit * 1.5)
			end
		end
		return target, flatEnemy
	end

	local function createRevengeHitboxAtMarker()
		if not HRP.Parent or not EHRP.Parent then
			return nil, nil
		end

		HRP.AssemblyLinearVelocity = Vector3.zero
		HRP.AssemblyAngularVelocity = Vector3.zero

		local targetPosition, flatEnemyPos = computeRevengeTarget(HRP, EHRP, REVENGE_CLOSE_DIST)
		HRP.CFrame = CFrame.lookAt(targetPosition, flatEnemyPos)
		-- ensure victim stays hypr-parryable: victim Iframes false during revenge hitbox
		if echar and echar.Parent then
			echar:SetAttribute("Iframes", false)
		end

		restoreCollide()

		print("We got there safely - CastHitBox")

		local size = Vector3.new(5, 5, 5)
		local comboValue = char:GetAttribute("Combo") :: number
		local HitAnim = WeaponsAnimations[currentWeapon].Hit["Hit" .. comboValue]

		local RevengeHitbox = MuchachoHitbox.CreateHitbox()
		RevengeHitbox.Size = size
		RevengeHitbox.CFrame = HRP.CFrame
		RevengeHitbox.Offset = CFrame.new(0, -3, 0)
		local params = OverlapParams.new()
		params.FilterDescendantsInstances = { char }
		params.FilterType = Enum.RaycastFilterType.Exclude
		RevengeHitbox.OverlapParams = params

		RevengeHitbox:Start()

		RevengeHitbox.Touched:Connect(function(hit, humanoid)
			return HitServiceModule.Revenge_Hitbox(char, currentWeapon, humanoid, npc, hit, HitAnim)
		end)

		-- revenger stays iframe'd through dash + hitbox so third-party can't steal the trade; victim stays hittable for hypr-parry (cleared above)
		task.delay(0.35, function()
			if RevengeHitbox then
				pcall(function()
					RevengeHitbox:Stop()
				end)
				RevengeHitbox = nil
			end
			char:SetAttribute("Attacking", false)
			char:SetAttribute("Iframes", false)
			HelpfullModule.ResetMobility(char)
			if tag then
				tag:Destroy()
			end
		end)
		return RevengeHitbox, HitAnim
	end

	local function TriggerRevengeHitbox()
		local markerConn: RBXScriptConnection? = nil
		local created = false
		local function doCreate()
			if created then
				return
			end
			created = true
			if markerConn then
				markerConn:Disconnect()
			end
			createRevengeHitboxAtMarker()
		end
		markerConn = RevengeAnim:GetMarkerReachedSignal("CastHitBox"):Connect(doCreate)
		task.delay(0.12, function()
			if not created then
				doCreate()
			end
		end)
		RevengeAnim.Stopped:Connect(function()
			task.wait(0.05)
			if not created then
				doCreate()
			end
		end)
	end

	do
		local initDist = (EHRP.Position - HRP.Position).Magnitude
		if initDist > 36 then
			restoreCollide()
			HelpfullModule.ResetMobility(char)
			char:SetAttribute("Attacking", false)
			char:SetAttribute("Iframes", false)
			if tag then
				tag:Destroy()
			end
			return
		end

		local REVENGE_DUR = math.clamp(initDist / 30, 0.08, 0.25)

		pcall(function()
			HRP:SetNetworkOwner(nil)
		end)
		task.delay(0.35, function()
			if HRP.Parent and plr and plr.Parent then
				pcall(function()
					HRP:SetNetworkOwner(plr)
				end)
			end
		end)

		local startCF = HRP.CFrame
		local targetPos, initFlat = computeRevengeTarget(HRP, EHRP, REVENGE_CLOSE_DIST)
		local targetCF = CFrame.lookAt(targetPos, Vector3.new(EHRP.Position.X, targetPos.Y, EHRP.Position.Z))
		local startTime = os.clock()
		local conn: RBXScriptConnection? = nil
		conn = RunService.Heartbeat:Connect(function()
			if not echar.Parent or not EHRP.Parent or not char.Parent or not HRP.Parent then
				if conn then
					conn:Disconnect()
				end
				restoreCollide()
				return
			end
			local elapsed = os.clock() - startTime
			local alpha = math.clamp(elapsed / REVENGE_DUR, 0, 1)
			local eased = 1 - (1 - alpha) ^ 2
			if alpha >= 1 then
				if conn then
					conn:Disconnect()
				end
				HRP.CFrame = targetCF
				if (HRP.Position - EHRP.Position).Magnitude > 40 then
					restoreCollide()
					char:SetAttribute("Attacking", false)
					char:SetAttribute("Iframes", false)
					if tag then
						tag:Destroy()
					end
					return
				end
				TriggerRevengeHitbox()
				return
			end
			HRP.CFrame = startCF:Lerp(targetCF, eased)
		end)
	end
end

function module.Blink(char, npc, target)
	local plr = Players:GetPlayerFromCharacter(char)
	local Identifier = plr or npc
	if not CooldownManager.CanUse(Identifier, "Blink") then
		return
	end
	CooldownManager.Set(Identifier, "Blink", 0.5)
	IntentService.SetIntent(char, npc, "Blink")

	local HRP = char:FindFirstChild("HumanoidRootPart")
	local Hum = char.Humanoid
	local currentWeapon = char:GetAttribute("CurrentWeapon")
	if not HRP or not Hum then
		return
	end
	local Hit2nim = WeaponsAnimations[currentWeapon].Hit["Hit" .. char:GetAttribute("Combo")]

	local startPos = HRP.Position
	local targetHRP = target and target:FindFirstChild("HumanoidRootPart")
	if not targetHRP then
		return
	end
	local targetPos = targetHRP.Position
	local displacement = targetPos - startPos
	local travelDist = displacement.Magnitude
	-- Fling fix: the CFrame snap preserves velocity, so sprint/fall/dive
	-- momentum survived the teleport and slingshotted off the enemy's HRP
	-- (Revenge already zeroes; Blink never did).
	HRP.AssemblyLinearVelocity = Vector3.zero
	HRP.AssemblyAngularVelocity = Vector3.zero
	if travelDist > 0.1 then
		-- Behind-them landing, ALWAYS, full distance: at the enemy's back on
		-- their facing (not above — the head-top landing buried the hitbox
		-- under floors). No sweep shortening: a locked target means the full
		-- trip, geometry be damned (physics resolves the rare wall clip).
		-- Grounded arrival, level facing, punish range.
		local backDir = -targetHRP.CFrame.LookVector
		backDir = Vector3.new(backDir.X, 0, backDir.Z)
		if backDir.Magnitude < 0.01 then
			backDir = Vector3.new(0, 0, 1)
		else
			backDir = backDir.Unit
		end
		local landing = Vector3.new(targetPos.X, targetPos.Y, targetPos.Z) + backDir * 3
		-- Arrival angle: rotate the behind-offset ~35° off dead-center so we
		-- land off-axis, still squared up facing their back-center.
		do
			local angle = math.rad(35)
			local c, s = math.cos(angle), math.sin(angle)
			local off = landing - targetPos
			landing = targetPos + Vector3.new(off.X * c - off.Z * s, 0, off.X * s + off.Z * c)
		end
		HRP.CFrame = CFrame.lookAt(landing, Vector3.new(targetPos.X, landing.Y, targetPos.Z))
		local cloneCount = math.clamp(math.floor(travelDist / 4), 1, 6)
		for i = 1, cloneCount do
			local spot = startPos:Lerp(landing, i / (cloneCount + 1))
			EffectsModule.AfterImage(char, Hit2nim, nil, CFrame.lookAt(spot, spot + displacement.Unit))
		end
	else
		HRP.CFrame = targetHRP.CFrame * CFrame.new(0, 2, 0)
	end

	--local BlinkAnim = Hum.Animator:LoadAnimation(WeaponsAnimations[currentWeapon].Blink):Play()
	--SoundsModule.PlaySound(WeaponSounds[currentWeapon].Combat.Blink, HRP) will uncomment when blink sound is added
	-- M1-esque placement: same size/offset as a swing (we land behind them
	-- facing in, so a frontal M1 box covers them — no more floor-buried box).
	local BlinkStats = WeaponsStatsModule.getStats(currentWeapon)
	local BlinkHitbox = MuchachoHitbox.CreateHitbox()
	BlinkHitbox.CFrame = HRP
	BlinkHitbox.Size = BlinkStats.HitboxSize
	BlinkHitbox.Offset = BlinkStats.HitboxOffset
	local params = OverlapParams.new()
	params.FilterDescendantsInstances = { char }
	params.FilterType = Enum.RaycastFilterType.Exclude
	BlinkHitbox.DetectionMode = "HitOnce"
	BlinkHitbox:Start()

	BlinkHitbox.Touched:Connect(function(hit, humanoid)
		HitServiceModule.Blink_Hitbox(char, currentWeapon, humanoid, npc, hit, Hit2nim)
	end)

	task.delay(0.5, function() -- TODO :  replace with anim event when added so its actually possbile to parry it
		if BlinkHitbox then
			pcall(function()
				BlinkHitbox:Stop()
			end)
			BlinkHitbox = nil
		end
	end)
end

function module.UpperCut(char, npc)
	if HelpfullModule.CheckForAttributes(char, true, true, true, true, true, true, true, nil, true, true) then
		return
	end

	IntentService.SetIntent(char, npc, "UpperCut")
end

function module.CleanupForPlayer(identifier)
	if Connections[identifier] then
		for _, conn in pairs(Connections[identifier]) do
			if conn then
				pcall(function()
					conn:Disconnect()
				end)
			end
		end
		Connections[identifier] = nil
	end
	if HitBoxes[identifier] then
		pcall(function()
			HitBoxes[identifier]:Stop()
		end)
		HitBoxes[identifier] = nil
	end
	FeintFlags[identifier] = nil
	SwingHitLog[identifier] = nil
	SwingQueue[identifier] = nil
end
return module
