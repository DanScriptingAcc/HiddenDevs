--HiddenDevs scripting role Firegamer2107 dan.P2007
local NPCModule = {}
local stateManager = require(script.Parent.NPCStateManager)
local PathService = require(script.Parent.PathService)
local GunService = require(game.ServerScriptService.NPC.GunService)
--Modules

local NPCData = {}
NPCData.__index = NPCData
--OOP Class template
function NPCData.new(name: string, npcNum: number, health : number, gunClass: string, speed: number)
	local self = setmetatable({}, NPCData)
	self.Name = name
	self.NPCNum = npcNum
	self.Health = health
	self.GunClass = gunClass
	self.Speed = speed
	
	self.WeaponData = nil
	self.retreatCD = false
	self.WeaponCD = false
	self.target = nil
	self.targetLastKnown = nil
	self._lastTick = 0
	self.State = nil
	return self
end

local ActiveNPCs = {}

function NPCModule.AssignNPCData(npcNum, NPCData)
	ActiveNPCs[npcNum] = NPCData
end

function NPCModule.GetNPCData(npcNum)
	return ActiveNPCs[npcNum]
end

function NPCData:ImportWeaponData(weaponData)
	self.WeaponData = weaponData
end
--These functions are used for creating the NPC and collecting the objects data so other scripts can use it
function NPCData:HealthSync(health)
	self.Health = health
end
--Updates the health of the NPC

function NPCData:Update()
	--Function called from main script to ensure state is accurate
	local now = os.clock()
	if now - self._lastTick < 0.15 then return end
	self._lastTick = now
	--makes sure the func is only called every 0.15 secs

	local npcChar = workspace.ActiveNPCs:FindFirstChild(tostring(self.NPCNum))
	if not npcChar then return end

	local currentState = stateManager.ReturnAllStates(self.NPCNum)
	if not currentState then 
		--if no state defaults the npc state back to idle
		self:ChangeState("Idle") 
		return
	end
	--checks the state of the npc and calls the appropriate methods
	if self.State == "Idle" then
		self:Idle()
		self:Walk()
	elseif self.State == "Searching" then
		self:Search()
	elseif self.State == "Chasing" then
		self:Chase()
		self:Run()
	elseif self.State == "HoldingPosition" then
		self:HoldingPosition()
	elseif self.State == "Retreating" then
		self:Retreat()
	end

	self:AttackingCalcs()

end
function NPCData:ChangeState(newState)
	--if state change is neccasary it is done here
	local currentState = stateManager.GetState(self.NPCNum, self.State)

	if self.State == newState then
		return
	end
	
	stateManager.RemoveState(self.NPCNum, currentState)
	self.State = newState
	stateManager.SetState(self.NPCNum, newState, true)
end

function NPCData:Idle()
	--Method for when no player is close to NPC
	local closestDistance = math.huge
	local closestPlayer = nil
	local npcChar = game.Workspace.ActiveNPCs:FindFirstChild(tostring(self.NPCNum))
	if not npcChar then return end

	for _, player in (game.Players:GetPlayers()) do
		--Loops through active players to see if any are close by
		if not player.Character or not player.Character:FindFirstChild("HumanoidRootPart") then continue end 
		local playerHRP = player.Character.HumanoidRootPart
		if not playerHRP then continue end
		
		local distance = (playerHRP.Position - npcChar.HumanoidRootPart.Position).Magnitude

		if distance < 75 and distance < closestDistance then
			closestDistance = distance
			closestPlayer = player
		end
	end
	if closestPlayer then
		--if player is close calls method to change state and sets the objects target
		self.target = closestPlayer
		self:ChangeState("Searching")
	end
end

function NPCData:Search()
	--This function is used to check that the closest player is actually visible and is not behind a wall
	local target = self.target
	local lastSuccess = self.targetLastKnown
	local objectID = tostring(self.NPCNum)

	local npcChar = game.Workspace.ActiveNPCs:FindFirstChild(objectID)
	if not npcChar then return end
	local npcHRP = npcChar:FindFirstChild("HumanoidRootPart") 

	if not target or not target.Character then return end 
	local targetHRP = target.Character:FindFirstChild("HumanoidRootPart") 
	if not targetHRP then return end
	--finds target and npc hrp
	
	local rayResult = game.Workspace:Raycast(npcHRP.Position, (targetHRP.Position - npcHRP.Position).Unit * 75)
	
	if not rayResult then
		if self.targetLastKnown ~= nil then
			--will call method to check the targets last location, e.g. if they turned around a corner and visibilty was lost
			local reFindTarget = NPCData:CheckLastLocation(self.NPCNum, self.targetLastKnown)
			if not reFindTarget then
				--if target cant be found calls method to set state back to idle
				self.target = nil
				self:ChangeState("Idle")
			end
		end
		return
	end 
	
	if rayResult.Instance and rayResult.Instance:IsDescendantOf(target.Character) then 
		--target is visible and changes state to chasing, also updates the last location of the target so the object can access it
		if self.targetLastKnown ~= targetHRP.Position then
			self.targetLastKnown = targetHRP.Position
			self:ChangeState("Chasing")
		end
	end
end

