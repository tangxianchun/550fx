--!nocheck
--[[
    100 Waves Later —— 自标定版（自动试参数，不用你跑诊断）
    ------------------------------------------------------------------
    上一版没伤害的原因：GenerateExplosion 的第 3 个参数是"武器伤害数值"，
    我填了 100000，服务端直接拒。这一版不再猜：它自己拿一只僵尸当试验品，
    挨个试参数形状，**用"僵尸血量有没有掉"当判据**，哪个有效就锁定哪个。

    自动做的事：
      1. 找爆炸接口：标准路径 → 找不到就扫 Services 里名字带 explos 的 RF
      2. 自动探测你身上/背包里的武器名，作为候选第 4 参数
      3. 8 种参数形状逐个试（半径/伤害/武器名组合），血量掉了就锁定
      4. 锁定后按 0.3 秒一轮清场；顺带救人 + 捡废料
      5. 全部失败时换别的 RF 再试一轮（名字带 explos / damage / hit / attack 的）
]]

local Players = game:GetService("Players")
local RS      = game:GetService("ReplicatedStorage")
local WS      = game:GetService("Workspace")

local plr = Players.LocalPlayer

local S = {
	alive     = true,
	autoKill  = true,
	autoRevive = true,
	autoPickup = true,
	tick      = 0.3,
	scrap     = 800,
	maxRange  = 400,     -- 只打这个距离内的（防止跨图刷）
}

local stats = { kills = 0, pickups = 0, revives = 0 }
local locked = nil       -- { rf = RemoteFunction, args = {半径, 伤害, 武器名}, tag = "说明" }

------------------------------------------------------------------ Knit
local function knitRoot()
	local p = RS:FindFirstChild("Packages")
	local idx = p and p:FindFirstChild("_Index")
	if not idx then return nil end
	local pkg = idx:FindFirstChild("sleitnick_knit@1.6.0")
	if pkg and pkg:FindFirstChild("knit") then return pkg.knit end
	for _, d in ipairs(idx:GetChildren()) do
		if d.Name:lower():find("knit") then
			local k = d:FindFirstChild("knit")
			if k then return k end
		end
	end
	return nil
end

local function servicesFolder()
	local k = knitRoot()
	return k and k:FindFirstChild("Services") or nil
end

local function service(name)
	local sv = servicesFolder()
	return sv and sv:FindFirstChild(name) or nil
end

local function remoteEv(svc, name)
	local s = service(svc)
	local re = s and s:FindFirstChild("RE")
	return re and re:FindFirstChild(name) or nil
end

