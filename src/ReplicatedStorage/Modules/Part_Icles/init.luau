--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Part-Icles runtime. Call :Activate() once at start and :Deactivate() at teardown.

	Emit
	  :Emit(item, link?, emitCtx?)               one emit on item
	  :EmitAnimate(item, link?, emitCtx?)        one Animate cycle on item
	  :EnableEmit(item, link?, emitCtx?)         its EmitCount, EmitDelay and EmitDuration
	  :EnableEmitAt(item, origin, options?)      EnableEmit from origin -> (handle, duration?)
	  :AbsoluteEmit(item, _, emitCtx?)           item and every emitter under it -> duration?
	  :AbsoluteEmitAt(item, origin, options?)    AbsoluteEmit from origin -> (handle, duration?)
	    duration is nil for an endless play. origin: a CFrame, a Vector3 or an instance (followed
	    through EmitDelay); a container keeps its layout around it. options: Link, LinkMode,
	    EmitParent (this play only, unless Persist), Count, Delay, Duration, UseFullOrigin,
	    IgnoreLink, LinkOverride, OriginResolver, ChainCtx. The handle (:Disable, :SoftDisable,
	    :SetTimescale, :GetParticles, :IsAlive, :Wait) acts on that play only; a rejected call
	    warns and returns an inert handle.

	On and off
	  :Enable(item, link?, duration?, emitCtx?)  emits for duration (forever by default)
	  :Disable(item)                             stops and removes its particles now
	  :SoftDisable(item)                         stops; live particles finish their Lifetime
	  :AbsoluteEnable(item), :AbsoluteDisable(item)   the same over everything under item

	Timescale
	  :SetTimescale(item, scale, duration?, permanent?)   overrides the Timescale graph
	  :ClearTimescale(item)
	  :AbsoluteSetTimescale, :AbsoluteClearTimescale      over everything under item

	Other
	  :Transform(part), :TransformModel(model, typeDef)   makes an item a part-icle
	  :Preload(root, force?), :Deload(root, force?)       pins / releases textures
	  :SetLink(item, target, mode?), :SetEmitParent(item, parent)
	  :GetData(item), :GetFolder(), :GetPoolFolder(), :ReapplyLink(pData)
	  .await(n), .parseDuration(raw), .LinkService, .TransformCompleted, .Log

	emitCtx (optional): ChainCtx, EmitIndex, EmitCount, EventOriginCF, EventOriginResolver,
	UseFullOrigin, IgnoreLink, Overrides.
]]

local Log = require(script.Log)

local UIS = game:GetService('UserInputService')
local _RunService = game:GetService('RunService')
local ParticlesMod = require(script.Particles)

local Particle = {}
Particle.Beam = {}
Particle._focused = true
Particle._unfocusedAt = 0
if _RunService:IsClient() then
	Particle._focusConn = UIS.WindowFocused:Connect(function() Particle._focused = true; Particle._unfocusedAt = 0 end)
	Particle._blurConn = UIS.WindowFocusReleased:Connect(function() Particle._focused = false; Particle._unfocusedAt = os.clock() end)
end

Particle.ActiveEmits = {}
Particle.ActiveLoops = {}
Particle.ActiveAnimates = {}
Particle.ActiveChainLoops = {}
Particle._evenCycleStore = {}
Particle.Connection = nil
Particle._engineGen = 0
Particle.MAX_ACTIVE_PARTICLES = 1000
Particle._capWarnLastAt = 0
Particle._lingerVisualCount = 0
Particle._preloadedAssets = require(script.InstanceMap).new()

require(script.GetData)(Particle)
require(script.EmitOverrides)(Particle)
require(script.Transform)(Particle)
require(script.Update)(Particle)
require(script.UpdateAttachment)(Particle)
require(script.UpdateBeam)(Particle)
require(script.Timescale)(Particle)
require(script.Emit)(Particle)
require(script.EmitAttachment)(Particle)
require(script.EmitAnimate)(Particle)
require(script.EmitModel)(Particle)
require(script.UpdateModel)(Particle)
require(script.PointLight)(Particle)
require(script.Sound)(Particle)
require(script.Highlight)(Particle)
require(script.Lightning)(Particle)
require(script.CameraShake)(Particle)
require(script.Rocks)(Particle)
require(script.Rope)(Particle)
require(script.Distortion)(Particle)
require(script.Container)(Particle)
require(script.Force)(Particle)
require(script.Matte)(Particle)
require(script.Reactor)(Particle)
require(script.TrailEmitter)(Particle)
require(script.ScreenEmit)(Particle)
require(script.ImageEmit)(Particle)
require(script.LinkTrack)(Particle)
require(script.Orientation)(Particle)
require(script.ZOffset)(Particle)
require(script.Engine)(Particle)
require(script.EngineReplay)(Particle)
require(script.PreSimulate)(Particle)
require(script.RegisterEmit)(Particle)
require(script.Lifecycle)(Particle)
require(script.LifecycleRelease)(Particle)
require(script.EmitAt)(Particle)
require(script.Absolute)(Particle)

