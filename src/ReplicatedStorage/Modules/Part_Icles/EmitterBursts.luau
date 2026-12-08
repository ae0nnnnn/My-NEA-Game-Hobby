--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	EmitterBursts  -  Burst mode of a native ParticleEmitter (attribute EmitMode = "Burst"):
	EmitCount particles every 1 / Rate seconds for EmitDuration, in place of one burst and an
	enabled window.
	  EmitterBursts.start(emitter, count, duration, stillCurrent, emit, skipFirst)
	      fires the first burst now (not with skipFirst) and keeps the train going for
	      `duration` seconds; stillCurrent() -> false ends it early (a newer emit of the same
	      emitter, a Disable, the engine going down, the emitter gone). emit(emitter, n) fires a
	      burst (default emitter:Emit(n); RollLock.emit for a locked roll)
	  EmitterBursts.step(dt)
	      advances every running train. Connected to Heartbeat while a train runs.
	  EmitterBursts.running() -> number of trains
	Rate and TimeScale are read every frame: a Container's Rate graph, or a script, changes the
	spacing of a running train, and time standing still (TimeScale 0) holds it.
	The emitter's Enabled stays off; every particle comes from :Emit. A frame that owes several
	bursts emits them as one call.
	Consumer: Particles.fireEmitter, the one place a native emitter is fired from.
]]

local RunService = game:GetService("RunService")

local EmitterBursts = {}

local END_TOLERANCE_SECONDS = 1e-6

local trains = {}
local heartbeat = nil

function EmitterBursts.running()
	return #trains
end

function EmitterBursts.step(dt)
	local index = #trains
	while index >= 1 do
		local train = trains[index]
		local ended = not train.stillCurrent()
		if not ended then
			train.elapsed += dt
			ended = train.elapsed >= train.duration - END_TOLERANCE_SECONDS
		end
		if ended then
			trains[index] = trains[#trains]
			trains[#trains] = nil
		else
			local emitter = train.emitter
			train.owed += dt * emitter.Rate * math.clamp(emitter.TimeScale, 0, 1)
			local due = math.floor(train.owed)
			if due > 0 then
				train.owed -= due
				train.emit(emitter, train.count * due)
			end
		end
		index -= 1
	end
	if #trains == 0 and heartbeat then
		heartbeat:Disconnect()
		heartbeat = nil
	end
end

local function emitNative(emitter, count)
	emitter:Emit(count)
end

function EmitterBursts.start(emitter, count, duration, stillCurrent, emit, skipFirst)
	if count <= 0 then
		return
	end
	emit = emit or emitNative
	if not skipFirst then
		emit(emitter, count)
	end
	if duration <= 0 then
		return
	end
	table.insert(trains, {
		emitter = emitter,
		count = count,
		duration = duration,
		elapsed = 0,
		owed = 0,
		stillCurrent = stillCurrent,
		emit = emit,
	})
	if not heartbeat then
		heartbeat = RunService.Heartbeat:Connect(EmitterBursts.step)
	end
end

return EmitterBursts
