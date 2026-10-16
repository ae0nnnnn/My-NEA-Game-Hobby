-- DodgeCurve_ARCHIVE.lua
-- Archived 2026-10-15. TheHeartbeat-driven dodge velocity curve
-- (accel quad -> cruise -> decay cubic -> minCarry handoff), removed as a
-- diagnostic for the end-of-dodge air stall ("pause then gravity snap").
--
-- If the stall disappears on the flat hold, the culprit was the decay tail:
-- the curve eased to minCarry (~walk * 0.32 crawl), so the handoff seeded
-- physics at crawl speed and the glide keeper had nothing to keep.
-- If the stall persists, look downstream: handoff seed, glide keeper,
-- humanoid air friction, or anim transitions.
--
-- To restore: the blocks below lived in Dodge.Dodge, in the
-- `if MovementObj.InfoTable.Dodge.Type ~= "SpotDodge"` mover section.
-- They need these locals (all still present unless noted): peak,
-- startPeakFraction (REMOVED with the curve — re-add:
-- `local startPeakFraction = 0.75`), launchDir, gravityCounter, accel,
-- cruiseEnd, decay, minCarry, lv, conn, totalDur, easeOutQuad,
-- easeOutCubic, lerp, HitWallHeadOn, char, HRP. totalDur at archive time
-- was `cruiseEnd + decay` (ground 0.44, air 0.49); stopDur matched it.
-- Server DashDur mirrored it (see MovementServer.server.lua Dodge handler).
--
-- Related consts (Data.lua): DodgeAccelTime, DodgeDecayTime,
-- AirDodgeDuration, DodgePeakScale, DodgeMinCarry, DodgeCruiseEnd.

--[[ ARCHIVED BLOCK 1: eased first-frame velocity (replaced by flat set)
        -- Immediate initial velocity so first frame already moves (vault table: 0.00 ~30)
        do
            local initRatio = startPeakFraction
            local initGrav = gravityCounter * initRatio
            lv.VectorVelocity = launchDir * (peak * initRatio) + initGrav
        end
]]

--[[ ARCHIVED BLOCK 2: heartbeat velocity curve (replaced by probe-only tick)
        -- Heartbeat curve: accel (quad) -> cruise -> decay (cubic) -> handoff
        -- Start at ~0.4*peak (vault table: 0.00 ~30) so first frame already moves, not from 0
        local startT = os.clock()
        local conn: RBXScriptConnection? = nil
        conn = RunService.Heartbeat:Connect(function(dt)
            if not lv or not lv.Parent then
                if conn then conn:Disconnect() end
                return
            end
            local t = os.clock() - startT
            if t >= totalDur then
                if conn then conn:Disconnect() end
                return
            end
            local cur: number
            if t < accel then
                cur = lerp(peak * startPeakFraction, peak, easeOutQuad(t / accel))
            elseif t < cruiseEnd then
                local u = (t - accel) / (cruiseEnd - accel)
                cur = lerp(peak * 0.95, peak, u)
            else
                local u = (t - cruiseEnd) / decay
                u = math.clamp(u, 0, 1)
                cur = lerp(peak, minCarry, easeOutCubic(u))
            end
            -- Anti-fling: head-on wall contact kills the mover, anim/align
            -- finish via the scheduled Stop() (Dodging flag untouched).
            if HitWallHeadOn(char, HRP.Position, launchDir, cur, dt) then
                if conn then conn:Disconnect() end
                MovementObj.InfoTable.Dodge._CurveConn = nil
                lv:Destroy()
                return
            end
            local ratio = peak > 0 and cur / peak or 0
            local gravScaled = gravityCounter * ratio
            -- dashDir already includes direction, cur is total speed along it (peak includes retained)
            local vel = launchDir * cur + gravScaled
            -- Clamp to MaxForce semantics already via peak cap
            lv.VectorVelocity = vel
        end)
        -- Store for Stop() to disconnect
        ;MovementObj.InfoTable.Dodge._CurveConn = conn
]]

return nil