function NPCData:CheckLastLocation(NPCNum, lastKnown)
	local npcHRP = game.Workspace.ActiveNPCs:FindFirstChild(tostring(NPCNum)).HumanoidRootPart
	if not npcHRP then return end
	if lastKnown == nil then return false end

	local waypoints = PathService.FindPath(npcHRP.Position, lastKnown)
	for _, waypoint in (waypoints) do
		npcHRP.Parent.Humanoid:MoveTo(waypoint.Position)
	end
	--npc will first move to the last kown location of the target
	local rayResult = game.Workspace:Raycast(npcHRP.Position, (lastKnown-npcHRP.Position))
	--will fire a raycast to recheck visibility
	if rayResult then
		return true
	else
		return false
	end
end

function NPCData:Chase()
	--target is visble and npc will try to get closer
	local objectID = tostring(self.NPCNum)
	local npcHRP = game.Workspace.ActiveNPCs:FindFirstChild(objectID).HumanoidRootPart
	if not npcHRP then return end
	
	local target = self.target
	local targetPlayer = target.Character
	if not targetPlayer then return end
	
	self.lastPathTime = self.lastPathTime or 0

	if tick() - self.lastPathTime < 0.5 then
		return
	end

	self.lastPathTime = tick()
	--used to prevent the npc from generating a new path every frame

	local waypoints = PathService.FindPath(npcHRP.Position, targetPlayer.HumanoidRootPart.Position)
	for _, waypoint in (waypoints) do
		if self.target ~= target then break end
		--if the target has changed npc wil stop following the path
		npcHRP.Parent.Humanoid:MoveTo(waypoint.Position)
	end
end

function NPCData:AttackingCalcs()
	--checks the distance between the player 
	local npc = workspace.ActiveNPCs:FindFirstChild(tostring(self.NPCNum))

	if not npc then return end

	local target = self.target
	if not target or not target.Character then
		self:ChangeState("Idle")
		return
	end
	
	if self.State == "Idle" then return end

	local distance =(npc.HumanoidRootPart.Position -target.Character.HumanoidRootPart.Position).Magnitude

	if distance <= self.WeaponData.retreatRange then
		--if target to close npc will retreat if not on cooldown
		self:ChangeState("Retreating")
		
	elseif distance <= 30 then
		--if npc within gun range npc will stop chasing and will shoot player
		self:ChangeState("HoldingPosition")
		
	elseif distance <= 75 then
		--if target far npc will run after them and get in gun range
		self:ChangeState("Chasing")

	else
		self:ChangeState("Idle")
	end
end


function NPCData:Attack()
	--used to attack player
	self.WeaponCD = true
	local origin = workspace.ActiveNPCs:FindFirstChild(tostring(self.NPCNum)).NPCWeapon.Barrel.Position
	local targetPlayer = self.target.Character
	if not targetPlayer then return end
	
	local direction = (targetPlayer.HumanoidRootPart.Position - origin).Unit
	
	GunService.FireGun(origin, direction, self.NPCNum, self.WeaponData)
	--will call gunservice to fire a bullet and check if it hits
	task.delay(self.WeaponData.fireRate, function()
		self.WeaponCD = false
	end)
end

function NPCData:HoldingPosition()
--npc will stand still, look at target and shoot player 
	local npcHRP = workspace.ActiveNPCs[tostring(self.NPCNum)].HumanoidRootPart

	local target = self.target
	if not target then return end
	local targetHRP = target.Character.HumanoidRootPart

	npcHRP.CFrame = CFrame.lookAt(npcHRP.Position,Vector3.new(targetHRP.Position.X,npcHRP.Position.Y,targetHRP.Position.Z))

	self:Attack()
end

function NPCData:Retreat()
	--npc to close to target so it will search for cover
	local npcHRP = workspace.ActiveNPCs:FindFirstChild(tostring(self.NPCNum)).HumanoidRootPart
	local target = self.target.Character
	if not target then return end
	local targetPos = target.HumanoidRootPart.Position
	
	if self.retreatCD == true then
		--npc retreated recently so it will instead continue attacking player
		local lookVector = Vector3.new(targetPos.x, npcHRP.Position.y, targetPos.z)
		npcHRP.CFrame = CFrame.lookAt(npcHRP.Position, lookVector)
		self:Attack()
		return
	end
	local closestDistance = math.huge
	local closestCover = nil
	
	for _, cover in game.Workspace.Cover:GetChildren() do
		--loops through cover(brown walls) and find closest one
		local distance = (npcHRP.Position - cover.Position).Magnitude
		local playerSeperation = (targetPos - cover.Position).Magnitude
		if distance < closestDistance and playerSeperation > 1.5*(self.WeaponData.retreatRange) then
			closestDistance = distance
			closestCover = cover
		end
	end
	if closestCover then
		local waypoints = PathService.FindPath(npcHRP.Position, closestCover.Position)
		for _, waypoint in (waypoints) do 
			npcHRP.Parent.Humanoid:MoveTo(waypoint.Position)
			task.wait(0.1)
		end
	end
	self.retreatCD = true 
	task.delay(10, function()
		self.retreatCD = false
	end)
	--Deactives retreat cd after 10 seconds
end

function NPCData:NPCDied()
	stateManager.RemoveState(self.NPCNum)
	ActiveNPCs[self.NPCNum] = nil
	--if npc dies clears the npc data on server side
end

function NPCData:Run()
	self.Speed = 25
	workspace.ActiveNPCs:FindFirstChild(tostring(self.NPCNum)).Humanoid.WalkSpeed = self.Speed
end

function NPCData:Walk()
	self.Speed = 16
	workspace.ActiveNPCs:FindFirstChild(tostring(self.NPCNum)).Humanoid.WalkSpeed = self.Speed
end
--methods to change npc speed

NPCModule.NPCData = NPCData
return NPCModule
