--[[
	Qwinkle's Part-Icles runtime, by Qwinkle (QwinkleTee).
	Copyright (C) 2026 Qwinkle. All rights reserved.
	Use is governed by the LICENSE script in this module: free in your own experiences,
	no redistribution, resale or repackaging; monetized experiences credit Qwinkle's Part-Icles.
]]

--[[
	Engine mixin  -  the per-frame step, Activate, Deactivate, GetFolder, GetPoolFolder.
	On clients (Studio included) the step runs on the render step after the camera and characters,
	so welded links read this frame's pose; on servers, on Heartbeat.
]]

local RunService = game:GetService('RunService')
local UIS = game:GetService('UserInputService')

local EventsMod = require(script.Parent.Events)
local EventsCollision = require(script.Parent.EventsCollision)
local Pool = require(script.Parent.Pool)
local CameraShakeApply = require(script.Parent.CameraShake.Apply)
local VisualHost = require(script.Parent.VisualHost)
local RollLock = require(script.Parent.RollLock)
local EngineAttr = require(script.Parent.EngineAttr)
local DistortionCanvas = require(script.Parent.Distortion.Canvas)
local Log = require(script.Parent.Log)
local DecalLayersMod = require(script.Parent.DecalLayers)
local MeshFramesMod = require(script.Parent.MeshFrames)
local AtRest = require(script.Parent.AtRest)

local _bindSerial = 0
local _instanceToken = tostring({}):match("0x(%x+)") or tostring(math.random(1e9))

return function(Particle)