------------------------------------------------------------------ 候选 RF
local function explosionCandidates()
	local out = {}
	local direct = service("ExplosionService")
	local rf = direct and direct:FindFirstChild("RF")
	local m = rf and rf:FindFirstChild("GenerateExplosion")
	if m then out[#out + 1] = { obj = m, tag = "ExplosionService.GenerateExplosion" } end

	local sv = servicesFolder()
	if sv then
		for _, s2 in ipairs(sv:GetChildren()) do
			local r = s2:FindFirstChild("RF")
			if r then
				for _, cand in ipairs(r:GetChildren()) do
					if cand:IsA("RemoteFunction") then
						local n = (s2.Name .. "." .. cand.Name):lower()
						if n:find("explos") or n:find("damage") or n:find("attack") or n:find("hit") then
							local dup = false
							for _, o in ipairs(out) do if o.obj == cand then dup = true end end
							if not dup then
								out[#out + 1] = { obj = cand, tag = s2.Name .. "." .. cand.Name }
							end
						end
					end
				end
			end
		end
	end
	return out
end

------------------------------------------------------------------ 面板
local ui = {}
local function log(t)
	ui.status.Text = tostring(t)
	print("[Waves]", t)
end

local function build()
	local parent = (gethui and gethui()) or game:GetService("CoreGui")
	local sg = Instance.new("ScreenGui")
	sg.Name = "WavesAuto"
	sg.ResetOnSpawn = false
	sg.IgnoreGuiInset = true
	sg.DisplayOrder = 999
	sg.Parent = parent

	local f = Instance.new("Frame")
	f.Size = UDim2.new(0, 246, 0, 300)
	f.Position = UDim2.new(1, -256, 0, 64)
	f.BackgroundColor3 = Color3.fromRGB(18, 20, 26)
	f.BackgroundTransparency = 0.06
	f.BorderSizePixel = 0
	f.Active = true
	f.Draggable = true
	f.Parent = sg
	local c = Instance.new("UICorner") c.CornerRadius = UDim.new(0, 12) c.Parent = f

	local t = Instance.new("TextLabel")
	t.Size = UDim2.new(1, -18, 0, 20)
	t.Position = UDim2.new(0, 10, 0, 6)
	t.BackgroundTransparency = 1
	t.Font = Enum.Font.GothamBold
	t.TextSize = 13
	t.TextColor3 = Color3.fromRGB(150, 220, 255)
	t.TextXAlignment = Enum.TextXAlignment.Left
	t.Text = "100 Waves Later · 自标定"
	t.Parent = f

	local y = 30
	local function row(label, key)
		local b = Instance.new("TextButton")
		b.Size = UDim2.new(1, -20, 0, 25)
		b.Position = UDim2.new(0, 10, 0, y)
		b.BackgroundColor3 = S[key] and Color3.fromRGB(40, 110, 90) or Color3.fromRGB(42, 46, 58)
		b.BorderSizePixel = 0
		b.Font = Enum.Font.GothamMedium
		b.TextSize = 12
		b.TextColor3 = Color3.fromRGB(240, 245, 250)
		b.Text = label .. "：" .. (S[key] and "开" or "关")
		b.Parent = f
		local cc = Instance.new("UICorner") cc.CornerRadius = UDim.new(0, 8) cc.Parent = b
		b.MouseButton1Click:Connect(function()
			S[key] = not S[key]
			b.Text = label .. "：" .. (S[key] and "开" or "关")
			b.BackgroundColor3 = S[key] and Color3.fromRGB(40, 110, 90) or Color3.fromRGB(42, 46, 58)
		end)
		y = y + 28
	end

	row("自动击杀（自校准）", "autoKill")
	row("自动救人", "autoRevive")
	row("自动捡废料", "autoPickup")

	local function action(text, color, fn)
		local b = Instance.new("TextButton")
		b.Size = UDim2.new(1, -20, 0, 26)
		b.Position = UDim2.new(0, 10, 0, y)
		b.BackgroundColor3 = color
		b.BorderSizePixel = 0
		b.Font = Enum.Font.GothamMedium
		b.TextSize = 12
		b.TextColor3 = Color3.fromRGB(245, 245, 250)
		b.Text = text
		b.Parent = f
		local cc = Instance.new("UICorner") cc.CornerRadius = UDim.new(0, 8) cc.Parent = b
		b.MouseButton1Click:Connect(function() task.spawn(fn) end)
		y = y + 30
	end

	action("🔄 重新标定一次", Color3.fromRGB(52, 84, 140), function()
		locked = nil
		log("重新标定中…")
	end)
	action("■ 停止并关闭", Color3.fromRGB(150, 52, 52), function()
		S.alive = false
		task.delay(0.3, function() pcall(function() sg:Destroy() end) end)
	end)

	local st = Instance.new("TextLabel")
	st.Size = UDim2.new(1, -20, 0, 76)
	st.Position = UDim2.new(0, 10, 0, y)
	st.BackgroundColor3 = Color3.fromRGB(12, 14, 20)
	st.BorderSizePixel = 0
	st.Font = Enum.Font.Code
	st.TextSize = 10
	st.TextWrapped = true
	st.TextXAlignment = Enum.TextXAlignment.Left
	st.TextYAlignment = Enum.TextYAlignment.Top
	st.TextColor3 = Color3.fromRGB(170, 230, 200)
	st.Text = "启动中…"
	st.Parent = f
	local c5 = Instance.new("UICorner") c5.CornerRadius = UDim.new(0, 8) c5.Parent = st
	ui.status = st
	ui.gui = sg
end

------------------------------------------------------------------ 世界
local function zombieList()
	local z = WS:FindFirstChild("Zombies")
	local out = {}
	if not z then return out end
	for _, d in ipairs(z:GetDescendants()) do
		if d:IsA("Model") then
			local hrp = d:FindFirstChild("HumanoidRootPart")
			local hum = d:FindFirstChildOfClass("Humanoid")
			if hrp and hum then
				local dup = false
				local p = d.Parent
				while p and p ~= z do
					if p:FindFirstChild("HumanoidRootPart") then dup = true break end
					p = p.Parent
				end
				if not dup then out[#out + 1] = { model = d, hrp = hrp, hum = hum } end
			end
		end
	end
	return out
end

local function myPos()
	local ch = plr.Character
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	return hrp and hrp.Position
end

local function weaponGuess()
	-- 手上的 → 背包里第一个 → 常识默认
	local ch = plr.Character
	if ch then
		for _, t in ipairs(ch:GetChildren()) do
			if t:IsA("Tool") then return t.Name end
		end
	end
	local bp = plr:FindFirstChild("Backpack")
	if bp then
		for _, t in ipairs(bp:GetChildren()) do
			if t:IsA("Tool") then return t.Name end
		end
	end
	return "EXPLOSIVE CROSSBOW"
end

------------------------------------------------------------------ 标定
local SHAPES = {
	{ r = math.huge, d = 2, w = true,  tag = "全图 + 伤害2 + 武器名" },
	{ r = math.huge, d = 2, w = false, tag = "全图 + 伤害2（不带武器名）" },
	{ r = 12,        d = 2, w = true,  tag = "半径12 + 伤害2 + 武器名" },
	{ r = 12,        d = 2, w = false, tag = "半径12 + 伤害2" },
	{ r = math.huge, d = 100, w = true, tag = "全图 + 伤害100 + 武器名" },
	{ r = 6,         d = 2, w = true,  tag = "半径6 + 伤害2 + 武器名" },
	{ r = math.huge, d = 1, w = true,  tag = "全图 + 伤害1 + 武器名" },
	{ r = 20,        d = 2, w = true,  tag = "半径20 + 伤害2 + 武器名" },
}

local function calibrate()
	local cands = explosionCandidates()
	if #cands == 0 then
		log("没找到任何爆炸 Remote（Knit 树里没有 explos/damage/hit 的 RF）")
		return false
	end
	local weapon = weaponGuess()
	log(("候选接口 %d 个，武器名用 %s"):format(#cands, weapon))

	for _, cand in ipairs(cands) do
		for _, sh in ipairs(SHAPES) do
			if not S.alive then return false end
			local list = zombieList()
			if #list == 0 then
				log("场上没僵尸，等下一波再标定")
				return false
			end
			local z = list[1]
			local before = z.hum.Health
			local args = { z.hrp.Position, sh.r, sh.d }
			if sh.w then args[4] = weapon end
			local ok, ret = pcall(function() return cand.obj:InvokeServer(unpack(args)) end)
			task.wait(0.45)
			local after = before
			pcall(function() after = z.hum.Health end)
			local died = (after <= 0) or (z.model.Parent == nil)
			if after < before or died then
				locked = { rf = cand.obj, r = sh.r, d = sh.d, w = sh.w and weapon or nil,
					tag = cand.tag .. " | " .. sh.tag, weapon = weapon }
				log(("✅ 标定成功：%s 回包=%s"):format(locked.tag, tostring(ret)))
				return true
			end
		end
	end
	-- 失败时把 Services 里所有 RF 名字抖出来，方便判断是不是换了接口名
	local names = {}
	local sv = servicesFolder()
	if sv then
		for _, s2 in ipairs(sv:GetChildren()) do
			local r = s2:FindFirstChild("RF")
			if r then
				for _, m in ipairs(r:GetChildren()) do
					names[#names + 1] = s2.Name .. "." .. m.Name
				end
			end
		end
	end
	log(("❌ 8 种参数 + %d 个候选接口都没掉血。现有 RF：%s"):format(
		#cands, table.concat(names, ", "):sub(1, 220)))
	return false
end

------------------------------------------------------------------ 打
local function killTick()
	if not locked then return 0 end
	local me = myPos()
	local n = 0
	for _, z in ipairs(zombieList()) do
		if z.hum.Health > 0 then
			local okDist = true
			if me then okDist = (z.hrp.Position - me).Magnitude <= S.maxRange end
			if okDist then
				local args = { z.hrp.Position, locked.r, locked.d }
				if locked.w then args[4] = locked.w end
				pcall(function() locked.rf:InvokeServer(unpack(args)) end)
				n = n + 1
			end
		end
	end
	stats.kills = stats.kills + n
	return n
end

------------------------------------------------------------------ 拾取 / 救人
local function pickupOnce()
	local re = remoteEv("PickupManager", "Collect")
	if not re then return 0 end
	local n = 0
	for _, d in ipairs(WS:GetDescendants()) do
		local id = d:GetAttribute("Id")
		if id then
			pcall(function() re:FireServer(id, "SCRAP", S.scrap) end)
			n = n + 1
			stats.pickups = stats.pickups + 1
		end
	end
	return n
end

local function hookRevive()
	local re = remoteEv("RaidManagementService", "CreateReviveBillboard")
	local fire = remoteEv("RaidManagementService", "RevivePromptTriggeredClient")
	if not (re and fire) then return false end
	re.OnClientEvent:Connect(function(_, a2)
		if not S.autoRevive then return end
		task.wait(0.1)
		pcall(function() fire:FireServer(a2) end)
		stats.revives = stats.revives + 1
	end)
	return true
end

------------------------------------------------------------------ 主流程
build()
local reviveOk = hookRevive()
log(("启动：爆炸候选 %d 个，救人=%s"):format(#explosionCandidates(), tostring(reviveOk)))

task.spawn(function()
	while S.alive do
		task.wait(1)
		if S.autoKill and not locked then
			if calibrate() then
				log("开始清场")
			else
				log("20 秒后重试标定（可能没僵尸/没波次）")
				task.wait(19)
			end
		end
	end
end)

task.spawn(function()
	while S.alive do
		task.wait(S.tick)
		if S.autoKill and locked then
			local n = killTick()
			if n > 0 then
				log(("%s｜本轮 %d 只｜累计 %d"):format(locked.tag, n, stats.kills))
			end
		end
	end
end)

task.spawn(function()
	while S.alive do
		task.wait(1.5)
		if S.autoPickup then
			local n = pickupOnce()
			if n > 0 then log(("捡废料 %d 个｜累计 %d"):format(n, stats.pickups)) end
		end
	end
end)

WS.DescendantAdded:Connect(function(v)
	if S.alive and S.autoPickup then
		local id = v:GetAttribute("Id")
		if id then
			local re = remoteEv("PickupManager", "Collect")
			if re then pcall(function() re:FireServer(id, "SCRAP", S.scrap) end) end
		end
	end
end)