function Particle:_warnIfNotActivated(methodName)
	if self.Connection then return end
	if self._notActivatedWarned then return end
	self._notActivatedWarned = true
	Log.warn(string.format(
		"[Part-Icles] :%s() called before :Activate()  -  particles will not update until the engine is activated. Call Particle:Activate() once at startup.",
		methodName
	))
end

function Particle:_applyEmitVisualPasses(pData)
	local t = pData.Type
	if t ~= "Part" and t ~= "Model" and t ~= "Attachment" then return end
	local cam = workspace.CurrentCamera
	local camPos = cam and cam.CFrame.Position
	local hasO = pData.Orientation and pData.Orientation ~= "None"
	local hasZ = pData.ZOffset and pData.ZOffset ~= 0
	if hasO or hasZ then pData._postUpdateCF = (t == "Model") and pData.VisualPart:GetPivot() or pData.VisualPart.CFrame end
	if hasO then self:ApplyOrientation(pData, 1/60, camPos) end
	if hasZ then self:ApplyZOffset(pData, camPos) end
end

function Particle:Emit(item, link, emitCtx)
	if not item or not item.Parent then return end
	self:_warnIfNotActivated("Emit")
	local cap = self.MAX_ACTIVE_PARTICLES or 1000
	if #self.ActiveEmits + (self._lingerVisualCount or 0) >= cap then
		local now = os.clock()
		if now - (self._capWarnLastAt or 0) >= 1 then
			self._capWarnLastAt = now
			Log.warn(("[Part-Icles] active particle cap (%d) reached  -  new emits skipped (user Module code still runs)."):format(cap))
		end
		return
	end
	if item:IsA("Beam") and item:FindFirstChild("PartIcleProperties") then
		self:EmitBeam(item, link, emitCtx)
	elseif item:IsA("Beam") or (item:IsA("Trail") and not item:FindFirstChild("PartIcleProperties")) then
		local raw, d = item:GetAttribute("EmitDuration"), 0
		if typeof(raw) == "number" then d = raw
		elseif raw ~= nil then local m1, m2 = tostring(raw):match("([%-%.%d]+)%s*,%s*([%-%.%d]+)")
			d = (m1 and m2) and math.max(tonumber(m1) or 0, tonumber(m2) or 0) or (tonumber(tostring(raw)) or 0)
		end
		if d > 0 then
			task.delay(item:GetAttribute("EmitDelay") or 0, function()
				if not (item and item.Parent) then return end
				item.Enabled = true
				task.delay(d, function() if item and item.Parent then item.Enabled = false end end)
			end)
		end
	elseif item:IsA("Trail") then
		self:EmitTrail(item, link, emitCtx)
	elseif item:IsA("Light") then
		self:EmitPointLight(item, link, emitCtx)
	elseif item:IsA("Sound") then
		self:EmitSound(item, link, emitCtx)
	elseif item:IsA("Highlight") then
		self:EmitHighlight(item, link, emitCtx)
	elseif Particle._isContainer(item) then
		self:EmitContainer(item, link, emitCtx)
	elseif Particle._isForce(item) then
		self:EmitForce(item, link, emitCtx)
	elseif Particle._isMatte(item) then
		self:EmitMatte(item, link, emitCtx)
	elseif Particle._isReactor(item) then
		self:EmitReactor(item, link, emitCtx)
	elseif item:IsA("Attachment") then
		self:EmitAttachment(item, link, emitCtx)
	elseif item:IsA("Model") then
		self:EmitModel(item, link, emitCtx)
	elseif item:IsA("BlurEffect") then
		self:EmitBlur(item, link, emitCtx)
	elseif item:IsA("BloomEffect") then
		self:EmitBloom(item, link, emitCtx)
	elseif item:IsA("ColorCorrectionEffect") then
		self:EmitColorCorrection(item, link, emitCtx)
	elseif item:IsA("Atmosphere") then
		self:EmitAtmosphere(item, link, emitCtx)
	elseif item:IsA("ImageLabel") then
		self:EmitImageLabel(item, link, emitCtx)
	elseif Particle._isLightning(item) then
		self:EmitLightning(item, link, emitCtx)
	elseif Particle._isCameraShake(item) then
		self:EmitCameraShake(item, link, emitCtx)
	elseif Particle._isRocks(item) then
		self:EmitRocks(item, link, emitCtx)
	elseif Particle._isRope(item) then
		self:EmitRope(item, link, emitCtx)
	elseif Particle._isDistortion(item) then
		self:EmitDistortion(item, link, emitCtx)
	elseif item:IsA("BasePart") then
		self:EmitPart(item, link, emitCtx)
	end
end

function Particle.await(n)
	if n == nil then return end
	if type(n) ~= "number" then return end
	if n <= 0 then return end
	task.wait(n)
end