function Particle:Activate()
	if self.Connection then return end

	self._engineGen = (self._engineGen or 0) + 1

	self._notActivatedWarned = false

	if RunService:IsClient() then
		if not self._focusConn then
			self._focusConn = UIS.WindowFocused:Connect(function()
				self._focused = true
				self._unfocusedAt = 0
			end)
		end
		if not self._blurConn then
			self._blurConn = UIS.WindowFocusReleased:Connect(function()
				self._focused = false
				self._unfocusedAt = os.clock()
			end)
		end
	end

	for _, service in ipairs({
		workspace,
		game:GetService("Lighting"),
		game:GetService("ReplicatedStorage"),
		game:GetService("StarterGui"),
		game:GetService("StarterPack"),
		game:GetService("ReplicatedFirst"),
	}) do
		pcall(function() self:Preload(service, false) end)
	end

	local step = function(dt)
		EventsMod.tickFrame()
		local currentTime = os.clock()
		Pool.tick(currentTime)
		VisualHost.tick()
		local emits = self.ActiveEmits
		if #emits == 0 then
			CameraShakeApply.applyFrame()
			DistortionCanvas.applyFrame()
			return
		end
		local camPos; do local cam = workspace.CurrentCamera; if cam then camPos = cam.CFrame.Position end end
		self:_handOverReached(currentTime)
		self._inStep = true
		local i = 1

		while i <= #emits do
			local pData = emits[i]
			local isDead = pData._forceDead == true or (pData._parentAlive ~= nil and not pData._parentAlive[1])
			local prevStep = pData.CurrentStep

			if not isDead then
				if pData.Type == "Part" then
					isDead = self:UpdatePart(pData, dt, currentTime)
				elseif pData.Type == "Beam" then
					isDead = self:UpdateBeam(pData, dt, currentTime)
				elseif pData.Type == "PointLight" then
					isDead = self:UpdatePointLight(pData, dt, currentTime)
				elseif pData.Type == "Highlight" then
					isDead = self:UpdateHighlight(pData, dt, currentTime)
				elseif pData.Type == "TrailEmitter" then
					isDead = self:UpdateTrail(pData, dt, currentTime)
				elseif pData.Type == "Attachment" then
					isDead = self:UpdateAttachment(pData, dt, currentTime)
				elseif pData.Type == "Model" then
					isDead = self:UpdateModel(pData, dt, currentTime)
				elseif pData.Type == "Screen" then
					isDead = self:UpdateScreen(pData, dt, currentTime)
				elseif pData.Type == "ImageLabel" then
					isDead = self:UpdateImageLabel(pData, dt, currentTime)
				elseif pData.Type == "Lightning" then
					isDead = self:UpdateLightning(pData, dt, currentTime)
				elseif pData.Type == "CameraShake" then
					isDead = self:UpdateCameraShake(pData, dt, currentTime)
				elseif pData.Type == "Sound" then
					isDead = self:UpdateSound(pData, dt, currentTime)
				elseif pData.Type == "Rocks" then
					isDead = self:UpdateRocks(pData, dt, currentTime)
				elseif pData.Type == "Rope" then
					isDead = self:UpdateRope(pData, dt, currentTime)
				elseif pData.Type == "Distortion" then
					isDead = self:UpdateDistortion(pData, dt, currentTime)
				elseif pData.Type == "Container" then
					isDead = self:UpdateContainer(pData, dt, currentTime)
				elseif pData.Type == "Force" then
					isDead = self:UpdateForce(pData, dt, currentTime)
				elseif pData.Type == "Matte" then
					isDead = self:UpdateMatte(pData, dt, currentTime)
				elseif pData.Type == "Reactor" then
					isDead = self:UpdateReactor(pData, dt, currentTime)
				end
			end

			if not isDead then
				if pData.Link then self:ReapplyLink(pData) end
				local t = pData.Type
				if pData._settleEngaged and not pData._collisionStopped
					and (t == "Part" or t == "Model" or t == "Attachment") then
					EventsCollision.applySettle(pData, dt)
				end
				if (t == "Part" or t == "Model" or t == "Attachment") and (pData.Link or pData.CurrentStep ~= prevStep) then pData._postUpdateCF = (t == "Model") and pData.VisualPart:GetPivot() or pData.VisualPart.CFrame end
				if pData.Orientation and pData.Orientation ~= "None" then self:ApplyOrientation(pData, dt, camPos) end
				if pData.ZOffset and pData.ZOffset ~= 0 then self:ApplyZOffset(pData, camPos) end
			end

			EventsMod.afterUpdate(self, pData, isDead, currentTime)

			if isDead then
				self:_fireOnDeath(pData)
				if pData.IsAnimate then
					local playStopped = pData._playToken ~= nil and pData._playToken.Alive == false
					if not playStopped and pData.AnimateItem and pData.AnimateItem.Parent and pData.AnimateItem:GetAttribute("AnimateLoop") then
						self:_replayAnimateCycle(pData, currentTime)
						i += 1
					else
						local visualPart = pData.VisualPart
						local pType = pData.Type
						local initialAnchorCF = pData.InitialAnchorCF
						local initialScale = pData.InitialScale
						local hasDecal = pData.HasDecal
						local animateItem = pData.AnimateItem
						local partLife = pData.PartLife or 0
						local isSharedRT = self:_isLiveRTAnimate(pData)
						local finishGen
						if animateItem then
							finishGen = (animateItem:GetAttribute("_animateFinishGen") or 0) + 1
							EngineAttr.write(animateItem, "_animateFinishGen", finishGen)
						end
						local function finishAnimate()
							if not visualPart or not visualPart.Parent then return end
							if isSharedRT and animateItem and self.ActiveAnimates[animateItem] then return end
							if animateItem and animateItem.Parent and finishGen and animateItem:GetAttribute("_animateFinishGen") ~= finishGen then return end
							self:_fireOnDestruction(pData, visualPart)
							if initialAnchorCF then
								if pType == "Model" then
									pcall(function() visualPart:PivotTo(initialAnchorCF) end)
									if initialScale then pcall(function() visualPart:ScaleTo(initialScale) end) end
								else pcall(function() visualPart.CFrame = initialAnchorCF end) end
							end
							if pType == "Screen" or pType == "ImageLabel" or pType == "Lightning" or pType == "Rocks" or pType == "Rope" then
								pcall(function() visualPart:Destroy() end)
							elseif pType == "Beam" or pType == "Highlight" or pType == "TrailEmitter" then
								local snap = pData.BeamSnapshot or pData.HighlightSnapshot or pData.TrailEmitterSnapshot
								if snap then
									pcall(function() for k, v in pairs(snap) do visualPart[k] = v end end)
								end
								pcall(function() visualPart.Enabled = false end)
							else
								DecalLayersMod.restore(pData)
								MeshFramesMod.restore(pData)
								AtRest.rest(visualPart)
								pcall(function()
									visualPart.Transparency = 1
									if hasDecal then local d = visualPart:FindFirstChildOfClass("Decal"); if d then d.Transparency = 1 end end
									local sa = pData._initialSAColor and visualPart:FindFirstChildOfClass("SurfaceAppearance")
									if sa then sa.Color = pData._initialSAColor end
									if pData._initialPartColor and visualPart:IsA("BasePart") then visualPart.Color = pData._initialPartColor end
								end)
							end
						end
						self.ActiveAnimates[animateItem] = nil
						if partLife > 0 then task.delay(partLife, finishAnimate) else finishAnimate() end
						self:_reclaimPData(pData)
						if emits[i] == pData then
							local n = #emits
							if i < n then emits[i] = emits[n] end
							emits[n] = nil
						end
					end
				else
					local visualPart = pData.VisualPart
					if pData.PartLife and pData.PartLife > 0 then
						local source = pData._sourceItem
						if source and visualPart then
							self._lingerByItem = self._lingerByItem or {}
							local list = self._lingerByItem[source] or {}
							table.insert(list, visualPart)
							self._lingerByItem[source] = list
							pcall(function() visualPart:SetAttribute("_lingerCounted", true) end)
							self._lingerVisualCount += 1
						end
						pData._lingerStartTime = os.clock()
						task.delay(pData.PartLife, function()
							self:_fireOnDestruction(pData, visualPart)
							if visualPart then
								local counted = false
								pcall(function() counted = visualPart:GetAttribute("_lingerCounted") == true end)
								if counted then
									self._lingerVisualCount = math.max(0, (self._lingerVisualCount or 0) - 1)
									pcall(function() visualPart:SetAttribute("_lingerCounted", nil) end)
								end
								self:_releaseOrDestroy(pData, visualPart)
							end
							if source and self._lingerByItem and self._lingerByItem[source] then
								local list = self._lingerByItem[source]
								for k = #list, 1, -1 do
									if list[k] == visualPart then
										local n = #list
										if k < n then list[k] = list[n] end
										list[n] = nil
									end
								end
								if #list == 0 then self._lingerByItem[source] = nil end
							end
						end)
					else
						self:_fireOnDestruction(pData, visualPart)
						self:_releaseOrDestroy(pData, visualPart)
					end
					self:_reclaimPData(pData)
					if emits[i] == pData then
						local n = #emits
						if i < n then emits[i] = emits[n] end
						emits[n] = nil
					end
				end
			else
				i += 1
			end
		end

		self._inStep = false
		local queued = self._afterStep
		if queued then
			self._afterStep = nil
			for _, fn in ipairs(queued) do
				local ok, err = pcall(fn)
				if not ok then Log.warn("[Part-Icles] deferred Disable failed: " .. tostring(err)) end
			end
		end

		CameraShakeApply.applyFrame()
		DistortionCanvas.applyFrame()
		self:_placeMattes()
	end

	if RunService:IsClient() then
		_bindSerial += 1
		self._renderStepName = "PartIclesEngine_" .. _instanceToken .. "_" .. _bindSerial
		local ok = pcall(function()
			RunService:BindToRenderStep(self._renderStepName, Enum.RenderPriority.Last.Value + 1, step)
		end)
		if ok then
			self.Connection = "RenderStep"
		else
			self._renderStepName = nil
			self.Connection = RunService.RenderStepped:Connect(step)
		end
	else
		self.Connection = RunService.Heartbeat:Connect(step)
	end
	self:ShowStrandedReactors()
	if RunService:IsRunning() then
		self:PrepareReactors()
	end
