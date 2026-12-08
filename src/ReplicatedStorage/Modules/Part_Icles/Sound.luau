--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Sound Mixin  -  Emit + Update for Sound emitters (native Sound instance as the RenderTemplate).

	Each emit plays a copy of the RT: positional where a light would ride (Particle._rideHost: Emit
	Into, the parent copy's holder, the link clone, a Model resolving to its middle part, or a
	carrier for the source's parent, at the play's origin when it has one); Local2D copies play
	through SoundService instead. In Studio edit mode every copy plays non-positionally under the
	plugin's audio widget (VisualHost.getEditAudioHost), the only parent Studio plays plugin Sounds
	from. Volume / PlaybackSpeed are stepped envelopes over Lifetime; Lifetime 0 runs until the
	clip ends. Timescale drives the clip as well as the envelopes: the copy plays at the
	envelope's speed times the timescale and pauses while time stands still or runs backwards.
	No Animate mode (a sound has no in-place state to loop).
	Every copy is destroyed on release (LifecycleRelease._releaseVisual: no pool kind).
]]

local SoundService = game:GetService("SoundService")

local GraphMod = require(script.Parent.Graph)
local RangeMod = require(script.Parent.Range)
local VisualHost = require(script.Parent.VisualHost)
local NestedEmit = require(script.Parent.NestedEmit)

local UNBOUNDED_LIFETIME = 3600
local MIN_PLAY_RATE = 0.01

return function(Particle)

function Particle._isSound(item)
	return item:IsA("Sound")
end

local function resolveHost(item, data, link, emitCtx)
	local host, carrier = Particle._rideHost(item, data, link, emitCtx)
	return (Particle._partOfHost(host, false)), carrier
end

function Particle:UpdateSound(pData, dt, currentTime)
	local real_i = math.min(math.max((currentTime - pData.StartTime) / pData.LifeTime, 0), 1)
	local ts
	if pData._tsOverride ~= nil and currentTime < (pData._tsOverrideUntil or 0) then
		ts = pData._tsOverride
	else
		ts = pData.Graphs.Timescale and GraphMod.QueryPointsWithTime(real_i, pData.Graphs.Timescale, pData.Seeds.Timescale) or 1
	end
	local lifeTime = pData.LifeTime
	local newEff = (pData._effectiveElapsed or 0) + (pData._timeFrozen and 0 or dt * ts)
	if newEff < 0 then newEff = 0 end
	if newEff > lifeTime then newEff = lifeTime end
	pData._effectiveElapsed = newEff

	local sound = pData.VisualPart
	if not sound or not sound.Parent then return true end
	if pData._clipEnded then return true end
	if pData.TotalKeyFrames <= 0 then return true end
	local isDying = real_i >= 1 and (newEff >= lifeTime or newEff <= 0)

	local targetStep = math.floor(math.min(math.max(newEff / lifeTime, 0), 1) * pData.TotalKeyFrames)
	if targetStep ~= pData.CurrentStep then
		pData.CurrentStep = targetStep
		local steppedI = targetStep / pData.TotalKeyFrames
		if pData.Graphs.SndVolume then
			sound.Volume = GraphMod.QueryPointsWithTime(steppedI, pData.Graphs.SndVolume, pData.Seeds.SndVolume)
		end
		if pData.Graphs.SndPlaybackSpeed then
			pData._envelopeSpeed = GraphMod.QueryPointsWithTime(steppedI, pData.Graphs.SndPlaybackSpeed, pData.Seeds.SndPlaybackSpeed)
		end
	end

	local rate = ts
	if pData._timeFrozen then
		rate = 0
	end
	if rate < MIN_PLAY_RATE then
		if pData._started and not pData._heldByTimescale then
			pData._heldByTimescale = true
			sound:Pause()
		end
	else
		local speed = pData._envelopeSpeed * rate
		if speed ~= pData._appliedSpeed then
			pData._appliedSpeed = speed
			sound.PlaybackSpeed = speed
		end
		if pData._heldByTimescale then
			pData._heldByTimescale = false
			sound:Resume()
		end
	end
	return isDying