local _TexturePin = require(script.TexturePin)
local function _isPreloadable(i) return i:GetAttribute("Transformed") or i:IsA("ParticleEmitter") or i:IsA("Trail") end
local function _walk(root, force, action)
	if not root then return end
	local function visit(inst)
		if _isPreloadable(inst) and (force or inst:GetAttribute("PreloadTexture") == true) then action(inst) end
		for _, c in inst:GetChildren() do visit(c) end
	end
	visit(root)
end
function Particle:Preload(root, force) _walk(root, force, _TexturePin.pinSubtree) end
function Particle:Deload(root, force) _walk(root, force, _TexturePin.unpinSubtree) end

Particle.LinkService = require(script.LinkService)
Particle.Log = Log
Particle.parseDuration = ParticlesMod.parseDuration

function Particle:SetLink(item, target, mode)
	if not item or not item:GetAttribute("Transformed") then return end
	if target == "camera" then
		pcall(function() item:SetAttribute("LinkSource", "Camera") end)
	elseif target == nil then
		pcall(function() item:SetAttribute("LinkSource", "None") end)
		local lk = item:FindFirstChild("Link")
		if lk and lk:IsA("ObjectValue") then lk.Value = nil end
	elseif typeof(target) == "Instance" then
		local lk = item:FindFirstChild("Link")
		if not lk then
			lk = Instance.new("ObjectValue")
			lk.Name = "Link"
			lk.Parent = item
		end
		lk.Value = target
		pcall(function() item:SetAttribute("LinkSource", "Object") end)
	end
	if mode then pcall(function() item:SetAttribute("LinkMode", mode) end) end
end

function Particle:SetEmitParent(item, parent)
	if not item or not item:GetAttribute("Transformed") then return end
	if parent == nil then
		local ep = item:FindFirstChild("EmitParent")
		if ep then pcall(function() ep:Destroy() end) end
		return
	end
	if typeof(parent) ~= "Instance" then return end
	local ep = item:FindFirstChild("EmitParent")
	if not ep then
		ep = Instance.new("ObjectValue")
		ep.Name = "EmitParent"
		ep.Parent = item
	end
	ep.Value = parent
end

export type ParticleAPI = {
	Activate: (self: ParticleAPI) -> (),
	Deactivate: (self: ParticleAPI) -> (),
	Enable: (self: ParticleAPI, item: Instance, link: Instance?, duration: number?, emitCtx: any?) -> (),
	Disable: (self: ParticleAPI, item: Instance) -> (),
	SoftDisable: (self: ParticleAPI, item: Instance) -> (),
	AbsoluteEnable: (self: ParticleAPI, item: Instance) -> (),
	AbsoluteDisable: (self: ParticleAPI, item: Instance) -> (),

	Emit: (self: ParticleAPI, item: Instance, link: Instance?, emitCtx: any?) -> (),
	EmitAnimate: (self: ParticleAPI, item: Instance, link: Instance?, emitCtx: any?) -> (),
	EnableEmit: (self: ParticleAPI, item: Instance, link: Instance?, emitCtx: any?) -> (),
	EnableEmitAt: (self: ParticleAPI, item: Instance, origin: CFrame | Vector3 | Instance, options: {[string]: any}?) -> (any, number?),
	AbsoluteEmit: (self: ParticleAPI, item: Instance, _parentFiredPE: boolean?, emitCtx: any?) -> number?,
	AbsoluteEmitAt: (self: ParticleAPI, item: Instance, origin: CFrame | Vector3 | Instance, options: {[string]: any}?) -> (any, number?),

	SetTimescale: (self: ParticleAPI, item: Instance, scale: number, duration: number?, permanent: boolean?) -> (),
	ClearTimescale: (self: ParticleAPI, item: Instance) -> (),
	AbsoluteSetTimescale: (self: ParticleAPI, item: Instance, scale: number, duration: number?, permanent: boolean?) -> (),
	AbsoluteClearTimescale: (self: ParticleAPI, item: Instance) -> (),

	Transform: (self: ParticleAPI, part: Instance) -> (),
	TransformModel: (self: ParticleAPI, model: Model, typeDef: any) -> (),
	Preload: (self: ParticleAPI, root: Instance, force: boolean?) -> (),
	Deload: (self: ParticleAPI, root: Instance, force: boolean?) -> (),
	SetLink: (self: ParticleAPI, item: Instance, target: (Instance | string)?, mode: string?) -> (),
	SetEmitParent: (self: ParticleAPI, item: Instance, parent: Instance?) -> (),
	GetData: (self: ParticleAPI, item: Instance) -> any,
	GetFolder: (self: ParticleAPI) -> Folder,
	GetPoolFolder: (self: ParticleAPI) -> Folder,
	ReapplyLink: (self: ParticleAPI, pData: any) -> (),

	await: (n: number?) -> (),
	parseDuration: (raw: any) -> number?,
	LinkService: typeof(require(script.LinkService)),
	TransformCompleted: BindableEvent,
	Beam: {[string]: any},
	MAX_ACTIVE_PARTICLES: number,
	ActiveEmits: {any},
	ActiveLoops: {[Instance]: thread},
	ActiveAnimates: {[Instance]: any},
}

return Particle :: ParticleAPI