end

function Particle:Deactivate()
	self._engineGen = (self._engineGen or 0) + 1
	if self.Connection then
		if self._renderStepName then
			pcall(function() RunService:UnbindFromRenderStep(self._renderStepName) end)
			self._renderStepName = nil
		elseif typeof(self.Connection) == "RBXScriptConnection" then
			self.Connection:Disconnect()
		end
		self.Connection = nil
	end
	if self._focusConn then self._focusConn:Disconnect(); self._focusConn = nil end
	self:RestoreAllReactors()
	if self._blurConn then self._blurConn:Disconnect(); self._blurConn = nil end
	CameraShakeApply.reset()
	DistortionCanvas.reset()
	if self._lingerByItem then table.clear(self._lingerByItem) end
	if self._evenCycleStore then table.clear(self._evenCycleStore) end
	self._lingerVisualCount = 0
	Pool.flushAll()
	for i = #self.ActiveEmits, 1, -1 do
		local pData = self.ActiveEmits[i]
		local skip = self:_isLiveRTAnimate(pData)
		if not skip and pData.VisualPart then
			Pool.dropCloneMap(pData.VisualPart)
			pcall(function() pData.VisualPart:Destroy() end)
		end
		self:_reclaimPData(pData)
		self.ActiveEmits[i] = nil
	end
	self:_dropMatteLayers()
	local animateKeys = {}
	for item in pairs(self.ActiveAnimates) do table.insert(animateKeys, item) end
	for _, item in ipairs(animateKeys) do
		pcall(function() self:_cancelAnimation(item) end)
	end
	table.clear(self.ActiveAnimates)
	for item, thread in pairs(self.ActiveLoops) do
		pcall(function() task.cancel(thread) end)
		self.ActiveLoops[item] = nil
	end
	if self.ActiveChainLoops then for _, bucket in pairs(self.ActiveChainLoops) do for _, t in ipairs(bucket) do pcall(task.cancel, t) end end; table.clear(self.ActiveChainLoops) end
	RollLock.reset()
	VisualHost.reset()
	local function sweep(root) for _, desc in root:GetDescendants() do if desc:GetAttribute("_PartIcleEmit") then pcall(desc.Destroy, desc) end end end
	sweep(workspace); sweep(game:GetService("Lighting"))
	local ScreenHost = require(script.Parent.ScreenHost)
	if ScreenHost.exists() then sweep(ScreenHost.get()); ScreenHost.destroy() end
	local TexturePin = require(script.Parent.TexturePin)
	TexturePin.clear()
	EventsMod.cleanup()
	if self.LinkService and self.LinkService.Deactivate then
		pcall(function() self.LinkService:Deactivate() end)
	end
end

function Particle:GetFolder()
	return VisualHost.getFolder()
end

function Particle:GetPoolFolder()
	return VisualHost.getPoolFolder()
end

end