end

function Particle:EmitSound(item, link, emitCtx)
	if not item or not item.Parent then return end
	local data = self:GetEmitData(item, emitCtx)
	if not data or not data.RenderTemplate then return end

	local sound = Instance.fromExisting(data.RenderTemplate)
	sound.Archivable = false
	sound.Playing = false
	sound.Looped = data.Looped == true
	sound.RollOffMinDistance = data.RollOffMin or 10
	sound.RollOffMaxDistance = data.RollOffMax or 10000
	pcall(function() sound:SetAttribute("_PartIcleEmit", true) end)

	local seedVolume = data.SndVolume and GraphMod.GenerateSeed(data.SndVolume) or {}
	local seedSpeed = data.SndPlaybackSpeed and GraphMod.GenerateSeed(data.SndPlaybackSpeed) or {}
	local seedTimescale = GraphMod.GenerateSeed(data.SndTimescale)
	local speed0 = data.SndPlaybackSpeed and GraphMod.QueryPointsWithTime(0, data.SndPlaybackSpeed, seedSpeed) or 1
	if data.SndVolume then sound.Volume = GraphMod.QueryPointsWithTime(0, data.SndVolume, seedVolume) end
	sound.PlaybackSpeed = speed0

	local lifeTime = RangeMod.RandomValueFromRange(data.Lifetime)
	local clipBound = lifeTime <= 0
	if clipBound then
		local length = sound.IsLoaded and sound.TimeLength or 0
		lifeTime = (length > 0 and not sound.Looped) and (length / math.max(speed0, 0.01)) or UNBOUNDED_LIFETIME
	end
	if lifeTime <= 0 then lifeTime = 0.001 end

	local editAudioHost = VisualHost.getEditAudioHost()
	local host, carrier = nil, nil
	if editAudioHost then
		host = editAudioHost
	elseif data.Local2D then
		host = SoundService
	else
		host, carrier = resolveHost(item, data, link, emitCtx)
	end
	if not host then return end

	local pData = {
		Type = "Sound",
		VisualPart = sound,
		_carrier = carrier,
		Events = data.Events,
		StartTime = os.clock(),
		TotalKeyFrames = math.max(1, data.TotalKeyFrames),
		CurrentStep = -1,
		LifeTime = lifeTime,
		PartLife = 0,
		Graphs = {
			SndVolume = data.SndVolume,
			SndPlaybackSpeed = data.SndPlaybackSpeed,
			Timescale = data.SndTimescale,
		},
		Seeds = {
			SndVolume = seedVolume,
			SndPlaybackSpeed = seedSpeed,
			Timescale = seedTimescale,
		},
		_effectiveElapsed = GraphMod.InitialEffectiveElapsed(data.SndTimescale, seedTimescale, lifeTime),
		_envelopeSpeed = speed0,
		_appliedSpeed = speed0,
		_started = false,
		_heldByTimescale = false,
	}
	pData._sourceItem = item
	pData._parentAlive = NestedEmit.parentAliveFor(data, emitCtx)
	Particle._seedTsOverride(pData, item)

	sound.Parent = host
	local function play()
		if not sound.Parent then return end
		if clipBound and pData.LifeTime == UNBOUNDED_LIFETIME and sound.TimeLength > 0 and not sound.Looped then
			pData.LifeTime = sound.TimeLength / math.max(speed0, 0.01)
			pData._effectiveElapsed = GraphMod.InitialEffectiveElapsed(data.SndTimescale, seedTimescale, pData.LifeTime)
		end
		pData.StartTime = os.clock()
		sound.TimePosition = data.StartOffset or 0
		if data.Local2D and not editAudioHost then
			SoundService:PlayLocalSound(sound)
		else
			sound:Play()
		end
		pData._started = true
	end
	if clipBound then
		sound.Ended:Once(function() pData._clipEnded = true end)
	end
	if sound.IsLoaded then
		play()
	else
		sound.Loaded:Once(play)
	end

	self:_registerEmit(pData, emitCtx)
end

end
