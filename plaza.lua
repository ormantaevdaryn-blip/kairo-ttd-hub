--!nonstrict
-- Kairo TTD Plaza Auto-Seller (Trading Plaza / Booth & Auction Auto-Lister)
-- Inspects your live Gem balance (Currencies.Gems), existing listings (MarketplaceUnitsSelling),
-- calculates market price in Gems (510+ units VaultedValuesX + Shiny support), and auto-lists units.

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TeleportService = game:GetService("TeleportService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local GuiService = game:GetService("GuiService")
local CollectionService = game:GetService("CollectionService")
local okVim, VirtualInputManager = pcall(function() return game:GetService("VirtualInputManager") end)
if not okVim then VirtualInputManager = nil end

if not game:IsLoaded() then
	game.Loaded:Wait()
end
local LocalPlayer = Players.LocalPlayer or Players.PlayerAdded:Wait()
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

local ENV = (type(getgenv) == "function" and getgenv()) or _G
if type(ENV) == "table" and type(ENV.TTD_PLAZA_SELLER) == "table" then
	ENV.TTD_PLAZA_SELLER.cancelled = true
end
local RUN = { cancelled = false }
if type(ENV) == "table" then ENV.TTD_PLAZA_SELLER = RUN end

local GUI_NAME = "KairoPlazaSellerGui"
local oldGui = PlayerGui:FindFirstChild(GUI_NAME)
if oldGui then oldGui:Destroy() end

local CONFIG = {
	PriceMultiplier = 0.90,      -- 0.90 = -10% (если включён процентный режим)
	UndercutMode = "flat_500",   -- "flat_500" (на N гемов меньше сервера) | "pct" (% от цены сервера)
	UndercutFlat = 500,          -- на сколько гемов меньше выставлять от цены на сервере
	PriceMode = "beat_lowest",   -- "beat_lowest" (подрезать сервер) | "market" (по VaultedValuesX)
	ServerScanIntervalSec = 20,  -- как часто парсить цены конкурентов во вкладке Buy Units (сек)
	AutoReprice5mEnabled = true, -- каждые 5 минут после выставления парсить сервер и ставить -100 Gems
	AutoRepriceIntervalSec = 300,-- интервал авто-перепарса сервера (300с = 5 минут)
	AutoRepriceUndercut = 100,   -- на сколько гемов дешевле выставлять при 5-минутном перепарсе
	LowDemandEnabled = true,     -- смотреть ликвидность (Demand) на VaultedValuesX
	LowDemandMax = 2,            -- слабый спрос (<=2/10, если не ушёл в мусор) -> скидка 50%
	LowDemandMultiplier = 0.5,   -- в 2 раза меньше цены для слаболиквидных юнитов
	CompMinFloorRatio = 0.45,    -- мин. порог цены при конкурентной подрезке под сервер (45% от старта)
	TrashGemThreshold = 10000,   -- всё дешевле 10,000 Gems продаётся за Coins через SellTroops
	TrashIlliquidEnabled = true, -- неликвид с низким спросом (<= TrashIlliquidMaxDemand) сразу в мусор за Coins
	TrashIlliquidMaxDemand = 1,  -- порог неликвида (<= 1/10: 0/10, 0.1/10, 1/10 -> Coins; 2 = также <= 2/10)
	SellTrashForCoins = true,    -- продавать мусор (< 10K Gems и неликвид) за Coins перед выставлением
	AutoTriggerAtBooth = true,   -- авто-запуск при подходе к стойке / открытии GUI стойки
	BoothDetectRadius = 16,      -- дистанция подхода к стойке в стадах
	MinPrice = 10,               -- минимум Gems за лот при выставлении (если lowest маленький, например 200)
	MaxSlots = 15,               -- максимум слотов (в интерфейсе учитывается реальный счётчик X/10 или X/15)
	DelayBetweenLists = 0.12,    -- пауза при пропуске (сек)
	PostListCooldown = 2.4,      -- авто-пауза КД после успешного выставления (сек, автоподстройка при КД)
	PostUnlistCooldown = 1.9,    -- авто-пауза КД после снятия лота с продажи (сек)
	LoopInterval = 4.0,          -- пауза цикла проверки новых юнитов / продаж
	AntiAfkEnabled = true,       -- защита от 20-минутного кика за бездействие (Anti-AFK)
	SortMode = "rich_first",     -- "rich_first" | "cheap_first"
	SkipEquipped = true,         -- не трогать юнитов из активного хотбара
	Mode = "booth",              -- "booth" (UI Sell Units) | "auction" (Auction_List)
	AutoHopEnabled = true,       -- авто-переход на более полный сервер, если тут мало людей и будка ещё не занята
	AutoHopRatio = 0.75,         -- прыгать если занято меньше 75% мест (например < 30/40)
	MinHopGain = 4,              -- минимум на сколько больше игроков должно быть на новом сервере
	AutoHopInterval = 18,        -- интервал проверки более крупных серверов (сек)
	RichBuyerMinGems = 10000,    -- от скольких Gems игрок считается реальным покупателем
	MinRichBuyers = 5,           -- сколько минимум богатых покупателей нужно на сервере
	PoorServersFile = "kairo_poor_servers.json",
	VvxHubId = "b38950b8-1946-48ad-82c7-6f9ab07e1219",
	VvxListId = "f87e010b-1069-4567-b259-f70c9b1cad97",
	VvxCacheFile = "kairo_vvx_live_cache.json",
	SaveFile = "kairo_plaza_seller_v3.json",
	BlockedRemotes = {
		["Test Remotes [Don't Fire/Invoke Them Or You Will Be Kicked]"] = true,
	},
	FallbackByRarity = {
		Basic = 25,
		Uncommon = 50,
		Rare = 100,
		Epic = 250,
		Legendary = 500,
		Mythic = 2500,
		Exclusive = 5000,
		Godly = 25000,
		Ultimate = 150000,
		Celestial = 350000,
	},
	IgnoreUnitIds = {
		-- ["TitanSpeakerman3"] = true,
	},
}

-- VaultedValuesX Price Table (510 units: normal v / shiny sv)
local PRICES: { [string]: { n: string, r: string, v: number, sv: number } } = {
	["TitanSpeakerman3"] = { n = "Titan Speakerman 3.0", r = "Celestial", v = 5750000, sv = 0 },
	["TitanColosseusMaximus"] = { n = "Titan Colosseus Maximus", r = "Celestial", v = 3500000, sv = 0 },
	["ChainedWatchmanOfDoom"] = { n = "Chained Watchman Of Doom", r = "Celestial", v = 1375000, sv = 45000000 },
	["PuppetMasterTVMan"] = { n = "Puppet Master TV Man", r = "Celestial", v = 750000, sv = 15000000 },
	["TitanAbomination"] = { n = "Titan Abomination", r = "Celestial", v = 700000, sv = 150000000 },
	["OmegaReactorOverlord"] = { n = "Omega Reactor Overlord", r = "Celestial", v = 650000, sv = 25000000 },
	["TitanWatchmanOfDoom"] = { n = "Titan Watchman Of Doom", r = "Celestial", v = 650000, sv = 5000000 },
	["FuturisticG-Man"] = { n = "Futuristic G-Man", r = "Celestial", v = 625000, sv = 10000000 },
	["ExecutionerTitanSpeakerman"] = { n = "Executioner Speakerman", r = "Celestial", v = 575000, sv = 4750000 },
	["PlasmaTitanCameraman"] = { n = "Plasma Titan Cameraman", r = "Celestial", v = 500000, sv = 5750000 },
	["SummerJuggernaut"] = { n = "Summer Juggernaut", r = "Celestial", v = 425000, sv = 5000000 },
	["TitanKrampus"] = { n = "Titan Krampus", r = "Celestial", v = 375000, sv = 6000000 },
	["TitanMafiaToilet"] = { n = "Titan Mafia Toilet", r = "Celestial", v = 350000, sv = 20000000 },
	["GoldenTitanSpeakerman"] = { n = "Golden Speakerman Titan", r = "Ultimate", v = 12000000, sv = 0 },
	["TelanthricTitan"] = { n = "Telanthric Titan", r = "Ultimate", v = 10250000, sv = 1200000000 },
	["NukeTVMan"] = { n = "Nuke Titan TV Man", r = "Ultimate", v = 7250000, sv = 800000000 },
	["UpgradedTitanClockman"] = { n = "Upgraded Titan Clockman", r = "Ultimate", v = 6250000, sv = 0 },
	["FrostTitanSpeakerman"] = { n = "Frost Speakerman Titan", r = "Ultimate", v = 6000000, sv = 1000000000 },
	["HackedJuggernautTitan"] = { n = "Hacked Juggernaut Titan", r = "Ultimate", v = 5000000, sv = 1350000000 },
	["UpgradedTitanDrilldragon"] = { n = "Upgraded Titan Drilldragon", r = "Ultimate", v = 2250000, sv = 300000000 },
	["ChronoClockman"] = { n = "Chrono Clockman", r = "Ultimate", v = 1500000, sv = 1180000000 },
	["FuturisticTitanSpeakerman"] = { n = "Futuristic Titan Speakerman", r = "Ultimate", v = 1400000, sv = 800000000 },
	["TitanWarlordClockman"] = { n = "Titan Warlord Clockman", r = "Ultimate", v = 1125000, sv = 35000000 },
	["Jeffrey"] = { n = "Jeffrey", r = "Ultimate", v = 1000000, sv = 12500000 },
	["QuantumCameraman"] = { n = "Quantum Cameraman", r = "Ultimate", v = 1000000, sv = 6750000 },
	["TitanCryoClockStriker"] = { n = "Titan Cryo Clock Striker", r = "Ultimate", v = 1000000, sv = 140000000 },
	["TitanAstroDuchess"] = { n = "Titan Astro Duchess", r = "Ultimate", v = 800000, sv = 800000000 },
	["SinisterTitanClockman"] = { n = "Sinister Titan Clockman", r = "Ultimate", v = 775000, sv = 15000000 },
	["UpgradedTitanDrillMan"] = { n = "Upgraded Titan Drillman", r = "Ultimate", v = 750000, sv = 350000000 },
	["TitanGlacierTVMan"] = { n = "Titan Glacier TV Man", r = "Ultimate", v = 550000, sv = 10000000 },
	["CloneTitanTVMan"] = { n = "Clone Titan TV Man", r = "Ultimate", v = 500000, sv = 11500000 },
	["AngelicGuardian"] = { n = "Angelic Guardian", r = "Ultimate", v = 325000, sv = 9250000 },
	["TitanClockmaker"] = { n = "Titan Clockmaker", r = "Ultimate", v = 230000, sv = 3750000 },
	["TitanPlungerCameraman"] = { n = "Titan Plunger Cameraman", r = "Ultimate", v = 210000, sv = 10000000 },
	["OwnerCameraman"] = { n = "Owner Cameraman", r = "Ultimate", v = 192500, sv = 5000000 },
	["TitanBucketHeadSpeakerWoman"] = { n = "Titan Bucket Head Speaker Woman", r = "Ultimate", v = 187500, sv = 6000000 },
	["FuturisticTitanCameraman"] = { n = "Futuristic Titan Cameraman", r = "Ultimate", v = 150000, sv = 5000000 },
	["TitanGardeningCameraman"] = { n = "Titan Gardening Cameraman", r = "Ultimate", v = 100000, sv = 1250000 },
	["TitanPilgrimCameraman"] = { n = "Titan Pilgrim Cameraman", r = "Ultimate", v = 82500, sv = 1750000 },
	["TitanYetiTVMan"] = { n = "Titan Yeti TV Man", r = "Ultimate", v = 29000, sv = 250000 },
	["KaijuTitanSpeakerman"] = { n = "Komodo Speakerman Titan", r = "Ultimate", v = 0, sv = 0 },
	["TitanReaperCameraman"] = { n = "Titan Reaper Cameraman", r = "Ultimate", v = 0, sv = 0 },
	["ChiefClockman"] = { n = "Chief Clockman", r = "Godly", v = 1000000, sv = 0 },
	["ChiefDrillman"] = { n = "Chief Drillman", r = "Godly", v = 900000, sv = 700000000 },
	["GoldenFutureLargeClockman"] = { n = "Golden Future Large Clockman", r = "Godly", v = 500000, sv = 950000000 },
	["TitanFreedomSpeakerman"] = { n = "Titan Freedom Speakerman", r = "Godly", v = 500000, sv = 350000000 },
	["TitanGrillTVMan"] = { n = "Titan Grill TV Man", r = "Godly", v = 500000, sv = 60000000 },
	["AquatitanSpeakerman"] = { n = "Aquatitan Speakerman", r = "Godly", v = 400000, sv = 67000000000 },
	["TitanFireworkMan"] = { n = "Titan Firework Man", r = "Godly", v = 400000, sv = 975000000 },
	["TitanDiceMan"] = { n = "Titan Dice Man", r = "Godly", v = 325000, sv = 5000000 },
	["TitanPencilWoman"] = { n = "Titan Pencil Woman", r = "Godly", v = 325000, sv = 450000000 },
	["RAMTVMan"] = { n = "RAM TV Man", r = "Godly", v = 150000, sv = 4250000 },
	["WitchCamerawoman"] = { n = "Witch Camerawoman", r = "Godly", v = 130000, sv = 13500000 },
	["FallenClockman"] = { n = "Fallen Clockman", r = "Godly", v = 125000, sv = 5000000 },
	["TitanTurkeyMan"] = { n = "Titan Turkey Man", r = "Godly", v = 100000, sv = 9250000 },
	["ManFaceMan"] = { n = "Man Face Man", r = "Godly", v = 82500, sv = 1000000 },
	["GingerbreadHouse"] = { n = "Gingerbread House", r = "Godly", v = 75000, sv = 1200000 },
	["KingDrillman"] = { n = "King Drillman", r = "Godly", v = 75000, sv = 3000000 },
	["TitanDoomspeaker"] = { n = "Titan Doomspeaker", r = "Godly", v = 75000, sv = 4000000 },
	["CameraMothership"] = { n = "Camera Mothership", r = "Godly", v = 70000, sv = 2500000 },
	["ChillClockGuy"] = { n = "Chill Clock Guy", r = "Godly", v = 70000, sv = 4750000 },
	["NutcrackerCameraman"] = { n = "Nutcracker Cameraman", r = "Godly", v = 60000, sv = 775000 },
	["POVCameraman"] = { n = "POV Cameraman", r = "Godly", v = 60000, sv = 1800000 },
	["MechBunnyTitan"] = { n = "Mech Bunny Titan", r = "Godly", v = 50000, sv = 450000000 },
	["RainbowFutureLargeClockman"] = { n = "Rainbow Future Large Clockman", r = "Godly", v = 50000, sv = 925000 },
	["TitanCenturionSpeakerman"] = { n = "Titan Centurion Speakerman", r = "Godly", v = 45000, sv = 125000 },
	["TitanSwatCameraman"] = { n = "Titan Swat Cameraman", r = "Godly", v = 40000, sv = 2500000 },
	["TitanReaperSpeakerman"] = { n = "Titan Reaper Speakerman", r = "Godly", v = 20000, sv = 150000 },
	["UpgradedStriderToilet"] = { n = "Upgraded Strider Toilet", r = "Godly", v = 20000, sv = 525000 },
	["VolcanicTitan"] = { n = "Volcanic Titan", r = "Godly", v = 20000, sv = 0 },
	["CloneTitanCameraman"] = { n = "Clone Titan Cameraman", r = "Godly", v = 17500, sv = 475000 },
	["MafiaBossCameraman"] = { n = "Mafia Boss Cameraman", r = "Godly", v = 17500, sv = 825000 },
	["MysticalTitan"] = { n = "Mystical Titan", r = "Godly", v = 12500, sv = 87500 },
	["TitanCameraStrider"] = { n = "Titan Camera Strider", r = "Godly", v = 12500, sv = 125000 },
	["UpgradedTitanCinemaman"] = { n = "Upgraded Titan Cinemaman", r = "Godly", v = 12500, sv = 200000 },
	["WastelandEnforcer"] = { n = "Wasteland Enforcer", r = "Godly", v = 12500, sv = 125000 },
	["AxeUpgradedTitanSpeakerman"] = { n = "Axe Upgraded Titan Speakerman", r = "Godly", v = 10000, sv = 87500 },
	["BossToiletUnit"] = { n = "Boss Toilet", r = "Godly", v = 10000, sv = 125000 },
	["ChickenstormDrillman"] = { n = "Chickenstorm Drillman", r = "Godly", v = 10000, sv = 175000 },
	["EmperorCameraman"] = { n = "Emperor Cameraman", r = "Godly", v = 10000, sv = 150000 },
	["Larry"] = { n = "Larry", r = "Godly", v = 10000, sv = 150000 },
	["SergeantDrillman"] = { n = "Sergeant Drillman", r = "Godly", v = 10000, sv = 475000 },
	["TitanLuckbringerDrillman"] = { n = "Titan Luckbringer Drillman", r = "Godly", v = 10000, sv = 900000 },
	["TitanParadoxDrillman"] = { n = "Titan Paradox Drillman", r = "Godly", v = 10000, sv = 225000 },
	["CameraTurkey"] = { n = "Camera Turkey", r = "Godly", v = 7500, sv = 62500 },
	["EternalClockTitan"] = { n = "Eternal Clock Titan", r = "Godly", v = 7500, sv = 100000 },
	["TitanBasketman"] = { n = "Titan Basketman", r = "Godly", v = 7500, sv = 100000 },
	["TitanCH4DCameraman"] = { n = "Titan CH4D Cameraman", r = "Godly", v = 7500, sv = 150000 },
	["TitanPresentMan"] = { n = "Titan Present Man", r = "Godly", v = 7500, sv = 0 },
	["SkibidiClaus"] = { n = "Skibidi Claus", r = "Godly", v = 6500, sv = 125000 },
	["TitanFastArmoredCameraman"] = { n = "Titan Fast Armored Cameraman", r = "Godly", v = 6500, sv = 100000 },
	["TitanCinnamonman"] = { n = "Titan Cinnamon Man", r = "Godly", v = 6250, sv = 62500 },
	["LoveBladeCameraman"] = { n = "Love Blade Cameraman", r = "Godly", v = 5500, sv = 625000 },
	["Bartholomew"] = { n = "Bartholomew", r = "Godly", v = 5000, sv = 150000 },
	["TitanShiverguardClockman"] = { n = "Titan Shiverguard Clockman", r = "Godly", v = 5000, sv = 15000 },
	["IceEmperorTitanCameraman"] = { n = "Ice Emperor Titan Cameraman", r = "Godly", v = 3750, sv = 17500 },
	["FuturisticScientist"] = { n = "Futuristic Scientist", r = "Godly", v = 3000, sv = 25000 },
	["FuturisticTitanTVMan"] = { n = "Futuristic Titan TV Man", r = "Godly", v = 3000, sv = 25000 },
	["SnowglobeTVMan"] = { n = "Snowglobe TV Man", r = "Godly", v = 2250, sv = 30000 },
	["OracleSpeakerman"] = { n = "Oracle Speakerman", r = "Godly", v = 800, sv = 10000 },
	["CopCameraman"] = { n = "Cop Cameraman", r = "Godly", v = 0, sv = 0 },
	["CrossSpeakerwoman"] = { n = "Cross Speakerwoman", r = "Godly", v = 0, sv = 0 },
	["KrampusCameraman"] = { n = "Krampus Cameraman", r = "Godly", v = 0, sv = 0 },
	["LowFlowTVMan"] = { n = "Low Flow TV Man", r = "Godly", v = 0, sv = 0 },
	["TitanCactusMan"] = { n = "Titan Cactus Man", r = "Exclusive", v = 5000000, sv = 0 },
	["TitanInfectedSpeakerman"] = { n = "Titan Infected Speakerman", r = "Exclusive", v = 3750000, sv = 850000000 },
	["DJTVMan"] = { n = "DJ TV Man", r = "Exclusive", v = 1750000, sv = 16700000000 },
	["GammaRaySniper"] = { n = "Gamma Ray Sniper", r = "Exclusive", v = 1500000, sv = 800000000 },
	["OctopusVIP"] = { n = "Octopus VIP", r = "Exclusive", v = 1400000, sv = 14000000 },
	["TitanMicrophoneMan"] = { n = "Titan Microphone Man", r = "Exclusive", v = 1100000, sv = 16000000 },
	["TitanMeatballMan"] = { n = "Titan Meatball Man", r = "Exclusive", v = 1000000, sv = 280000000 },
	["Backman"] = { n = "Backman", r = "Exclusive", v = 900000, sv = 13500000 },
	["Telanthric"] = { n = "Telanthric", r = "Exclusive", v = 875000, sv = 450000000 },
	["UpgradedScientistClockman"] = { n = "Upgraded Scientist Clockman", r = "Exclusive", v = 725000, sv = 11500000 },
	["EngineerSpeakerman"] = { n = "Engineer Speakerman", r = "Exclusive", v = 675000, sv = 11250000 },
	["CarnivalBassBlasterSpeakerman"] = { n = "Carnival Bass Blaster Speakerman", r = "Exclusive", v = 600000, sv = 100000000 },
	["EngineerCameraman"] = { n = "Engineer Cameraman", r = "Exclusive", v = 600000, sv = 0 },
	["SpiderTV"] = { n = "Spider TV", r = "Exclusive", v = 600000, sv = 1500000000 },
	["ScientistCameraman1337"] = { n = "Scientist Cameraman 1337", r = "Exclusive", v = 575000, sv = 5000000 },
	["TitanForcefieldMan"] = { n = "Titan Forcefield Man", r = "Exclusive", v = 525000, sv = 5250000 },
	["TitanPrinterMan"] = { n = "Titan Printer Man", r = "Exclusive", v = 350000, sv = 20000000 },
	["TitanFanman"] = { n = "Titan Fanman", r = "Exclusive", v = 275000, sv = 450000000 },
	["TitanTrapMan"] = { n = "Titan Trap Man", r = "Exclusive", v = 275000, sv = 5000000 },
	["GalaxyTungTung"] = { n = "Galaxy Tung Tung", r = "Exclusive", v = 250000, sv = 13500000 },
	["LargeForcefieldCameraman"] = { n = "Large Forcefield Cameraman", r = "Exclusive", v = 207500, sv = 775000 },
	["HyperUpgradedTitanSpeakerman"] = { n = "Hyper Upgraded Titan Speakerman", r = "Exclusive", v = 200000, sv = 500000000 },
	["TitanForcefieldWoman"] = { n = "Titan Forcefield Woman", r = "Exclusive", v = 200000, sv = 1750000 },
	["CorruptBombardiroCrocodilo"] = { n = "Corrupt Bombardiro Crocodilo", r = "Exclusive", v = 175000, sv = 20000000 },
	["PrinterHenchman"] = { n = "Printer Henchman", r = "Exclusive", v = 137500, sv = 4750000 },
	["ZombieTitanTVMan"] = { n = "Zombie Titan TV Man", r = "Exclusive", v = 125000, sv = 2000000 },
	["ForcefieldCameraman"] = { n = "Forcefield Cameraman", r = "Exclusive", v = 120000, sv = 307500 },
	["Lucky3DPrinterman"] = { n = "Lucky 3D Printerman", r = "Exclusive", v = 112500, sv = 1750000 },
	["CageScientistClockman"] = { n = "Cage Scientist Clockman", r = "Exclusive", v = 100000, sv = 0 },
	["CyberTitanCameraman"] = { n = "Cyber Titan Cameraman", r = "Exclusive", v = 100000, sv = 1250000 },
	["RingmasterCameraman"] = { n = "Ringmaster Cameraman", r = "Exclusive", v = 100000, sv = 4250000 },
	["TitanSamuraiSpeakerwoman"] = { n = "Titan Samurai Speakerwoman", r = "Exclusive", v = 100000, sv = 3750000 },
	["ZombieHordeCameraman"] = { n = "Zombie Horde Cameraman", r = "Exclusive", v = 92500, sv = 8000000 },
	["TitanAngelicCameraman"] = { n = "Titan Angelic Cameraman", r = "Exclusive", v = 85000, sv = 4250000 },
	["NorthernTitanClockman"] = { n = "Northern Titan Clockman", r = "Exclusive", v = 80000, sv = 900000 },
	["TitanAlienMan"] = { n = "Titan Alien Man", r = "Exclusive", v = 80000, sv = 925000 },
	["BalloonPopTVMan"] = { n = "Balloon Pop TV Man", r = "Exclusive", v = 75000, sv = 1500000 },
	["TitanSamuraiCameraman"] = { n = "Titan Samurai Cameraman", r = "Exclusive", v = 70000, sv = 9000000 },
	["TitanSantaTVMan"] = { n = "Titan Santa TV Man", r = "Exclusive", v = 70000, sv = 1225000 },
	["AstroBossToilet"] = { n = "Astro Boss Toilet", r = "Exclusive", v = 60000, sv = 575000 },
	["CameramanCommander"] = { n = "Commander Cameraman", r = "Exclusive", v = 60000, sv = 0 },
	["CornFarmer"] = { n = "Corn Farmer", r = "Exclusive", v = 60000, sv = 700000 },
	["JuggernautTitanTVMan"] = { n = "Juggernaut Titan TV Man", r = "Exclusive", v = 60000, sv = 525000 },
	["SigmaDrillman"] = { n = "Sigma Drillman", r = "Exclusive", v = 60000, sv = 45000000 },
	["SpeakerRepairDrone"] = { n = "Speaker Repair Drone", r = "Exclusive", v = 60000, sv = 9223372036854776000 },
	["TitanSantaCameraman"] = { n = "Titan Santa Cameraman", r = "Exclusive", v = 60000, sv = 225000 },
	["TitanSpeakerStrider"] = { n = "Titan Speaker Strider", r = "Exclusive", v = 57500, sv = 387500 },
	["TitanAdminCameraman"] = { n = "Titan Admin Cameraman", r = "Exclusive", v = 52500, sv = 1250000 },
	["ChronoSkull"] = { n = "Chrono Skull", r = "Exclusive", v = 50000, sv = 3000000 },
	["SamuraiCameraman"] = { n = "Samurai Cameraman", r = "Exclusive", v = 50000, sv = 500000 },
	["ShogunCameraman"] = { n = "Shogun Cameraman", r = "Exclusive", v = 50000, sv = 525000 },
	["TitanEggreaper"] = { n = "Titan Eggreaper", r = "Exclusive", v = 42500, sv = 1000000 },
	["BossToilet5"] = { n = "Boss Toilet 5.0", r = "Exclusive", v = 40000, sv = 750000 },
	["Chair"] = { n = "Chair", r = "Exclusive", v = 40000, sv = 6500000 },
	["VikingSpeakerman"] = { n = "Viking Speakerman", r = "Exclusive", v = 37500, sv = 625000 },
	["ScientistSpeakerman"] = { n = "Scientist Speakerman", r = "Exclusive", v = 35000, sv = 650000 },
	["TitanTitanMan"] = { n = "Titan Titan Man", r = "Exclusive", v = 35000, sv = 1000000 },
	["ForcefieldSpeakerman"] = { n = "Forcefield Speakerman", r = "Exclusive", v = 32500, sv = 100000 },
	["BrutusTheBound"] = { n = "Brutus The Bound", r = "Exclusive", v = 30000, sv = 3500000 },
	["CameraDrone"] = { n = "Camera Repair Drone", r = "Exclusive", v = 30000, sv = 0 },
	["DiceCameraman"] = { n = "Dice Cameraman", r = "Exclusive", v = 30000, sv = 50000 },
	["DisasterScientistMech"] = { n = "Disaster Scientist Mech", r = "Exclusive", v = 30000, sv = 5000000 },
	["DualBladeSamuraiCameraman"] = { n = "Dual Blade Samurai Cameraman", r = "Exclusive", v = 30000, sv = 70000 },
	["InfectedFutureClockman"] = { n = "Infected Future Clockman", r = "Exclusive", v = 30000, sv = 175000 },
	["InfectedToilet"] = { n = "Infected Toilet", r = "Exclusive", v = 30000, sv = 2000000 },
	["SpeakerDrillPencilClockTVCameraman"] = { n = "Speaker Drill Pencil Clock TV Cameraman", r = "Exclusive", v = 30000, sv = 1750000 },
	["SwatMutantToilet"] = { n = "Swat Mutant Toilet", r = "Exclusive", v = 30000, sv = 0 },
	["TitanBeachBallMan"] = { n = "Titan Beach Ball Man", r = "Exclusive", v = 30000, sv = 0 },
	["TitanOctopusMan"] = { n = "Titan Octopus Man", r = "Exclusive", v = 30000, sv = 55000 },
	["TitanReaperTVMan"] = { n = "Titan Reaper TV Man", r = "Exclusive", v = 30000, sv = 2750000 },
	["AstroUpgradedTitanCameraman"] = { n = "Astro Upgraded Titan Cameraman", r = "Exclusive", v = 27500, sv = 0 },
	["HunterAstroMutant"] = { n = "Hunter Astro Mutant", r = "Exclusive", v = 27500, sv = 90000 },
	["TitanChimneyMan"] = { n = "Titan Chimney Man", r = "Exclusive", v = 27500, sv = 70000 },
	["TitanCrocodileSpeakerman"] = { n = "Titan Crocodile Speakerman", r = "Exclusive", v = 27500, sv = 125000 },
	["AstroLargeTVMan"] = { n = "Astro Large TV Man", r = "Exclusive", v = 25000, sv = 0 },
	["BeretCameraman"] = { n = "Beret Cameraman", r = "Exclusive", v = 25000, sv = 0 },
	["Clockwoman"] = { n = "Clockwoman", r = "Exclusive", v = 25000, sv = 0 },
	["Drillwoman"] = { n = "Drillwoman", r = "Exclusive", v = 25000, sv = 9000000 },
	["InfectedPlungerMan"] = { n = "Infected Plunger Man", r = "Exclusive", v = 25000, sv = 600 },
	["SamuraiSpeakerman"] = { n = "Samurai Speakerman", r = "Exclusive", v = 25000, sv = 0 },
	["TheGoldenSkibidi"] = { n = "The Golden Skibidi", r = "Exclusive", v = 25000, sv = 300000 },
	["TitanClockMan"] = { n = "Titan Clock Man", r = "Exclusive", v = 25000, sv = 0 },
	["GiraffaMeloniera"] = { n = "Giraffa Meloniera", r = "Exclusive", v = 22000, sv = 1000000 },
	["BombardiroCrocodilo"] = { n = "Bombardiro Crocodilo", r = "Exclusive", v = 20000, sv = 1000000 },
	["CorruptedTitanClockMan"] = { n = "Corrupted Titan Clock Man", r = "Exclusive", v = 20000, sv = 400000 },
	["Fanman"] = { n = "Fanman", r = "Exclusive", v = 20000, sv = 0 },
	["GravityGunCameraman"] = { n = "Gravity Gun Cameraman", r = "Exclusive", v = 20000, sv = 2000000 },
	["GreenLaserCameraman"] = { n = "Green Laser Cameraman", r = "Exclusive", v = 20000, sv = 200000 },
	["iamEvan"] = { n = "iamEvan", r = "Exclusive", v = 20000, sv = 500000 },
	["LargePrinterMan"] = { n = "Large Printer Man", r = "Exclusive", v = 20000, sv = 0 },
	["PrinterMan"] = { n = "Printer Man", r = "Exclusive", v = 20000, sv = 0 },
	["StreamerCameraman"] = { n = "Streamer Cameraman", r = "Exclusive", v = 20000, sv = 0 },
	["SummonerPencilman"] = { n = "Summoner Pencilman", r = "Exclusive", v = 20000, sv = 0 },
	["TitanKrakenSpeakerman"] = { n = "Titan Kraken Speakerman", r = "Exclusive", v = 20000, sv = 500000 },
	["TitanLeviathanSpeakerman"] = { n = "Titan Leviathan Speakerman", r = "Exclusive", v = 20000, sv = 500000 },
	["ToiletMan"] = { n = "Toilet Man", r = "Exclusive", v = 20000, sv = 0 },
	["UpgradedLargeLaserCameraman"] = { n = "Upgraded Large Laser Cameraman", r = "Exclusive", v = 20000, sv = 0 },
	["TVWoman"] = { n = "TV Woman", r = "Exclusive", v = 17500, sv = 0 },
	["DarkPrinterMan"] = { n = "Dark Printer Man", r = "Exclusive", v = 15000, sv = 0 },
	["DJSpeakerman"] = { n = "DJ Speakerman", r = "Exclusive", v = 15000, sv = 0 },
	["JetpackCameraman"] = { n = "Jetpack Cameraman", r = "Exclusive", v = 15000, sv = 0 },
	["SaberMutantToilet"] = { n = "Saber Mutant Toilet", r = "Exclusive", v = 15000, sv = 0 },
	["ScientistMech"] = { n = "Scientist Mech", r = "Exclusive", v = 15000, sv = 0 },
	["SwordLargeCameraman"] = { n = "Sword Large Cameraman", r = "Exclusive", v = 15000, sv = 0 },
	["TitanDrillMan"] = { n = "Titan Drillman", r = "Exclusive", v = 15000, sv = 0 },
	["UpgradedCameraSpider"] = { n = "Upgraded Camera Spider", r = "Exclusive", v = 15000, sv = 0 },
	["ScientistTVMan"] = { n = "Scientist TV Man", r = "Exclusive", v = 12500, sv = 0 },
	["AmplifierMicrophoneMan"] = { n = "Amplifier Microphone Man", r = "Exclusive", v = 10000, sv = 600000 },
	["FlamethrowerCameraman"] = { n = "Flamethrower Cameraman", r = "Exclusive", v = 10000, sv = 0 },
	["GhostCameraman"] = { n = "Ghost Cameraman", r = "Exclusive", v = 10000, sv = 0 },
	["LargeFanman"] = { n = "Large Fanman", r = "Exclusive", v = 10000, sv = 0 },
	["LargeScientistCameraman"] = { n = "Large Scientist Cameraman", r = "Exclusive", v = 10000, sv = 550000000 },
	["ScientistCameraman"] = { n = "Scientist Cameraman", r = "Exclusive", v = 10000, sv = 157000000 },
	["TitanCameraman"] = { n = "Titan Cameraman", r = "Exclusive", v = 10000, sv = 0 },
	["TitanOrcaSpeakerman"] = { n = "Titan Orca Speakerman", r = "Exclusive", v = 10000, sv = 9200 },
	["TitanSharkSpeakerman"] = { n = "Titan Shark Speakerman", r = "Exclusive", v = 10000, sv = 4600 },
	["CrabCameraman"] = { n = "Crab Cameraman", r = "Exclusive", v = 9500, sv = 0 },
	["BombombiniGusini"] = { n = "Bombombini Gusini", r = "Exclusive", v = 7500, sv = 400 },
	["MaceCameraman"] = { n = "Mace Cameraman", r = "Exclusive", v = 7500, sv = 0 },
	["VeryImportantTitan"] = { n = "Very Important Titan", r = "Exclusive", v = 7500, sv = 225000 },
	["JetpackMaceCameraman"] = { n = "Jetpack Mace Cameraman", r = "Exclusive", v = 7000, sv = 0 },
	["ShrimpSpeakerman"] = { n = "Shrimp Speakerman", r = "Exclusive", v = 6500, sv = 0 },
	["MicrophoneMan"] = { n = "Microphone Man", r = "Exclusive", v = 6000, sv = 0 },
	["ShieldCameraman"] = { n = "Shield Cameraman", r = "Exclusive", v = 5000, sv = 750000 },
	["AnnouncerCameraman"] = { n = "Announcer Cameraman", r = "Exclusive", v = 3750, sv = 800000 },
	["BassMicrophoneMan"] = { n = "Bass Microphone Man", r = "Exclusive", v = 3500, sv = 0 },
	["OctopusCameraman"] = { n = "Octopus Cameraman", r = "Exclusive", v = 3000, sv = 0 },
	["OctopusTVMan"] = { n = "Octopus TV Man", r = "Exclusive", v = 3000, sv = 0 },
	["ToxicUpgradedTitanCameraman"] = { n = "Toxic Upgraded Titan Cameraman", r = "Exclusive", v = 3000, sv = 800000 },
	["Tralala"] = { n = "Tralalero Tralala", r = "Exclusive", v = 2500, sv = 12500 },
	["BrrBrrPatapim"] = { n = "Brr Brr Patapim", r = "Exclusive", v = 2400, sv = 20000 },
	["BonecaAmbalabu"] = { n = "Boneca Ambalabu", r = "Exclusive", v = 2000, sv = 20000 },
	["CameraSpider"] = { n = "Camera Spider", r = "Exclusive", v = 2000, sv = 210000 },
	["CappuccinoAssassino"] = { n = "Cappuccino Assassino", r = "Exclusive", v = 2000, sv = 15000 },
	["ChimpanziniBananini"] = { n = "Chimpanzini Bananini", r = "Exclusive", v = 2000, sv = 15000 },
	["HamburgerTVMan"] = { n = "Hamburger TV Man", r = "Exclusive", v = 2000, sv = 0 },
	["ShieldMicrophoneMan"] = { n = "Shield Microphone Man", r = "Exclusive", v = 2000, sv = 0 },
	["HotDogSpeakerman"] = { n = "Hot Dog Speakerman", r = "Exclusive", v = 1500, sv = 0 },
	["SawUpgradedTitanCameraman"] = { n = "Saw Upgraded Titan Cameraman", r = "Exclusive", v = 1500, sv = 650000 },
	["TrapMan"] = { n = "Trap Man", r = "Exclusive", v = 1250, sv = 0 },
	["HazmatCameraman"] = { n = "Hazmat Cameraman", r = "Exclusive", v = 1000, sv = 27500 },
	["SpeakerSpider"] = { n = "Speaker Spider", r = "Exclusive", v = 1000, sv = 6500000 },
	["StaticSpeakerman"] = { n = "Static Speakerman", r = "Exclusive", v = 1000, sv = 0 },
	["VIPCameraman"] = { n = "VIP Cameraman", r = "Exclusive", v = 1000, sv = 10000 },
	["TungTung"] = { n = "Tung Tung", r = "Exclusive", v = 800, sv = 600 },
	["Pool"] = { n = "Pool", r = "Exclusive", v = 750, sv = 0 },
	["SledgehammerSpeakerman"] = { n = "Sledgehammer Speakerman", r = "Exclusive", v = 250, sv = 10000 },
	["BladeSpeakerman"] = { n = "Blade Speakerman", r = "Exclusive", v = 100, sv = 5000 },
	["DementedTitanCameraman"] = { n = "Demented Titan Cameraman", r = "Exclusive", v = 0, sv = 0 },
	["KingpinTitanCameraman"] = { n = "Kingpin Titan Cameraman", r = "Exclusive", v = 0, sv = 0 },
	["PhysicianSpeakerman"] = { n = "Physician Speakerman", r = "Exclusive", v = 0, sv = 0 },
	["CorruptedCameraman"] = { n = "Corrupted Cameraman", r = "Mythic", v = 1000000, sv = 0 },
	["HammerPencilman"] = { n = "Hammer Pencilman", r = "Mythic", v = 325000, sv = 0 },
	["SolarFlareTVMan"] = { n = "Solar Flare TV Man", r = "Mythic", v = 250000, sv = 0 },
	["ChefTVMan"] = { n = "Chef TV Man", r = "Mythic", v = 187500, sv = 0 },
	["TitanCloverMan"] = { n = "Titan Clover Man", r = "Mythic", v = 187500, sv = 175000 },
	["TitanMogman"] = { n = "Titan Mogman", r = "Mythic", v = 175000, sv = 1000000 },
	["LargeClockman"] = { n = "Large Clockman", r = "Mythic", v = 125000, sv = 100000000 },
	["ScientistClockman"] = { n = "Scientist Clockman", r = "Mythic", v = 125000, sv = 0 },
	["HealerTVWoman"] = { n = "Healer TV Woman", r = "Mythic", v = 100000, sv = 0 },
	["LargeFireworkCameraman"] = { n = "Large Firework Cameraman", r = "Mythic", v = 100000, sv = 0 },
	["ScientistDrillman"] = { n = "Scientist Drillman", r = "Mythic", v = 100000, sv = 3000000 },
	["TitanBoomboxMan"] = { n = "Titan Boombox Man", r = "Mythic", v = 100000, sv = 200000000 },
	["VampireCameraman"] = { n = "Vampire Cameraman", r = "Mythic", v = 90000, sv = 9000000 },
	["GrimReaperman"] = { n = "Grim Reaperman", r = "Mythic", v = 60000, sv = 1000000 },
	["TitanSigmaMan"] = { n = "Titan Sigma Man", r = "Mythic", v = 50000, sv = 0 },
	["TurkeyHerderSpeakerman"] = { n = "Turkey Herder Speakerman", r = "Mythic", v = 50000, sv = 400000 },
	["SantaTVMan"] = { n = "Santa TV Man", r = "Mythic", v = 45000, sv = 40000000 },
	["CreatorPencilman"] = { n = "Creator Pencilman", r = "Mythic", v = 35000, sv = 8000 },
	["TitanMotherboard"] = { n = "Titan Motherboard", r = "Mythic", v = 30000, sv = 4000 },
	["SwatToilet"] = { n = "Swat Toilet", r = "Mythic", v = 27500, sv = 3500000 },
	["CarrotFarmerBunnyman"] = { n = "Carrot Farmer Bunnyman", r = "Mythic", v = 25000, sv = 175000 },
	["AssassinDrillman"] = { n = "Assassin Drillman", r = "Mythic", v = 15000, sv = 75000 },
	["ClockClockman"] = { n = "Clock Clockman", r = "Mythic", v = 15000, sv = 100000 },
	["KneeSurgeryClockman"] = { n = "Knee Surgery Clockman", r = "Mythic", v = 15000, sv = 125000 },
	["MageCameraman"] = { n = "Mage Cameraman", r = "Mythic", v = 15000, sv = 3500 },
	["CameraCornucopia"] = { n = "Camera Cornucopia", r = "Mythic", v = 12500, sv = 112500 },
	["TorchTVMan"] = { n = "Torch TV Man", r = "Mythic", v = 12000, sv = 2000000 },
	["BarbarianLargeTVMan"] = { n = "Barbarian Large TV Man", r = "Mythic", v = 10000, sv = 37500 },
	["FrozenSpeakerman"] = { n = "Frozen Speakerman", r = "Mythic", v = 10000, sv = 100000 },
	["RamenChefTVMan"] = { n = "Ramen Chef TV Man", r = "Mythic", v = 10000, sv = 1600 },
	["SinisterTitanTVMan"] = { n = "Sinister Titan TV Man", r = "Mythic", v = 10000, sv = 0 },
	["TitanSandMan"] = { n = "Titan Sand Man", r = "Mythic", v = 10000, sv = 0 },
	["BaldToilet"] = { n = "Bald Toilet", r = "Mythic", v = 8000, sv = 9500 },
	["CheeseDrillman"] = { n = "Cheese Drillman", r = "Mythic", v = 8000, sv = 2000 },
	["MilitaryMutantToiletGirl"] = { n = "Military Mutant Toilet Girl", r = "Mythic", v = 7500, sv = 87500 },
	["TitanHeartMan"] = { n = "Titan Heart Man", r = "Mythic", v = 7500, sv = 100000 },
	["HeartbrokenTVMan"] = { n = "Heartbroken TV Man", r = "Mythic", v = 7000, sv = 1000 },
	["BladestormBrute"] = { n = "Bladestorm Brute", r = "Mythic", v = 5000, sv = 150000 },
	["CloneTitanSpeakerman"] = { n = "Clone Titan Speakerman", r = "Mythic", v = 5000, sv = 500000 },
	["TitanSnowman"] = { n = "Titan Snowman", r = "Mythic", v = 5000, sv = 50000 },
	["TitanCinemaman"] = { n = "Titan Cinemaman", r = "Mythic", v = 3000, sv = 225000 },
	["ArachnidMilitantToilet"] = { n = "Arachnid Militant Toilet", r = "Mythic", v = 2500, sv = 75000 },
	["BuffMutantToilet"] = { n = "Buff Mutant Toilet", r = "Mythic", v = 2500, sv = 75000 },
	["FutureLargeClockman"] = { n = "Future Large Clockman", r = "Mythic", v = 2500, sv = 2500000 },
	["GuardianClockman"] = { n = "Guardian Clockman", r = "Mythic", v = 2500, sv = 0 },
	["KnifeUpgradedTitanSpeakerman"] = { n = "Knife Upgraded Titan Speakerman", r = "Mythic", v = 2500, sv = 87500 },
	["LargeLaserCameraman"] = { n = "Large Laser Cameraman", r = "Mythic", v = 2500, sv = 87500 },
	["ShadowTVMan"] = { n = "Shadow TV Man", r = "Mythic", v = 2500, sv = 75000 },
	["SniperCameraman"] = { n = "Sniper Cameraman", r = "Mythic", v = 2500, sv = 75000 },
	["SwordClockman"] = { n = "Sword Clockman", r = "Mythic", v = 2500, sv = 100000 },
	["TitanBunnyCameraman"] = { n = "Titan Bunny Cameraman", r = "Mythic", v = 2500, sv = 0 },
	["UpgradedCamerawoman"] = { n = "Upgraded Camerawoman", r = "Mythic", v = 2500, sv = 75000 },
	["UpgradedTitanCameraman"] = { n = "Upgraded Titan Cameraman", r = "Mythic", v = 2500, sv = 125000 },
	["ArmoredDrillman"] = { n = "Armored Drillman", r = "Mythic", v = 2000, sv = 80000 },
	["LaserPlungerwoman"] = { n = "Laser Plungerwoman", r = "Mythic", v = 2000, sv = 10000 },
	["SmoothToilet"] = { n = "Smooth Toilet", r = "Mythic", v = 2000, sv = 75000 },
	["UpgradedTitanSpeakerman"] = { n = "Upgraded Titan Speakerman", r = "Mythic", v = 2000, sv = 112500 },
	["AstroGunCameraman"] = { n = "Astro Gun Cameraman", r = "Mythic", v = 1750, sv = 75000 },
	["GlitchCameraman"] = { n = "Glitch Cameraman", r = "Mythic", v = 1750, sv = 0 },
	["KatanaSpeakerwoman"] = { n = "Katana Speakerwoman", r = "Mythic", v = 1750, sv = 75000 },
	["MaceCamerawoman"] = { n = "Mace Camerawoman", r = "Mythic", v = 1750, sv = 75000 },
	["RedLaserCameraman"] = { n = "Red Laser Cameraman", r = "Mythic", v = 1750, sv = 75000 },
	["UpgradedMechCameraman"] = { n = "Upgraded Mech Cameraman", r = "Mythic", v = 1750, sv = 75000 },
	["MutantToiletUnit"] = { n = "Mutant Toilet", r = "Mythic", v = 1250, sv = 75000 },
	["EggLauncherCameraman"] = { n = "Egg Launcher Cameraman", r = "Mythic", v = 1000, sv = 3000000 },
	["ShotgunCameraman"] = { n = "Shotgun Cameraman", r = "Mythic", v = 1000, sv = 62500 },
	["StarfallTVMan"] = { n = "Starfall TV Man", r = "Mythic", v = 1000, sv = 37500 },
	["StriderToiletUnit"] = { n = "Strider Toilet", r = "Mythic", v = 1000, sv = 17500 },
	["Terrance"] = { n = "Terrance", r = "Mythic", v = 1000, sv = 12500 },
	["FuturisticJuggernaut"] = { n = "Futuristic Juggernaut", r = "Mythic", v = 500, sv = 1500 },
	["Z1MPCameraman"] = { n = "Z1MP Cameraman", r = "Mythic", v = 400, sv = 7600 },
	["HeadlessCamerawoman"] = { n = "Headless Camerawoman", r = "Mythic", v = 300, sv = 5400 },
	["AmericanSpeakerman"] = { n = "American Speakerman", r = "Mythic", v = 150, sv = 25000 },
	["MafiaMutant"] = { n = "Mafia Mutant", r = "Mythic", v = 100, sv = 2000 },
	["BubbleBlasterTVMan"] = { n = "Bubble Blaster TV Man", r = "Mythic", v = 10, sv = 800 },
	["PlumberCameraman"] = { n = "Plumber Cameraman", r = "Mythic", v = 5, sv = 1000 },
	["CameraDropship"] = { n = "Camera Dropship", r = "Mythic", v = 0, sv = 0 },
	["CoalCameraman"] = { n = "Coal Cameraman", r = "Mythic", v = 0, sv = 0 },
	["ElectricTVMan"] = { n = "Electric TV Man", r = "Mythic", v = 0, sv = 0 },
	["FrostedClockGearling"] = { n = "Frosted Clock Gearling", r = "Mythic", v = 0, sv = 0 },
	["GlitchedTVMan"] = { n = "Glitched TV Man", r = "Mythic", v = 0, sv = 0 },
	["HazmatOperator"] = { n = "Hazmat Operator", r = "Mythic", v = 0, sv = 0 },
	["HeadlessTVMan"] = { n = "Headless TV Man", r = "Mythic", v = 0, sv = 0 },
	["IrradiatedCameraman"] = { n = "Irradiated Cameraman", r = "Mythic", v = 0, sv = 0 },
	["MobBossToilet"] = { n = "Mob Boss Toilet", r = "Mythic", v = 0, sv = 0 },
	["ProcessorCameraman"] = { n = "Processor Cameraman", r = "Mythic", v = 0, sv = 0 },
	["ShellSpeakerman"] = { n = "Shell Speakerman", r = "Mythic", v = 0, sv = 0 },
	["SnowboardCameraman"] = { n = "Snowboard Cameraman", r = "Mythic", v = 0, sv = 0 },
	["TimewornClockWatcher"] = { n = "Timeworn Clock Watcher", r = "Mythic", v = 0, sv = 0 },
	["TitanRainbowClockman"] = { n = "Titan Rainbow Clockman", r = "Mythic", v = 0, sv = 0 },
	["SandIsles_Sandcastle"] = { n = "Titan Sand Man's Hideout", r = "Mythic", v = 0, sv = 0 },
	["TracksuitCameraman"] = { n = "Tracksuit Cameraman", r = "Mythic", v = 0, sv = 0 },
	["ChristmasTreeMan"] = { n = "Tree Large Cameraman", r = "Mythic", v = 0, sv = 0 },
	["TVHenchman"] = { n = "TV Henchman", r = "Mythic", v = 0, sv = 0 },
	["WinterSniperCameraman"] = { n = "Winter Sniper Cameraman", r = "Mythic", v = 0, sv = 0 },
	["WreathCamerawoman"] = { n = "Wreath Camerawoman", r = "Mythic", v = 0, sv = 0 },
	["ZombieToilet"] = { n = "Zombie Toilet", r = "Mythic", v = 0, sv = 0 },
	["SpeakerVan"] = { n = "Speaker Van", r = "Legendary", v = 250, sv = 0 },
	["LifeguardSpeakerman"] = { n = "Lifeguard Speakerman", r = "Legendary", v = 250, sv = 0 },
	["SinisterCameraman"] = { n = "Sinister Cameraman", r = "Legendary", v = 62500, sv = 0 },
	["RobotCameraman"] = { n = "Robot Cameraman", r = "Legendary", v = 35000, sv = 4500000 },
	["LuckyCameraman"] = { n = "Lucky Cameraman", r = "Legendary", v = 20000, sv = 400000 },
	["CupidCamerawoman"] = { n = "Cupid Camerawoman", r = "Legendary", v = 15000, sv = 80000000 },
	["DrillHelicopter"] = { n = "Drill Helicopter", r = "Legendary", v = 15000, sv = 450000 },
	["HunterCameraman"] = { n = "Hunter Cameraman", r = "Legendary", v = 15000, sv = 0 },
	["PencilHelicopter"] = { n = "Pencil Helicopter", r = "Legendary", v = 15000, sv = 0 },
	["ScarecrowCameraman"] = { n = "Scarecrow Cameraman", r = "Legendary", v = 12500, sv = 5000 },
	["CoconutCameraman"] = { n = "Coconut Cameraman", r = "Legendary", v = 10000, sv = 100000 },
	["EvilTvMan"] = { n = "Evil TV Man", r = "Legendary", v = 10000, sv = 37500 },
	["FrostDJSpeakerman"] = { n = "Frost DJ Speakerman", r = "Legendary", v = 10000, sv = 0 },
	["InfluencerCameraman"] = { n = "Influencer Cameraman", r = "Legendary", v = 10000, sv = 75000 },
	["LeprechaunCameraman"] = { n = "Leprechaun Cameraman", r = "Legendary", v = 10000, sv = 0 },
	["MewingTVMan"] = { n = "Mewing TV Man", r = "Legendary", v = 10000, sv = 9223372036854776000 },
	["SurferTVMan"] = { n = "Surfer TV Man", r = "Legendary", v = 10000, sv = 0 },
	["TurkeyClockman"] = { n = "Turkey Clockman", r = "Legendary", v = 10000, sv = 3000 },
	["ClockSpider"] = { n = "Clock Spider", r = "Legendary", v = 9000, sv = 0 },
	["SkeletonCameraman"] = { n = "Skeleton Cameraman", r = "Legendary", v = 9000, sv = 3000 },
	["SandWizardCameraman"] = { n = "Sand Wizard Cameraman", r = "Legendary", v = 8000, sv = 0 },
	["LargeTurkeySpeakerman"] = { n = "Large Turkey Speakerman", r = "Legendary", v = 7500, sv = 0 },
	["DarkDrillman"] = { n = "Dark Drillman", r = "Legendary", v = 7000, sv = 5000 },
	["SeagullCameraman"] = { n = "Seagull Cameraman", r = "Legendary", v = 6000, sv = 100000 },
	["AlarmClockman"] = { n = "Alarm Clockman", r = "Legendary", v = 5000, sv = 225000 },
	["LargeBunnyman"] = { n = "Large Bunnyman", r = "Legendary", v = 5000, sv = 100000 },
	["MysticalCamerawoman"] = { n = "Mystical Camerawoman", r = "Legendary", v = 4000, sv = 1000 },
	["ElfCamerawoman"] = { n = "Elf Camerawoman", r = "Legendary", v = 1500, sv = 200000 },
	["ToyClockman"] = { n = "Toy Clockman", r = "Legendary", v = 1500, sv = 3000 },
	["TitanTVMan"] = { n = "Titan TV Man", r = "Legendary", v = 1200, sv = 2000 },
	["ClassicCameraman"] = { n = "Classic Cameraman", r = "Legendary", v = 1000, sv = 0 },
	["CorporalDrillman"] = { n = "Corporal Drillman", r = "Legendary", v = 1000, sv = 3000 },
	["DJToilet"] = { n = "DJ Toilet", r = "Legendary", v = 1000, sv = 1000 },
	["PresentSpeakerman"] = { n = "Present Speakerman", r = "Legendary", v = 1000, sv = 3000 },
	["TitanSpeakerman"] = { n = "Titan Speakerman", r = "Legendary", v = 1000, sv = 2000 },
	["FutureCameraman"] = { n = "Future Cameraman", r = "Legendary", v = 500, sv = 5000 },
	["RocketLauncherToiletUnit"] = { n = "Rocket Launcher Toilet", r = "Legendary", v = 500, sv = 20 },
	["FestiveSpeakerman"] = { n = "Festive Speakerman", r = "Legendary", v = 375, sv = 2000 },
	["SandshieldSoldier"] = { n = "Sandshield Soldier", r = "Legendary", v = 300, sv = 5000 },
	["AirplaneToiletUnit"] = { n = "Airplane Toilet", r = "Legendary", v = 200, sv = 5000 },
	["CameramanCar"] = { n = "Cameraman Car", r = "Legendary", v = 200, sv = 500 },
	["UpgradedMafiaToilet"] = { n = "Upgraded Mafia Toilet", r = "Legendary", v = 200, sv = 500 },
	["DualBatSpeakerman"] = { n = "Dual Bat Speakerman", r = "Legendary", v = 150, sv = 2000 },
	["MechCameraman"] = { n = "Mech Cameraman", r = "Legendary", v = 120, sv = 2000 },
	["SpeakerLargeTVMan"] = { n = "Speaker Large TV Man", r = "Legendary", v = 120, sv = 2000 },
	["SpearSpeakerman"] = { n = "Spear Speakerman", r = "Legendary", v = 120, sv = 2000 },
	["DancingSpeakerwoman"] = { n = "Dancing Speakerwoman", r = "Legendary", v = 100, sv = 2000 },
	["DarkSpeakerman"] = { n = "Dark Speakerman", r = "Legendary", v = 100, sv = 2000 },
	["JetpackSpeakerman"] = { n = "Jetpack Speakerman", r = "Legendary", v = 100, sv = 2000 },
	["LaserCameramanCar"] = { n = "Laser Cameraman Car", r = "Legendary", v = 100, sv = 2000 },
	["LaserGunCameraman"] = { n = "Laser Gun Cameraman", r = "Legendary", v = 100, sv = 2000 },
	["MinigunCamerawoman"] = { n = "Minigun Camerawoman", r = "Legendary", v = 100, sv = 2000 },
	["SecretAgent"] = { n = "Secret Agent", r = "Legendary", v = 100, sv = 2000 },
	["StopwatchCameraman"] = { n = "Stopwatch Cameraman", r = "Legendary", v = 100, sv = 100 },
	["TeddyBearSpeakerman"] = { n = "Teddy Bear Speakerman", r = "Legendary", v = 100, sv = 3000 },
	["NinjaCameraman"] = { n = "Ninja Cameraman", r = "Legendary", v = 80, sv = 2000 },
	["CarrotCameraman"] = { n = "Carrot Cameraman", r = "Legendary", v = 50, sv = 200 },
	["ChariotCameraman"] = { n = "Chariot Cameraman", r = "Legendary", v = 50, sv = 200 },
	["UpgradedToiletScientist"] = { n = "Upgraded Toilet Scientist", r = "Legendary", v = 20, sv = 5000 },
	["DualBladeBunnyman"] = { n = "Dual Blade Bunnyman", r = "Legendary", v = 10, sv = 0 },
	["HourglassSpeakerman"] = { n = "Hourglass Speakerman", r = "Legendary", v = 1, sv = 30 },
	["TranslatorCameraman"] = { n = "Translator Cameraman", r = "Legendary", v = 1, sv = 100 },
	["BurgalarTVMan"] = { n = "Burgalar TV Man", r = "Legendary", v = 0, sv = 0 },
	["BuzzsawSkibidiMutant"] = { n = "Buzzsaw Skibidi Mutant", r = "Legendary", v = 0, sv = 0 },
	["CameraHenchman"] = { n = "Camera Henchman", r = "Legendary", v = 0, sv = 0 },
	["ChristmasLightsSpeakerman"] = { n = "Christmas Lights Speakerman", r = "Legendary", v = 0, sv = 0 },
	["DarkTVMan"] = { n = "Dark TV Man", r = "Legendary", v = 0, sv = 0 },
	["Henry"] = { n = "Henry", r = "Legendary", v = 0, sv = 0 },
	["PotOGoldCameraman"] = { n = "Pot O' Gold Cameraman", r = "Legendary", v = 0, sv = 0 },
	["QTX6700Speakerman"] = { n = "QTX 6700 Speakerman", r = "Legendary", v = 0, sv = 0 },
	["SamuraiTVMan"] = { n = "Samurai TV Man", r = "Legendary", v = 0, sv = 0 },
	["SpeakerShip"] = { n = "Speaker Ship", r = "Legendary", v = 0, sv = 0 },
	["SpeedySpeakerman"] = { n = "Speedy Speakerman", r = "Legendary", v = 0, sv = 0 },
	["StockingSpeakerman"] = { n = "Stocking Speakerman", r = "Legendary", v = 0, sv = 0 },
	["DetectiveCameraman"] = { n = "Detective Cameraman", r = "Epic", v = 15000, sv = 500000 },
	["PumpkinFarmer"] = { n = "Pumpkin Farmer", r = "Epic", v = 10000, sv = 0 },
	["PilgrimCameraman"] = { n = "Pilgrim Cameraman", r = "Epic", v = 7500, sv = 45000 },
	["PencilMech"] = { n = "Pencil Mech", r = "Epic", v = 7000, sv = 200000 },
	["TurkeyCameraman"] = { n = "Turkey Cameraman", r = "Epic", v = 5000, sv = 0 },
	["VolleyballSpeakerman"] = { n = "Volleyball Speakerman", r = "Epic", v = 4500, sv = 0 },
	["BombClockman"] = { n = "Bomb Clockman", r = "Epic", v = 2000, sv = 30000 },
	["HotCocoaSpeakerwoman"] = { n = "Hot Cocoa Speakerwoman", r = "Epic", v = 1250, sv = 12500 },
	["EasterSpeakerman"] = { n = "Easter Speakerman", r = "Epic", v = 1000, sv = 87500 },
	["MicrowaveMan"] = { n = "Microwave Man", r = "Epic", v = 1000, sv = 0 },
	["ComputerSpeakerman"] = { n = "Computer Speakerman", r = "Epic", v = 500, sv = 50000 },
	["IceCreamSpeakerman"] = { n = "Ice Cream Speakerman", r = "Epic", v = 500, sv = 30000 },
	["AlphaSpeakerman"] = { n = "Alpha Speakerman", r = "Epic", v = 300, sv = 100 },
	["BeachCameraman"] = { n = "Beach Cameraman", r = "Epic", v = 300, sv = 0 },
	["ReindeerSpeakerman"] = { n = "Reindeer Speakerman", r = "Epic", v = 300, sv = 150000 },
	["HeadlessSpeakerman"] = { n = "Headless Speakerman", r = "Epic", v = 250, sv = 1000 },
	["MagicianSpeakerman"] = { n = "Magician Speakerman", r = "Epic", v = 120, sv = 1000 },
	["CameraHelicopter"] = { n = "Camera Helicopter", r = "Epic", v = 100, sv = 100 },
	["FlamethrowerToiletUnit"] = { n = "Flamethrower Toilet", r = "Epic", v = 100, sv = 25 },
	["BatSpeakerman"] = { n = "Bat Speakerman", r = "Epic", v = 70, sv = 50 },
	["TurkeyDrillman"] = { n = "Turkey Drillman", r = "Epic", v = 70, sv = 10000 },
	["MedicCameraman"] = { n = "Medic Cameraman", r = "Epic", v = 60, sv = 50 },
	["CameraAttackHelicopter"] = { n = "Camera Attack Helicopter", r = "Epic", v = 50, sv = 50 },
	["CandyCaneCameraman"] = { n = "Candy Cane Cameraman", r = "Epic", v = 50, sv = 5000 },
	["ChocolateCameraman"] = { n = "Chocolate Cameraman", r = "Epic", v = 50, sv = 25000 },
	["PineappleSpeakerman"] = { n = "Pineapple Speakerman", r = "Epic", v = 50, sv = 55000 },
	["CatToilet"] = { n = "Cat Toilet", r = "Epic", v = 30, sv = 20 },
	["CuckooClockman"] = { n = "Cuckoo Clockman", r = "Epic", v = 30, sv = 75000 },
	["LargeDrillman"] = { n = "Large Drillman", r = "Epic", v = 20, sv = 500 },
	["LayeredDrillman"] = { n = "Layered Drillman", r = "Epic", v = 20, sv = 25000 },
	["LargeCameraman"] = { n = "Large Cameraman", r = "Epic", v = 10, sv = 50 },
	["LargeTVMan"] = { n = "Large TV Man", r = "Epic", v = 5, sv = 50 },
	["OrbitalCamera"] = { n = "Orbital Camera", r = "Epic", v = 3, sv = 10 },
	["RocketCameraman"] = { n = "Rocket Cameraman", r = "Epic", v = 3, sv = 50 },
	["CalendarSpeakerman"] = { n = "Calendar Speakerman", r = "Epic", v = 1, sv = 10 },
	["GladiatorSpeakerman"] = { n = "Gladiator Speakerman", r = "Epic", v = 1, sv = 500 },
	["DarkCamerawoman"] = { n = "Surveillance Camerawoman", r = "Epic", v = 1, sv = 50 },
	["BunnyRiderSpeakerman"] = { n = "Bunny Rider Speakerman", r = "Epic", v = 0, sv = 0 },
	["ChaoticCameraman"] = { n = "Chaotic Cameraman", r = "Epic", v = 0, sv = 0 },
	["EscortTVMan"] = { n = "Escort TV Man", r = "Epic", v = 0, sv = 0 },
	["John"] = { n = "John", r = "Epic", v = 0, sv = 0 },
	["JollyCameraman"] = { n = "Jolly Cameraman", r = "Epic", v = 0, sv = 0 },
	["RobberCameraman"] = { n = "Robber Cameraman", r = "Epic", v = 0, sv = 0 },
	["ShamrockShieldSpeakerman"] = { n = "Shamrock Shield Speakerman", r = "Epic", v = 0, sv = 0 },
	["SpeakerHenchman"] = { n = "Speaker Henchman", r = "Epic", v = 0, sv = 0 },
	["SushiSpeakerman"] = { n = "Sushi Speakerman", r = "Epic", v = 0, sv = 0 },
	["SpeakerwomansRoseFarm"] = { n = "Speakerwoman's Rose Farm", r = "Rare", v = 5000, sv = 1000000 },
	["MonsterSpeakerman"] = { n = "Monster Speakerman", r = "Rare", v = 2000, sv = 1750000 },
	["TurkeySpeakerman"] = { n = "Turkey Speakerman", r = "Rare", v = 2000, sv = 1000000 },
	["CandyLauncherSpeakerman"] = { n = "Candy Launcher Speakerman", r = "Rare", v = 1000, sv = 400000 },
	["FireworkCameraman"] = { n = "Firework Cameraman", r = "Rare", v = 500, sv = 100000 },
	["PendulumClockman"] = { n = "Pendulum Clockman", r = "Rare", v = 500, sv = 62500 },
	["ScarfTVMan"] = { n = "Scarf TV Man", r = "Rare", v = 500, sv = 1000 },
	["OhioCameraman"] = { n = "Ohio Cameraman", r = "Rare", v = 67, sv = 0 },
	["SpeakerHelicopter"] = { n = "Speaker Helicopter", r = "Rare", v = 50, sv = 10 },
	["DarkBlueSuitCameraman"] = { n = "Dark Blue Suit Cameraman", r = "Rare", v = 43, sv = 600 },
	["GunPencilman"] = { n = "Gun Pencilman", r = "Rare", v = 5, sv = 25000 },
	["ScientistToiletUnit"] = { n = "Scientist Toilet", r = "Rare", v = 5, sv = 10 },
	["TurkeyTVMan"] = { n = "Turkey TV Man", r = "Rare", v = 5, sv = 10000 },
	["UpgradedRefinedDrillman"] = { n = "Upgraded Refined Drillman", r = "Rare", v = 5, sv = 25000 },
	["MafiaToiletUnit"] = { n = "Mafia Toilet", r = "Rare", v = 3, sv = 5000 },
	["BrownSuitCameraman"] = { n = "Brown Suit Cameraman", r = "Rare", v = 1, sv = 10 },
	["LargeSpeakerman"] = { n = "Large Speakerman", r = "Rare", v = 1, sv = 10 },
	["SunglassesSpeakerman"] = { n = "Sunglasses Speakerman", r = "Rare", v = 1, sv = 0 },
	["ThumbUpSpeakerMan"] = { n = "Thumbs Up Speaker Man", r = "Rare", v = 1, sv = 10 },
	["TVMan"] = { n = "TV Man", r = "Rare", v = 1, sv = 0 },
	["PieSpeakerman"] = { n = "Pie Speakerman", r = "Rare", v = 0, sv = 0 },
	["UnstableSpeakerman"] = { n = "Unstable Speakerman", r = "Rare", v = 0, sv = 0 },
	["SneakySpeakerman"] = { n = "Sneaky Speakerman", r = "Uncommon", v = 5000, sv = 0 },
	["ScarySpeakerman"] = { n = "Scary Speakerman", r = "Uncommon", v = 1000, sv = 1500000 },
	["SparklerCameraman"] = { n = "Sparkler Cameraman", r = "Uncommon", v = 1000, sv = 50000 },
	["TrickorTreatCameraman"] = { n = "Trick or Treat Cameraman", r = "Uncommon", v = 1000, sv = 40000 },
	["LuckySpeakerman"] = { n = "Lucky Speakerman", r = "Uncommon", v = 500, sv = 100000 },
	["LargeHeartSpeakerman"] = { n = "Large Heart Speakerman", r = "Uncommon", v = 200, sv = 125000 },
	["CamoToiletUnit"] = { n = "Camo Toilet", r = "Uncommon", v = 3, sv = 0 },
	["RefinedDrillman"] = { n = "Refined Drillman", r = "Uncommon", v = 3, sv = 20000 },
	["Cameraman"] = { n = "Cameraman", r = "Uncommon", v = 1, sv = 15 },
	["CarSpeakerman"] = { n = "Car Speakerman", r = "Uncommon", v = 1, sv = 15 },
	["Pencilman"] = { n = "Pencilman", r = "Uncommon", v = 1, sv = 20000 },
	["Speakerman"] = { n = "Speakerman", r = "Basic", v = 25, sv = 0 },
	["Drillman"] = { n = "Drillman", r = "Basic", v = 50, sv = 0 },
	["EvilSpeakerman"] = { n = "Evil Speakerman", r = "Basic", v = 20, sv = 10000 },
	["ToiletUnit"] = { n = "Toilet", r = "Basic", v = 5, sv = 25000 },
	["Camerawoman"] = { n = "Camerawoman", r = "Basic", v = 1, sv = 15 },
}

local PRICES_BY_LOWER_NAME: { [string]: { id: string, info: { n: string, r: string, v: number, sv: number } } } = {}
for id, info in pairs(PRICES) do
	PRICES_BY_LOWER_NAME[info.n:lower()] = { id = id, info = info }
end

local function roundNaturalPrice(rawPrice: number, minPrice: number?): number
	local minP = tonumber(minPrice) or tonumber(CONFIG.MinPrice) or 10
	local target = math.floor(tonumber(rawPrice) or minP)
	if target >= 1000000 then
		target = math.floor(target / 10000) * 10000
	elseif target >= 100000 then
		target = math.floor(target / 1000) * 1000
	elseif target >= 1000 then
		target = math.floor(target / 50) * 50
	end
	return math.max(minP, target)
end

local function formatComma(n: number): string
	local v = math.floor(tonumber(n) or 0)
	local s = tostring(math.abs(v))
	while true do
		local nextS, k = s:gsub("^(%d+)(%d%d%d)", "%1,%2")
		s = nextS
		if k == 0 then break end
	end
	return (v < 0 and "-" or "") .. s
end

local function formatCompact(n: number): string
	local v = tonumber(n) or 0
	local a = math.abs(v)
	local p = v < 0 and "-" or ""
	if a >= 1e9 then return string.format("%s%.2fB", p, a / 1e9):gsub("%.00B$", "B") end
	if a >= 1e6 then return string.format("%s%.2fM", p, a / 1e6):gsub("%.00M$", "M") end
	if a >= 1e3 then return string.format("%s%.1fK", p, a / 1e3):gsub("%.0K$", "K") end
	return tostring(math.floor(v))
end

local S = {
	ready = false,
	running = false,
	manualRun = false,
	atBooth = false,
	boothTriggeredThisVisit = false,
	network = nil :: any,
	inventory = nil :: any,
	replica = nil :: any,
	framework = nil :: any,
	patchOk = false,
	origFire = nil :: any,
	origInvoke = nil :: any,
	hopping = false,
	continuousHop = false,
	hopAttempt = 0,
	teleportQueued = false,
	failedJobUntil = {} :: { [string]: number },
	failedJobIds = {} :: { [string]: boolean },
	uiStatus = "Idle",
	startGems = nil :: number?,
	currentGems = 0,
	sessionEarned = 0,
	startCoins = nil :: number?,
	currentCoins = 0,
	coinsEarned = 0,
	trashSoldCount = 0,
	unsellableTrashUids = {} :: { [any]: boolean },
	listedCount = 0,
	listedMaxSlots = 10,
	listedValueSum = 0,
	lastTrashCount = 0,
	lastSellCount = 0,
	cachedMpGui = nil :: ScreenGui?,
	cachedMpRoot = nil :: GuiObject?,
	cachedBigNotif = nil :: GuiObject?,
	cachedBigNotifAt = 0,
	cachedSlotLabel = nil :: TextLabel?,
	skipCardRefs = {} :: { [Instance]: string },
	cardKnownName = {} :: { [Instance]: string },
	uidInfoByUid = {} :: { [any]: { itemId: string, name: string, shiny: boolean, duped: boolean } },
	lastCardsSnapshot = {} :: { [string]: { count: number, usedIdx: number } },
	liveVvxByNorm = {} :: { [string]: { name: string, category: string, v: number, dv: number, sv: number, dsv: number, demand: number?, shinyDemand: number? } },
	vvxCount = 0,
	vvxDupedCount = 0,
	vvxSource = "local",
	vvxLoading = false,
	lastVvxSyncAt = 0,
	lastBaitFetchAttemptAt = 0,
	lastSiteFetchNoServerAt = 0,
	busyListing = false,
	unlistingAll = false,
	relistingAll = false,
	unlistProgress = "",
	serverLowestCache = {} :: { [string]: { price: number, updatedAt: number, competitorAtOwn: boolean? } },
	recentOwnSubmitted = {} :: { [string]: { price: number, at: number } },
	lastServerScanAt = 0,
	lastStatsRefreshAt = 0,
	lastRepriceCheckAt = 0,
	listingMeta = {} :: { [any]: { uid: any, itemType: string, itemId: string, name: string, shiny: boolean, duped: boolean, curPrice: number, startPrice: number, listedAt: number, drops: number, order: number } },
	repriceHistory = {} :: { [any]: { startPrice: number, drops: number } },
	priceOverrideByUid = {} :: { [any]: { price: number, expiresAt: number, exact: boolean? } },
	repricingBusy = false,
	nextReprice5mAt = 0,
	reprice5mRunning = false,
	lastFullGuiScanAt = 0,
	antiAfkCount = 0,
	lastAntiAfkAt = 0,
	curListings = 0,
	topListings = 0,
	lastSrvPollAt = 0,
	serverRichBuyers = 0,
	serverWhales = 0,
	serverTotalGems = 0,
	serverScannedCount = 0,
	serverRichList = {} :: { { name: string, disp: string, gems: number } },
	lastRichScanAt = 0,
	lastStatus = "Ready",
}

local updateUI: ((skipStatsRefresh: boolean?) -> ())? = nil
local function logMsg(msg: string)
	local clean = tostring(msg or ""):gsub("^%[[^%]]+%]%s*", "")
	if clean ~= "" then
		S.lastStatus = clean
	end
	if updateUI then pcall(updateUI, true) end
end

local function saveLearnedSpec()
	if type(writefile) ~= "function" then return end
	pcall(function()
		local data = HttpService:JSONEncode({
			multiplier = CONFIG.PriceMultiplier,
			undercutMode = CONFIG.UndercutMode,
			undercutFlat = CONFIG.UndercutFlat,
			priceMode = CONFIG.PriceMode,
			minPrice = CONFIG.MinPrice,
			mode = CONFIG.Mode,
			sellTrash = CONFIG.SellTrashForCoins,
			trashIlliquidEnabled = CONFIG.TrashIlliquidEnabled,
			trashIlliquidMax = CONFIG.TrashIlliquidMaxDemand,
			autoAtBooth = CONFIG.AutoTriggerAtBooth,
			autoHop = CONFIG.AutoHopEnabled,
			antiAfk = CONFIG.AntiAfkEnabled,
			autoReprice5m = CONFIG.AutoReprice5mEnabled,
			repriceUndercut = CONFIG.AutoRepriceUndercut,
		})
		writefile(CONFIG.SaveFile, data)
	end)
end

local function loadSavedConfig()
	if type(readfile) ~= "function" or type(isfile) ~= "function" then return end
	pcall(function()
		if not isfile(CONFIG.SaveFile) then return end
		local raw = readfile(CONFIG.SaveFile)
		local dec = HttpService:JSONDecode(raw)
		if type(dec) == "table" then
			if tonumber(dec.multiplier) then CONFIG.PriceMultiplier = math.clamp(tonumber(dec.multiplier) :: number, 0.5, 1.2) end
			if dec.undercutMode == "flat_500" or dec.undercutMode == "pct" then CONFIG.UndercutMode = dec.undercutMode end
			if tonumber(dec.undercutFlat) then CONFIG.UndercutFlat = math.clamp(tonumber(dec.undercutFlat) :: number, 10, 50000) end
			if dec.priceMode == "beat_lowest" or dec.priceMode == "market" then CONFIG.PriceMode = dec.priceMode end
			if tonumber(dec.minPrice) then CONFIG.MinPrice = math.max(1, math.floor(tonumber(dec.minPrice) :: number)) end
			if dec.mode == "booth" or dec.mode == "auction" then CONFIG.Mode = dec.mode end
			if type(dec.sellTrash) == "boolean" then CONFIG.SellTrashForCoins = dec.sellTrash end
			if type(dec.trashIlliquidEnabled) == "boolean" then CONFIG.TrashIlliquidEnabled = dec.trashIlliquidEnabled end
			if tonumber(dec.trashIlliquidMax) then CONFIG.TrashIlliquidMaxDemand = math.clamp(tonumber(dec.trashIlliquidMax) :: number, 0, 3) end
			if type(dec.autoAtBooth) == "boolean" then CONFIG.AutoTriggerAtBooth = dec.autoAtBooth end
			if type(dec.autoHop) == "boolean" then CONFIG.AutoHopEnabled = dec.autoHop end
			if type(dec.antiAfk) == "boolean" then CONFIG.AntiAfkEnabled = dec.antiAfk end
			if type(dec.autoReprice5m) == "boolean" then CONFIG.AutoReprice5mEnabled = dec.autoReprice5m end
			if tonumber(dec.repriceUndercut) then CONFIG.AutoRepriceUndercut = math.clamp(tonumber(dec.repriceUndercut) :: number, 10, 50000) end
		end
	end)
end

-- Anti-kick IsVaild upvalue guard matching MultiboxFramework.Network
local function patchNetworkIsValid(network: any): (boolean, string)
	local dbg = type(debug) == "table" and debug or nil
	local fnSet = (type(setupvalue) == "function" and setupvalue) or (dbg and dbg.setupvalue)
	local fnGet = (type(getupvalue) == "function" and getupvalue) or (dbg and dbg.getupvalue)
	local fnGetAll = (type(getupvalues) == "function" and getupvalues) or (dbg and dbg.getupvalues)
	local fnConsts = (type(getconstants) == "function" and getconstants) or (dbg and dbg.getconstants)
	if not fnSet or not fnConsts then
		return false, "missing debug upvalue/constant APIs"
	end

	local passFn = (type(ENV) == "table" and type(ENV.TTD_ISVALID_PASS) == "function" and ENV.TTD_ISVALID_PASS)
		or function() return true end
	if type(ENV) == "table" then ENV.TTD_ISVALID_PASS = passFn end

	local function isIsValid(fn: any): boolean
		if type(fn) ~= "function" then return false end
		local okc, cs = pcall(fnConsts, fn)
		if not okc or type(cs) ~= "table" then return false end
		local set = {}
		for _, c in pairs(cs) do
			if type(c) == "string" then set[c] = true end
		end
		return set["IsServer"] == true and set["settings"] == true and set["pcall"] == true
	end

	local function patchFn(fn: any, label: string): (boolean, string)
		if type(fn) ~= "function" then return false, label .. " missing" end
		local idx = 1
		if fnGetAll then
			local okU, ups = pcall(fnGetAll, fn)
			if okU and type(ups) == "table" then
				for i, u in pairs(ups) do
					if type(i) == "number" and (u == passFn or isIsValid(u)) then
						idx = i
						break
					end
				end
			end
		elseif fnGet then
			for i = 1, 20 do
				local ok, u = pcall(fnGet, fn, i)
				if not ok then break end
				if u == passFn or isIsValid(u) then idx = i break end
			end
		end
		local okS, errS = pcall(fnSet, fn, idx, passFn)
		if not okS then return false, label .. ": " .. tostring(errS) end
		return true, label .. ":ok"
	end

	local ok1, d1 = patchFn(network.Fire, "Fire")
	local ok2, d2 = patchFn(network.InvokeWithOptions, "Invoke")
	return (ok1 and ok2), d1 .. " " .. d2
end

local function connectFramework(): boolean
	local fwObj = ReplicatedStorage:WaitForChild("MultiboxFramework", 25)
	if not fwObj then
		logMsg("MultiboxFramework not found")
		return false
	end
	local fw = require(fwObj) :: any
	local t0 = os.clock()
	while not fw.Loaded and os.clock() - t0 < 25 and not RUN.cancelled do
		task.wait(0.1)
	end
	if not fw.Loaded then
		logMsg("MultiboxFramework failed to finish loading")
		return false
	end

	local network = fw:WaitForModule("Network")
	local inventory = fw:WaitForModule("Inventory")
	local dataHandler = fw:WaitForModule("PlrDataHandler")
	local replica = dataHandler and dataHandler:WaitForLocalDataReplica() or nil
	if not network or not inventory or not replica then
		logMsg("Missing Network / Inventory / Replica")
		return false
	end

	local patchOk, patchDetail = patchNetworkIsValid(network)
	S.framework = fw
	S.network = network
	S.inventory = inventory
	S.replica = replica
	S.patchOk = patchOk
	S.origFire = network.Fire
	S.origInvoke = network.Invoke
	S.ready = true

	logMsg("Framework OK | Guard: " .. tostring(patchDetail))
	return true
end

local function getReplicaData(): any
	if not S.replica then return nil end
	local ok, d = pcall(function() return S.replica:GetData() end)
	return (ok and type(d) == "table") and d or nil
end

local function refreshCurrencyStats()
	local data = getReplicaData()
	if not data then return end
	local cur = type(data.Currencies) == "table" and data.Currencies or {}
	local gems = math.floor(tonumber(cur.Gems) or 0)
	local coins = math.floor(tonumber(cur.Coins) or 0)
	if S.startGems == nil then S.startGems = gems end
	if S.startCoins == nil then S.startCoins = coins end
	S.currentGems = gems
	S.currentCoins = coins
	S.sessionEarned = math.max(0, gems - (S.startGems or gems))
	S.coinsEarned = math.max(0, coins - (S.startCoins or coins))

	local count, valSum = 0, 0
	local now = os.clock()
	local activeUids: { [any]: boolean } = {}
	local selling = type(data.MarketplaceUnitsSelling) == "table" and data.MarketplaceUnitsSelling or {}

	local function ingestSellingSlot(order: number, slot: any)
		if type(slot) ~= "table" or (slot.UID == nil and slot[2] == nil) then return end
		local itemType = tostring(slot[1] or slot.ItemType or "Troops")
		local uid = slot[2] or slot.UID
		local price = tonumber(slot[3] or slot.Price) or 0
		count += 1
		valSum += price
		if uid == nil then return end
		activeUids[uid] = true

		local cachedInfo = S.uidInfoByUid[uid]
		local existing = S.listingMeta[uid]
		if existing then
			existing.order = order
			if (existing.itemId == "" or existing.name == tostring(uid)) and cachedInfo and cachedInfo.name ~= "" then
				existing.itemId = cachedInfo.itemId
				existing.name = cachedInfo.name
				existing.shiny = cachedInfo.shiny
				existing.duped = cachedInfo.duped
			end
			if math.abs(existing.curPrice - price) >= 1 then
				existing.curPrice = price
				existing.listedAt = now
			end
			return
		end

		local hist = S.repriceHistory[uid]
		local itemId, dispName = "", tostring(uid)
		local isShiny, isDuped = false, false

		if S.inventory and type(S.inventory.GetCopyData) == "function" then
			local okC, cd1, cd2, itemInfo = pcall(S.inventory.GetCopyData, uid, itemType)
			if okC then
				if type(itemInfo) == "table" and itemInfo.ItemId then
					itemId = tostring(itemInfo.ItemId)
				elseif type(cd2) == "table" and cd2.ItemId then
					itemId = tostring(cd2.ItemId)
				elseif type(cd1) == "table" and cd1.ItemId then
					itemId = tostring(cd1.ItemId)
				end
				if itemId ~= "" then
					local pi = PRICES[itemId]
					dispName = (pi and pi.n) or itemId
					if type(S.inventory.GetItemConfig) == "function" then
						local okCfg, cfg = pcall(S.inventory.GetItemConfig, itemType, itemId)
						if okCfg and type(cfg) == "table" and type(cfg.DisplayName) == "string" and cfg.DisplayName ~= "" then
							dispName = cfg.DisplayName
						end
					end
				end
				local cdKeys = type(S.inventory.CopyDataKeys) == "table" and S.inventory.CopyDataKeys or {}
				local kS = cdKeys.Shiney or cdKeys.Shiny or "SH"
				local kD = cdKeys.Duped or "DP"
				for _, tbl in ipairs({ cd1, cd2 }) do
					if type(tbl) == "table" then
						if tbl[kS] == true or tbl.SH == true or tbl.Shiny == true then isShiny = true end
						if tbl[kD] == true or tbl.DP == true or tbl.Duped == true then isDuped = true end
					end
				end
			end
		end

		-- Fallback 1: check inline fields on slot table itself
		if itemId == "" then
			local rawId = slot.ItemId or slot.Id or (type(slot[4]) == "string" and slot[4])
			if type(rawId) == "string" and rawId ~= "" then
				itemId = rawId
				local pi = PRICES[itemId]
				dispName = (pi and pi.n) or itemId
			end
		end

		-- Fallback 2: restore cached info captured before listing
		if (itemId == "" or dispName == tostring(uid)) and cachedInfo then
			if itemId == "" then itemId = cachedInfo.itemId end
			if cachedInfo.name ~= "" then dispName = cachedInfo.name end
			isShiny = isShiny or cachedInfo.shiny
			isDuped = isDuped or cachedInfo.duped
		end

		S.listingMeta[uid] = {
			uid = uid,
			itemType = itemType,
			itemId = itemId,
			name = dispName,
			shiny = isShiny,
			duped = isDuped,
			curPrice = price,
			startPrice = hist and hist.startPrice or price,
			listedAt = now,
			drops = hist and hist.drops or 0,
			order = order,
		}
	end

	for grpKey, grp in pairs(selling) do
		if type(grp) == "table" then
			if grp.UID ~= nil or grp[2] ~= nil then
				ingestSellingSlot(tonumber(grpKey) or 0, grp)
			else
				for slotKey, slot in pairs(grp) do
					ingestSellingSlot((tonumber(grpKey) or 0) * 100 + (tonumber(slotKey) or 0), slot)
				end
			end
		end
	end
	for uid, _ in pairs(S.listingMeta) do
		if not activeUids[uid] then
			S.listingMeta[uid] = nil
		end
	end
	S.listedCount = count
	S.listedValueSum = valSum
end

local function getListedUidSet(data: any): { [any]: boolean }
	local set = {}
	local selling = data and data.MarketplaceUnitsSelling
	if type(selling) ~= "table" then return set end
	for _, grp in pairs(selling) do
		if type(grp) == "table" then
			if grp.UID ~= nil or grp[2] ~= nil then
				local uid = grp[2] or grp.UID
				if uid ~= nil then set[uid] = true end
			else
				for _, slot in pairs(grp) do
					if type(slot) == "table" then
						local uid = slot[2] or slot.UID
						if uid ~= nil then set[uid] = true end
					end
				end
			end
		end
	end
	return set
end

local function stripRichText(s: any): string
	return tostring(s or ""):gsub("<[^>]+>", ""):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
end

local function parseNumberAbbrev(raw: any): number?
	local txt = stripRichText(raw):lower():gsub(",", ""):gsub("%s+", "")
	if txt == "" or txt == "n/a" or txt:find("none", 1, true) then return nil end
	local numStr, suf = txt:match("([%d%.]+)([kmb]?)")
	if not numStr then return nil end
	local v = tonumber(numStr)
	if not v then return nil end
	if suf == "k" then v *= 1e3
	elseif suf == "m" then v *= 1e6
	elseif suf == "b" then v *= 1e9
	end
	return math.floor(v)
end

local function normUnitName(s: any): string
	return tostring(s or ""):gsub("<[^>]+>", ""):lower():gsub("^shiny%s+", ""):gsub("[%s%p]+", "")
end

local function httpGetRaw(url: string, headers: { [string]: string }?): (string?, number?)
	local reqFn = (type(request) == "function" and request)
		or (type(http_request) == "function" and http_request)
		or (syn and type(syn.request) == "function" and syn.request)
		or nil
	if reqFn then
		local ok, res = pcall(reqFn, {
			Url = url,
			Method = "GET",
			Headers = headers or {},
		})
		if ok and type(res) == "table" and type(res.Body) == "string" then
			return res.Body, tonumber(res.StatusCode)
		end
	end
	local okG, raw = pcall(function() return game:HttpGet(url) end)
	if okG and type(raw) == "string" then
		return raw, 200
	end
	return nil, nil
end

local function httpGetJson(url: string, headers: { [string]: string }?): any
	local body, status = httpGetRaw(url, headers)
	if not body or (status and status >= 400) then return nil end
	local okD, dec = pcall(function() return HttpService:JSONDecode(body) end)
	return okD and dec or nil
end

local function extractVvxNumber(rawVal: any): number
	if type(rawVal) == "number" then
		return math.max(0, math.floor(rawVal))
	elseif type(rawVal) == "table" then
		local lo = tonumber(rawVal.low) or tonumber(rawVal.min) or 0
		local hi = tonumber(rawVal.high) or tonumber(rawVal.max) or lo
		if lo > 0 and hi >= lo then
			return math.floor(lo + (hi - lo) * 0.35)
		end
		return math.max(0, math.floor(lo > 0 and lo or hi))
	elseif type(rawVal) == "string" then
		local txt = rawVal:lower():gsub(",", ""):gsub("%s+", "")
		local a, sa, b, sb = txt:match("([%d%.]+)([kmb]?)[%-%–]+([%d%.]+)([kmb]?)")
		local function parsePart(ns: string?, sf: string?): number
			local v = tonumber(ns) or 0
			if sf == "k" then v *= 1e3 elseif sf == "m" then v *= 1e6 elseif sf == "b" then v *= 1e9 end
			return v
		end
		if a and b then
			local lo, hi = parsePart(a, sa), parsePart(b, sb)
			if lo > 0 and hi >= lo then return math.floor(lo + (hi - lo) * 0.35) end
			return math.max(0, math.floor(math.max(lo, hi)))
		end
		local nStr, suf = txt:match("([%d%.]+)([kmb]?)")
		if nStr then return math.max(0, math.floor(parsePart(nStr, suf))) end
	end
	return 0
end

local function parseDemandScore(rawVal: any, allowBareZero: boolean?): number?
	if type(rawVal) == "number" then
		if rawVal < 0 or rawVal > 10 then return nil end
		if rawVal == 0 and allowBareZero == false then return nil end
		return rawVal
	end
	if type(rawVal) == "string" then
		local s = stripRichText(rawVal):lower():gsub("^%s+", ""):gsub("%s+$", "")
		if s == "" or s == "n/a" or s == "na" or s == "?/10" or s == "/10" or s == "-" then
			return nil
		end
		local slashNum = s:match("^(%d+%.?%d*)%s*/%s*10")
		if slashNum then
			local n = tonumber(slashNum)
			if n and n >= 0 and n <= 10 then return n end
			return nil
		end
		local bareNum = s:match("^(%d+%.?%d*)$")
		if bareNum then
			local n = tonumber(bareNum)
			if n and n >= 0 and n <= 10 then
				if n == 0 and allowBareZero == false then return nil end
				return n
			end
		end
	end
	return nil
end

local function applyVvxItems(items: { any }, sourceLabel: string): number
	local map: { [string]: { name: string, category: string, v: number, dv: number, sv: number, dsv: number, demand: number?, shinyDemand: number? } } = {}
	local cnt, dupedCnt = 0, 0
	for _, it in ipairs(items) do
		if type(it) == "table" and type(it.name) == "string" and it.name ~= "" then
			local fields = {}
			if type(it.displayFields) == "table" then
				for _, df in ipairs(it.displayFields) do
					if type(df) == "table" and type(df.id) == "string" then
						fields[df.id] = extractVvxNumber(df.value)
					end
				end
			end
			if type(it.rawValues) == "table" then
				for _, fk in ipairs({ "value", "dupedValue", "shinyValue", "shinyDuped" }) do
					if (fields[fk] or 0) <= 0 and it.rawValues[fk] ~= nil then
						fields[fk] = extractVvxNumber(it.rawValues[fk])
					end
				end
			end
			local v = fields.value or 0
			local dv = fields.dupedValue or 0
			local sv = fields.shinyValue or 0
			local dsv = fields.shinyDuped or 0
			local rv = type(it.rawValues) == "table" and it.rawValues or nil
			local dem = rv and parseDemandScore(rv.demand, true) or nil
			local sDem = rv and parseDemandScore(rv.shinyDemand, false) or nil
			-- Protect basic/cheap Legendary overrides (Speaker Van / Lifeguard Speakerman) from anomalous website rows if needed
			local key = normUnitName(it.name)
			if key ~= "" and (v > 0 or dv > 0 or sv > 0 or dsv > 0) then
				map[key] = {
					name = it.name,
					category = tostring(it.category or ""),
					v = v,
					dv = dv,
					sv = sv,
					dsv = dsv,
					demand = dem,
					shinyDemand = sDem,
				}
				cnt += 1
				if dv > 0 or dsv > 0 then dupedCnt += 1 end
			end
		end
	end
	if cnt >= 20 then
		S.liveVvxByNorm = map
		S.vvxCount = cnt
		S.vvxDupedCount = dupedCnt
		S.vvxSource = sourceLabel
	end
	return cnt
end

local function loadVvxCacheFromDisk(): boolean
	if type(readfile) ~= "function" or type(isfile) ~= "function" then return false end
	local ok, loaded = pcall(function()
		if not isfile(CONFIG.VvxCacheFile) then return false end
		local dec = HttpService:JSONDecode(readfile(CONFIG.VvxCacheFile))
		if type(dec) == "table" and type(dec.items) == "table" and #dec.items > 0 then
			return applyVvxItems(dec.items, "cache") > 0
		end
		return false
	end)
	return ok and loaded == true
end

local function fetchVaultedLivePrices(forceDiscover: boolean?): (boolean, number)
	if S.vvxLoading then return false, S.vvxCount end
	S.vvxLoading = true
	local okFetch, countRes = pcall(function()
		local hubId = CONFIG.VvxHubId
		local listId = CONFIG.VvxListId
		local function tryLive(hId: string, lId: string)
			local u = string.format(
				"https://ttd.vaultedvaluesx.com/api/value-lists/live?hubId=%s&listId=%s&surface=default",
				tostring(hId), tostring(lId)
			)
			return httpGetJson(u, { ["x-vvx-live-shape"] = "shared-variants" })
		end

		local dec = (not forceDiscover) and tryLive(hubId, listId) or nil
		if type(dec) ~= "table" or type(dec.items) ~= "table" then
			-- Auto-discover current hubId & listId from https://ttd.vaultedvaluesx.com/value-list HTML
			local html = httpGetRaw("https://ttd.vaultedvaluesx.com/value-list")
			if html then
				local newHub = html:match("hubId[^a-zA-Z0-9_%-]+([0-9a-f]+%-[0-9a-f]+%-[0-9a-f]+%-[0-9a-f]+%-[0-9a-f]+)")
				local newList = html:match("listId[^a-zA-Z0-9_%-]+([0-9a-f]+%-[0-9a-f]+%-[0-9a-f]+%-[0-9a-f]+%-[0-9a-f]+)")
				if newHub and newList then
					CONFIG.VvxHubId = newHub
					CONFIG.VvxListId = newList
					dec = tryLive(newHub, newList)
				end
			end
		end

		if type(dec) == "table" and type(dec.items) == "table" and #dec.items > 0 then
			local n = applyVvxItems(dec.items, "live")
			if n > 0 and type(writefile) == "function" then
				pcall(function()
					local compact = {}
					for _, it in ipairs(dec.items) do
						if type(it) == "table" and it.name then
							table.insert(compact, {
								name = it.name,
								category = it.category,
								displayFields = it.displayFields,
								rawValues = it.rawValues,
							})
						end
					end
					writefile(CONFIG.VvxCacheFile, HttpService:JSONEncode({ ts = os.time(), items = compact }))
				end)
			end
			return n
		end
		return 0
	end)
	S.vvxLoading = false
	local n = okFetch and tonumber(countRes) or 0
	if n > 0 then
		S.lastVvxSyncAt = os.clock()
		logMsg(string.format("[VVX] Synced %d live prices (%d with Duped) from vaultedvaluesx.com", n, S.vvxDupedCount))
		return true, n
	end
	return false, S.vvxCount
end

local function computeListingPrice(itemId: string, rarity: string, shiny: boolean, duped: boolean?, unitName: string?): (number, number, string, number?)
	local cleanLow = stripRichText(unitName or ""):lower():gsub("^shiny%s+", "")
	local byName = (cleanLow ~= "") and PRICES_BY_LOWER_NAME[cleanLow] or nil
	local p = PRICES[itemId] or (byName and byName.info or nil)
	local effRarity = (rarity ~= "" and rarity) or (p and p.r) or ""
	local lookupKey = normUnitName(unitName or (p and p.n) or itemId)
	local live = S.liveVvxByNorm[lookupKey]
		or (p and p.n and S.liveVvxByNorm[normUnitName(p.n)])
		or (itemId ~= "" and S.liveVvxByNorm[normUnitName(itemId)])
		or nil

	local v = (live and live.v > 0 and live.v) or (p and p.v or 0)
	local dv = (live and live.dv or 0)
	local sv = (live and live.sv > 0 and live.sv) or (p and p.sv or 0)
	local dsv = (live and live.dsv or 0)
	local effDemand: number? = live and (shiny and (live.shinyDemand or live.demand) or live.demand) or nil

	-- Guard low-rarity built-in units (Basic/Uncommon/Rare) from anomalous website inflated rows (e.g. Basic Speakerman 500K)
	if not shiny and p and p.v > 0 and p.v < 10000 and (p.r == "Basic" or p.r == "Uncommon" or p.r == "Rare") then
		if v > p.v * 20 and (effDemand == nil or effDemand <= 2) then
			v = p.v
		end
	end

	local base = 0
	local source = live and "vvx_live" or (p and "builtin" or "rarity")

	if shiny and duped then
		if dsv > 0 then
			base = dsv
			source = source .. "_shiny_duped"
		elseif sv > 0 then
			base = math.floor(sv * 0.35)
			source = source .. "_sv_duped"
		elseif dv > 0 then
			base = math.floor(dv * 2.0)
			source = source .. "_dv_x2"
		elseif v > 0 then
			base = math.floor(v * 0.90)
		end
	elseif duped then
		if dv > 0 then
			base = dv
			source = source .. "_duped"
		elseif v > 0 then
			base = math.floor(v * 0.45)
			source = source .. "_duped_est"
		end
	elseif shiny then
		if sv > 0 then
			base = sv
			source = source .. "_shiny"
		elseif v > 0 then
			base = math.floor(v * 2.5)
			source = source .. "_shiny_x2.5"
		end
	else
		if v > 0 then
			base = v
		end
	end

	if base <= 0 then
		base = CONFIG.FallbackByRarity[effRarity] or 100
		if shiny then base *= 2 end
		if duped then base = math.floor(base * 0.45) end
	end
	local minP = tonumber(CONFIG.MinPrice) or 100
	local isLowDem = CONFIG.LowDemandEnabled and effDemand ~= nil and effDemand >= 0 and effDemand <= (tonumber(CONFIG.LowDemandMax) or 2)
	local effMult = isLowDem and (tonumber(CONFIG.LowDemandMultiplier) or 0.5) or (tonumber(CONFIG.PriceMultiplier) or 0.95)
	local target = roundNaturalPrice(base * effMult, minP)
	return target, base, source, effDemand
end

local function isUnitTrashOrIlliquid(marketBase: number?, targetPrice: number?, demand: number?): (boolean, string)
	local threshold = tonumber(CONFIG.TrashGemThreshold) or 10000
	if CONFIG.TrashIlliquidEnabled and demand ~= nil and demand <= (tonumber(CONFIG.TrashIlliquidMaxDemand) or 1) then
		return true, "illiquid"
	end
	local mb = tonumber(marketBase) or 0
	local tp = tonumber(targetPrice) or 0
	if (mb > 0 and mb < threshold) or (tp > 0 and tp < threshold) then
		return true, "under_10k"
	end
	return false, ""
end

-- Check suspiciously cheap server price (< 50% of market) directly against live vaultedvaluesx.com
local function verifySuspiciousServerPrice(
	itemId: string?,
	rarity: string?,
	shiny: boolean?,
	duped: boolean?,
	unitName: string?,
	curTarget: number?,
	serverPrice: number?
): (boolean, number, number)
	local refTarget = math.max(tonumber(CONFIG.MinPrice) or 10, tonumber(curTarget) or 0)
	local srv = tonumber(serverPrice) or 0
	if srv <= 0 or refTarget <= 0 then
		return false, refTarget, 0
	end
	local ratio = tonumber(CONFIG.CompMinFloorRatio) or 0.48
	local susThreshold = math.floor(refTarget * math.max(0.45, math.min(0.65, ratio)))
	if srv >= susThreshold then
		return false, refTarget, 0
	end

	-- Suspiciously cheap! Verify against live ttd.vaultedvaluesx.com if cache isn't fresh (rate-limited to once/45s)
	local nowC = os.clock()
	if (S.vvxSource ~= "live" or (nowC - (S.lastVvxSyncAt or 0)) >= 90) and (nowC - (S.lastBaitFetchAttemptAt or 0)) >= 45 then
		S.lastBaitFetchAttemptAt = nowC
		fetchVaultedLivePrices(false)
	end
	local freshTarget, freshBase = computeListingPrice(tostring(itemId or ""), tostring(rarity or ""), shiny == true, duped == true, unitName)
	local effTarget = math.max(tonumber(CONFIG.MinPrice) or 10, freshTarget > 0 and freshTarget or refTarget)
	local freshFloor = math.floor(effTarget * math.max(0.45, math.min(0.65, ratio)))
	if srv < freshFloor then
		return true, effTarget, freshBase
	end
	return false, effTarget, freshBase
end

local function auditInventory(): ({ any }, { any })
	local data = getReplicaData()
	if not data or not S.inventory then return {}, {} end
	local listedUids = getListedUidSet(data)
	local equippedSet = {}
	if type(data.EquippedTroopIds) == "table" then
		for _, v in pairs(data.EquippedTroopIds) do
			if v ~= nil and v ~= false and v ~= true then equippedSet[v] = true end
		end
	end

	local cdKeys = type(S.inventory.CopyDataKeys) == "table" and S.inventory.CopyDataKeys or {}
	local kShiney = cdKeys.Shiney or cdKeys.Shiny or "SH"
	local kDuped = cdKeys.Duped or "DP"
	local kLocked = cdKeys.Locked or "LK"
	local kDevLock = cdKeys.DevLocked

	local okAll, all = pcall(S.inventory.GetAllCopies, { "Troops" })
	if not okAll or type(all) ~= "table" then return {}, {} end

	local trashList, sellList = {}, {}
	for _, row in pairs(all) do
		if type(row) == "table" then
			local cat, itemId, uid, copyData = row[1], tostring(row[2] or ""), row[3], row[4]
			if cat == "Troops" and itemId ~= "" and uid ~= nil and not listedUids[uid] and not CONFIG.IgnoreUnitIds[itemId] then
				if not (CONFIG.SkipEquipped and equippedSet[uid]) then
					local locked = type(copyData) == "table" and (
						copyData[kLocked] == true
						or (kDevLock and copyData[kDevLock] == true)
						or copyData.Locked == true
					)
					if not locked then
						local shiny = type(copyData) == "table" and (
							copyData[kShiney] == true
							or copyData.SH == true
							or copyData.Shiny == true
						)
						local duped = type(copyData) == "table" and (
							copyData[kDuped] == true
							or copyData.DP == true
							or copyData.Duped == true
						)
						local pInfo = PRICES[itemId]
						local rarity = (pInfo and pInfo.r) or (type(copyData) == "table" and tostring(copyData.Rarity or "Basic")) or "Basic"
						local name = (pInfo and pInfo.n) or itemId
						if type(S.inventory.GetItemConfig) == "function" then
							local okCfg, cfg = pcall(S.inventory.GetItemConfig, cat, itemId)
							if okCfg and type(cfg) == "table" then
								if type(cfg.DisplayName) == "string" and cfg.DisplayName ~= "" then
									name = cfg.DisplayName
									if pInfo and not PRICES_BY_LOWER_NAME[name:lower()] then
										PRICES_BY_LOWER_NAME[name:lower()] = { id = itemId, info = pInfo }
									end
								end
								if type(cfg.Rarity) == "string" and cfg.Rarity ~= "" and not pInfo then
									rarity = cfg.Rarity
								end
							end
						end
						local price, marketBase, src, dem = computeListingPrice(itemId, rarity, shiny, duped, name)
						S.uidInfoByUid[uid] = {
							itemId = itemId,
							name = name,
							shiny = shiny,
							duped = duped,
						}
						local entry = {
							uid = uid,
							category = cat,
							itemId = itemId,
							name = name,
							rarity = rarity,
							shiny = shiny,
							duped = duped,
							price = price,
							marketBase = marketBase,
							demand = dem,
							source = src,
						}
						local isTrashUnit, trashReason = isUnitTrashOrIlliquid(marketBase, price, dem)
						if isTrashUnit then
							if not S.unsellableTrashUids[uid] then
								entry.trashReason = trashReason
								table.insert(trashList, entry)
							end
						else
							local transferable = true
							if type(S.inventory.CanBeTransferred) == "function" then
								local okT, resT = pcall(S.inventory.CanBeTransferred, cat, itemId, uid)
								transferable = okT and resT == true
							end
							if transferable then
								table.insert(sellList, entry)
							end
						end
					end
				end
			end
		end
	end

	-- Самый дешёвый мусор / неликвид — самым первым на слив за Coins
	table.sort(trashList, function(a, b)
		if a.marketBase ~= b.marketBase then return a.marketBase < b.marketBase end
		return tostring(a.uid) < tostring(b.uid)
	end)

	-- Ликвид (>= 10K Gems и нормальный спрос) — сначала самый дорогой (с приоритетом более ликвидного при равной цене)
	table.sort(sellList, function(a, b)
		if a.price ~= b.price then
			if CONFIG.SortMode == "cheap_first" then return a.price < b.price end
			return a.price > b.price
		end
		local da = tonumber(a.demand) or 3
		local db = tonumber(b.demand) or 3
		if da ~= db then return da > db end
		return tostring(a.uid) < tostring(b.uid)
	end)

	S.lastTrashCount = #trashList
	S.lastSellCount = #sellList
	return trashList, sellList
end

local function collectSellableUnits()
	local _, sellList = auditInventory()
	return sellList
end

local function sellTrashUnitsForCoins(trashList: { any }): number
	if not CONFIG.SellTrashForCoins or #trashList == 0 or not S.ready or not S.patchOk then
		return 0
	end
	local coinsBefore = S.currentCoins
	local soldTotal = 0
	local idx = 1
	while idx <= #trashList and (S.running or S.atBooth) and not RUN.cancelled do
		local batchUids = {}
		local batchEnd = math.min(#trashList, idx + 24)
		for k = idx, batchEnd do
			table.insert(batchUids, trashList[k].uid)
		end
		local okFire = pcall(S.origFire, "SellTroops", batchUids)
		if okFire then
			soldTotal += #batchUids
			S.trashSoldCount += #batchUids
		else
			logMsg("[COINS] SellTroops fire failed")
			break
		end
		idx = batchEnd + 1
		task.wait(0.45)
	end
	task.wait(0.35)
	refreshCurrencyStats()
	local gained = math.max(0, S.currentCoins - coinsBefore)
	-- Remember unsellable starter units if inventory still retains them with 0 coins gained
	if gained == 0 and soldTotal > 0 and S.inventory then
		local okCur, curAll = pcall(S.inventory.GetAllCopies, { "Troops" })
		if okCur and type(curAll) == "table" then
			local remain = {}
			for _, r in pairs(curAll) do
				if type(r) == "table" and r[3] ~= nil then remain[r[3]] = true end
			end
			for _, tEntry in ipairs(trashList) do
				if remain[tEntry.uid] then
					S.unsellableTrashUids[tEntry.uid] = true
				end
			end
		end
	end
	if soldTotal > 0 then
		logMsg(string.format("[COINS] Sold %d trash (<10K/неликв) -> +%s Coins!", soldTotal, formatComma(gained)))
	end
	return soldTotal
end

local SKIP_LOBBY_CHILDREN: { [string]: boolean } = {
	Units = true, UnitsFrame = true, Shop = true, ShopFrame = true, Summon = true, SummonFrame = true,
	Inventory = true, Trading = true, TradeFrame = true, Clans = true, Settings = true,
	Codes = true, Gifts = true, Quests = true, Index = true, BattlePass = true,
	HUD = true, TopBar = true, BottomBar = true, SideBar = true, SideButtons = true,
	Hotbar = true, Chat = true, Achievements = true,
}

local function getMarketplaceRoot(gui: ScreenGui): Instance
	if gui.Name == "Lobby" then
		local mp = gui:FindFirstChild("MarketplaceFrame")
		if mp and mp:IsA("GuiObject") then
			S.cachedMpRoot = mp
			return mp
		end
	end
	return gui
end

local function getPopupScanRoots(gui: ScreenGui): { Instance }
	if gui.Name == "Lobby" then
		local mp = gui:FindFirstChild("MarketplaceFrame")
		if mp and mp:IsA("GuiObject") then
			local roots: { Instance } = { mp }
			for _, child in ipairs(gui:GetChildren()) do
				if child ~= mp and child:IsA("GuiObject") and child.Visible and not SKIP_LOBBY_CHILDREN[child.Name] then
					table.insert(roots, child)
				end
			end
			return roots
		end
	end
	return { gui }
end

local findMarketplaceGui: () -> (ScreenGui?, GuiObject?, GuiObject?)

local function detectPlayerAtBooth(): (boolean, string)
	-- Zero-lag O(1) check when Lobby.MarketplaceFrame is known (never triggers GetDescendants on idle!)
	local lobby = PlayerGui:FindFirstChild("Lobby")
	local mpFrame = lobby and lobby:FindFirstChild("MarketplaceFrame")
	if lobby and lobby:IsA("ScreenGui") and mpFrame and mpFrame:IsA("GuiObject") then
		S.cachedMpGui = lobby
		S.cachedMpRoot = mpFrame
		if lobby.Enabled and mpFrame.Visible then
			return true, "sell_ui_open"
		end
		return false, "away"
	end
	if os.clock() - (S.lastFullGuiScanAt or 0) >= 2.5 then
		if findMarketplaceGui() ~= nil then
			return true, "sell_ui_open"
		end
	end
	return false, "away"
end

-- ============================================================================
-- MARKETPLACE / SELL UNITS UI AUTOMATION (Buy Units / Sell Units / Sell Unit)
-- ============================================================================
local function isActuallyVisible(obj: Instance?): boolean
	local cur: Instance? = obj
	while cur do
		if cur:IsA("ScreenGui") then
			return cur.Enabled
		elseif cur:IsA("GuiObject") then
			if not cur.Visible then return false end
		end
		cur = cur.Parent
	end
	return false
end

local function collectButtonsForTarget(obj: Instance, allowAncestor: boolean?): { GuiButton }
	local list: { GuiButton } = {}
	local seen: { [Instance]: boolean } = {}
	local maxBtnW = allowAncestor and 720 or 220
	local maxBtnH = allowAncestor and 260 or 220
	local function addBtn(b: Instance?, maxW: number?, maxH: number?)
		if b and b:IsA("GuiButton") and not seen[b] and isActuallyVisible(b) then
			local w, h = b.AbsoluteSize.X, b.AbsoluteSize.Y
			if w >= 20 and h >= 20 and (not maxW or (w <= maxW and h <= maxH)) then
				seen[b] = true
				table.insert(list, b)
			end
		end
	end
	if obj:IsA("GuiButton") then addBtn(obj, maxBtnW, maxBtnH) end
	for _, d in ipairs(obj:GetDescendants()) do
		if d:IsA("GuiButton") then
			addBtn(d, maxBtnW, maxBtnH)
		end
	end
	if allowAncestor then
		local anc = obj:FindFirstAncestorWhichIsA("GuiButton")
		if anc then addBtn(anc, maxBtnW, maxBtnH) end
	end
	table.sort(list, function(a, b)
		return (a.AbsoluteSize.X * a.AbsoluteSize.Y) > (b.AbsoluteSize.X * b.AbsoluteSize.Y)
	end)
	return list
end

local function fireConnectionsOnSignal(sig: any, ...)
	if type(getconnections) ~= "function" or not sig then return false end
	local okG, conns = pcall(getconnections, sig)
	if not okG or type(conns) ~= "table" or #conns == 0 then return false end
	local fired = false
	for _, c in ipairs(conns) do
		local okF = pcall(function(...)
			if type(c.Fire) == "function" then
				c:Fire(...)
				fired = true
			elseif type(c.Function) == "function" then
				c.Function(...)
				fired = true
			end
		end, ...)
		if okF then fired = true end
	end
	return fired
end

local function isPointInOwnHud(x: number, y: number): boolean
	local ownGui = PlayerGui:FindFirstChild(GUI_NAME)
	if not ownGui or not ownGui:IsA("ScreenGui") or not ownGui.Enabled then return false end
	local insetY = ownGui.IgnoreGuiInset and 0 or GuiService:GetGuiInset().Y
	for _, ch in ipairs(ownGui:GetChildren()) do
		if ch:IsA("GuiObject") and ch.Visible then
			local px, py = ch.AbsolutePosition.X, ch.AbsolutePosition.Y + insetY
			local sx, sy = ch.AbsoluteSize.X, ch.AbsoluteSize.Y
			if x >= (px - 4) and x <= (px + sx + 4) and y >= (py - 4) and y <= (py + sy + 4) then
				return true
			end
		end
	end
	return false
end

local function getCenterScreen(g: GuiObject): (number, number)
	local sgParent = g:FindFirstAncestorWhichIsA("ScreenGui")
	local insetY = (sgParent and sgParent.IgnoreGuiInset) and 0 or GuiService:GetGuiInset().Y
	return g.AbsolutePosition.X + g.AbsoluteSize.X * 0.5, g.AbsolutePosition.Y + g.AbsoluteSize.Y * 0.5 + insetY
end

local function clickGuiObj(obj: Instance?, verifyFn: (() -> boolean)?, allowAncestor: boolean?, allowMouseTap: boolean?): boolean
	if not obj then return false end
	local ownGui = PlayerGui:FindFirstChild(GUI_NAME)
	if ownGui and obj:IsDescendantOf(ownGui) then return false end
	local btns = collectButtonsForTarget(obj, allowAncestor ~= false)
	local targetBtn: GuiButton? = btns[1]
	local targetObj: GuiObject? = (targetBtn :: any) or (obj:IsA("GuiObject") and (obj :: GuiObject) or nil)

	-- 1. Fast path: getconnections on GuiButtons (verify Activated before also firing MouseButton1Click to prevent double-open/close!)
	local firedConn = false
	if type(getconnections) == "function" then
		for _, btn in ipairs(btns) do
			local f1 = fireConnectionsOnSignal(btn.Activated)
			if f1 then
				firedConn = true
				if verifyFn then
					local t0 = os.clock()
					while os.clock() - t0 < 0.22 do
						if verifyFn() then return true end
						task.wait(0.05)
					end
				else
					return true
				end
			end
			if not verifyFn or not verifyFn() then
				local f2 = fireConnectionsOnSignal(btn.MouseButton1Click)
				if f2 then firedConn = true end
				if verifyFn and f2 then
					local t0 = os.clock()
					while os.clock() - t0 < 0.22 do
						if verifyFn() then return true end
						task.wait(0.05)
					end
				elseif not verifyFn and firedConn then
					return true
				end
			else
				return true
			end
		end
		if not verifyFn and #btns > 0 and firedConn then return true end
	end

	-- 2. Try firesignal on GuiButtons before touching keyboard/mouse
	local okSig = false
	if type(firesignal) == "function" and (not verifyFn or not verifyFn()) then
		for _, btn in ipairs(btns) do
			pcall(firesignal, btn.Activated)
			okSig = true
			if verifyFn then
				local t0 = os.clock()
				while os.clock() - t0 < 0.16 do
					if verifyFn() then return true end
					task.wait(0.05)
				end
				pcall(firesignal, btn.MouseButton1Click)
				local t1 = os.clock()
				while os.clock() - t1 < 0.18 do
					if verifyFn() then return true end
					task.wait(0.05)
				end
			else
				pcall(firesignal, btn.MouseButton1Click)
				return true
			end
		end
	end

	-- 3. Only if script signals did not trigger, try GuiService.SelectedObject + Return
	if not firedConn and targetBtn and isActuallyVisible(targetBtn) and VirtualInputManager and targetBtn.AbsoluteSize.X > 2 and targetBtn.AbsoluteSize.Y > 2 then
		local prevSel = targetBtn.Selectable
		pcall(function() targetBtn.Selectable = true end)
		pcall(function()
			GuiService.SelectedObject = targetBtn
			task.wait(0.04)
			VirtualInputManager:SendKeyEvent(true, 13, false, game)
			task.wait(0.03)
			VirtualInputManager:SendKeyEvent(false, 13, false, game)
			task.wait(0.02)
			if GuiService.SelectedObject == targetBtn then
				GuiService.SelectedObject = nil
			end
		end)
		pcall(function() targetBtn.Selectable = prevSel end)
		if verifyFn then
			local t0 = os.clock()
			while os.clock() - t0 < 0.24 do
				if verifyFn() then return true end
				task.wait(0.06)
			end
		else
			return true
		end
	end

	-- 4. Optional mouse tap strictly if target is still visible, not verified yet, and NOT covered by our HUD
	if allowMouseTap and targetObj and isActuallyVisible(targetObj) and (not verifyFn or not verifyFn())
		and VirtualInputManager and targetObj.AbsoluteSize.X >= 14 and targetObj.AbsoluteSize.X <= 720 then
		local cx, cy = getCenterScreen(targetObj)
		if not isPointInOwnHud(cx, cy) then
			pcall(function()
				VirtualInputManager:SendMouseMoveEvent(cx, cy, game)
				task.wait(0.02)
				VirtualInputManager:SendMouseButtonEvent(cx, cy, 0, true, game, 1)
				task.wait(0.03)
				VirtualInputManager:SendMouseButtonEvent(cx, cy, 0, false, game, 1)
			end)
			if verifyFn then
				local t1 = os.clock()
				while os.clock() - t1 < 0.28 do
					if verifyFn() then return true end
					task.wait(0.04)
				end
				return false
			end
			return true
		end
	end
	return okSig
end

local DIGIT_KEYCODES: { [string]: Enum.KeyCode } = {
	["0"] = Enum.KeyCode.Zero, ["1"] = Enum.KeyCode.One, ["2"] = Enum.KeyCode.Two,
	["3"] = Enum.KeyCode.Three, ["4"] = Enum.KeyCode.Four, ["5"] = Enum.KeyCode.Five,
	["6"] = Enum.KeyCode.Six, ["7"] = Enum.KeyCode.Seven, ["8"] = Enum.KeyCode.Eight,
	["9"] = Enum.KeyCode.Nine,
}

local function setBoxText(box: TextBox, val: string, useKeystrokes: boolean?)
	local prevSel = box.Selectable
	local prevClear = box.ClearTextOnFocus
	pcall(function()
		if GuiService.SelectedObject == box or GuiService.SelectedObject ~= nil then
			GuiService.SelectedObject = nil
		end
		box.Selectable = true
		box.ClearTextOnFocus = false
	end)

	local targetNum = useKeystrokes and tonumber(val) or nil
	if useKeystrokes and targetNum then
		-- Atomic TTD GemAmount write: capture focus -> change Text inside focus -> single ReleaseFocus(true) -> verify PlaceholderText == targetNum!
		pcall(function()
			box:CaptureFocus()
		end)
		task.wait(0.03)
		pcall(function()
			box.Text = ""
			box.Text = val
		end)
		task.wait(0.04)
		if stripRichText(box.Text):gsub("%D+", "") ~= val then
			pcall(function() box.Text = val end)
			task.wait(0.03)
		end
		pcall(function() box:ReleaseFocus(true) end)
		task.wait(0.06)

		-- Fallback 1: trigger FocusLost connections directly if ReleaseFocus didn't commit to PlaceholderText
		local phVal = parseNumberAbbrev(box.PlaceholderText)
		local txVal = parseNumberAbbrev(box.Text)
		if phVal ~= targetNum and txVal ~= targetNum then
			pcall(function() box.Text = val end)
			task.wait(0.02)
			local firedFl = fireConnectionsOnSignal(box.FocusLost, true)
			if not firedFl and type(firesignal) == "function" then
				pcall(firesignal, box.FocusLost, true)
			end
			task.wait(0.06)
		end

		-- Fallback 2: real mouse tap + keystrokes only if both ReleaseFocus & signal didn't register
		phVal = parseNumberAbbrev(box.PlaceholderText)
		txVal = parseNumberAbbrev(box.Text)
		if phVal ~= targetNum and txVal ~= targetNum and VirtualInputManager and isActuallyVisible(box) then
			local cx, cy = getCenterScreen(box)
			if not isPointInOwnHud(cx, cy) then
				pcall(function()
					VirtualInputManager:SendMouseMoveEvent(cx, cy, game)
					task.wait(0.02)
					VirtualInputManager:SendMouseButtonEvent(cx, cy, 0, true, game, 1)
					task.wait(0.03)
					VirtualInputManager:SendMouseButtonEvent(cx, cy, 0, false, game, 1)
				end)
				pcall(function() box:CaptureFocus() end)
				task.wait(0.05)
				box.Text = ""
				task.wait(0.02)
				for i = 1, #val do
					local kc = DIGIT_KEYCODES[val:sub(i, i)]
					if kc then
						pcall(function()
							VirtualInputManager:SendKeyEvent(true, kc, false, game)
							task.wait(0.015)
							VirtualInputManager:SendKeyEvent(false, kc, false, game)
						end)
					end
				end
				task.wait(0.04)
				if stripRichText(box.Text):gsub("%D+", "") ~= val then
					box.Text = val
					task.wait(0.03)
				end
				local okF3, isF3 = pcall(function() return box:IsFocused() end)
				if okF3 and isF3 then
					pcall(function() box:ReleaseFocus(true) end)
				else
					fireConnectionsOnSignal(box.FocusLost, true)
				end
				task.wait(0.06)
			end
		end

		pcall(function()
			GuiService.SelectedObject = nil
			box.Selectable = prevSel
			box.ClearTextOnFocus = prevClear
		end)
		return
	end

	-- SearchBox mode: focus, clear first, assign text while focused, then nudge so TTD filter signal fires reliably
	pcall(function() box:CaptureFocus() end)
	task.wait(0.04)
	local okFocS, isFocS = pcall(function() return box:IsFocused() end)
	if (not okFocS or not isFocS) and VirtualInputManager and isActuallyVisible(box) then
		local cx, cy = getCenterScreen(box)
		if not isPointInOwnHud(cx, cy) then
			pcall(function()
				VirtualInputManager:SendMouseMoveEvent(cx, cy, game)
				task.wait(0.02)
				VirtualInputManager:SendMouseButtonEvent(cx, cy, 0, true, game, 1)
				task.wait(0.03)
				VirtualInputManager:SendMouseButtonEvent(cx, cy, 0, false, game, 1)
			end)
			pcall(function() box:CaptureFocus() end)
			task.wait(0.04)
		end
	end
	box.Text = ""
	task.wait(0.02)
	box.Text = val
	task.wait(0.04)
	if VirtualInputManager then
		local okFS, nowFS = pcall(function() return box:IsFocused() end)
		if okFS and nowFS then
			pcall(function()
				VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.Space, false, game)
				task.wait(0.01)
				VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.Space, false, game)
				task.wait(0.01)
				VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.Backspace, false, game)
				task.wait(0.01)
				VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.Backspace, false, game)
			end)
			task.wait(0.03)
			if stripRichText(box.Text) ~= val then
				box.Text = val
			end
		end
	end
	local okFoc2, isFoc2 = pcall(function() return box:IsFocused() end)
	if okFoc2 and isFoc2 then
		pcall(function() box:ReleaseFocus(true) end)
		task.wait(0.05)
	elseif type(firesignal) == "function" and stripRichText(box.Text) ~= "" then
		pcall(firesignal, box.FocusLost, true)
		task.wait(0.05)
	end
	pcall(function()
		GuiService.SelectedObject = nil
		box.Selectable = prevSel
		box.ClearTextOnFocus = prevClear
	end)
end

local function findSellForPriceBox(modal: Instance): TextBox?
	local sellForLbl: GuiObject? = nil
	for _, d in ipairs(modal:GetDescendants()) do
		if d:IsA("TextLabel") and isActuallyVisible(d) then
			local t = stripRichText(d.Text):lower()
			if t == "sell for" then
				sellForLbl = d
				break
			end
		end
	end
	local bestBox: TextBox? = nil
	local bestDist = 1e9
	for _, d in ipairs(modal:GetDescendants()) do
		if d:IsA("TextBox") and isActuallyVisible(d) then
			local ph = stripRichText(d.PlaceholderText):lower()
			if not ph:find("search", 1, true) and not d.Name:lower():find("search", 1, true) then
				if sellForLbl then
					local dx = (d.AbsolutePosition.X + d.AbsoluteSize.X * 0.5) - (sellForLbl.AbsolutePosition.X + sellForLbl.AbsoluteSize.X * 0.5)
					local dy = (d.AbsolutePosition.Y + d.AbsoluteSize.Y * 0.5) - (sellForLbl.AbsolutePosition.Y + sellForLbl.AbsoluteSize.Y * 0.5)
					local dist = math.abs(dx) + math.abs(dy)
					if dist < bestDist then
						bestDist = dist
						bestBox = d
					end
				else
					return d
				end
			end
		end
	end
	return bestBox
end

local function scanGuiForSellUnitModal(gui: ScreenGui, preferredName: string?): (GuiObject?, TextBox?, GuiObject?, GuiObject?, number?, string?, boolean?, boolean?)
	if not gui or not gui.Parent or not gui.Enabled then return nil, nil, nil, nil, nil, nil, nil, nil end
	local putBtn: GuiObject? = nil
	local cancelBtn: GuiObject? = nil
	local lowestTitle: GuiObject? = nil
	local scanRoot = getMarketplaceRoot(gui)
	for _, d in ipairs(scanRoot:GetDescendants()) do
		if (d:IsA("TextButton") or d:IsA("TextLabel")) and d.Visible then
			local raw = d.Text
			if type(raw) == "string" and #raw >= 5 and #raw <= 30 then
				local t = stripRichText(raw):lower()
				if t == "put on sale" then
					if isActuallyVisible(d) then putBtn = d :: GuiObject end
				elseif t == "cancel" then
					if isActuallyVisible(d) then cancelBtn = d :: GuiObject end
				elseif t:find("current lowest price", 1, true) then
					if isActuallyVisible(d) then lowestTitle = d :: GuiObject end
				end
			end
		end
	end
	if putBtn then
		local modal: Instance? = putBtn.Parent
		while modal and modal ~= gui do
			local hasPriceHint = (lowestTitle and lowestTitle:IsDescendantOf(modal))
			if not hasPriceHint then
				for _, d in ipairs(modal:GetDescendants()) do
					if d:IsA("TextLabel") and d.Visible then
						local lt = stripRichText(d.Text):lower()
						if lt == "sell for" or lt == "sell unit" or lt:find("lowest", 1, true) then
							hasPriceHint = true
							break
						end
					end
				end
			end
			if hasPriceHint then
				local box = findSellForPriceBox(modal)
				if box then
					local lowestVal: number? = nil
					if lowestTitle and lowestTitle:IsDescendantOf(modal) then
						local bestDist = 9999
						local ltY = lowestTitle.AbsolutePosition.Y
						local ltX = lowestTitle.AbsolutePosition.X + lowestTitle.AbsoluteSize.X * 0.5
						for _, lbl in ipairs(modal:GetDescendants()) do
							if lbl:IsA("TextLabel") and lbl ~= lowestTitle and isActuallyVisible(lbl) then
								local txt = stripRichText(lbl.Text)
								local dy = lbl.AbsolutePosition.Y - ltY
								local dx = math.abs((lbl.AbsolutePosition.X + lbl.AbsoluteSize.X * 0.5) - ltX)
								if dy >= 5 and dy <= 90 and dx < 120 then
									local parsed = parseNumberAbbrev(txt)
									if parsed or txt:lower() == "n/a" or txt:find("no", 1, true) then
										if dy < bestDist then
											bestDist = dy
											lowestVal = parsed
										end
									end
								end
							end
						end
					end
					local uName: string? = nil
					local exactMatchName: string? = nil
					local bestMatchedName: string? = nil
					local bestMatchedScore = -1e9
					local bestFallbackName: string? = nil
					local modalShiny = false
					local modalDuped = false
					local modalObj = modal :: GuiObject
					local modalLeft = modalObj.AbsolutePosition.X + modalObj.AbsoluteSize.X * 0.55
					local modalTop = modalObj.AbsolutePosition.Y
					local prefNorm = preferredName and normUnitName(preferredName) or ""
					for _, lbl in ipairs(modal:GetDescendants()) do
						if lbl:IsA("TextLabel") and isActuallyVisible(lbl) then
							local txt = stripRichText(lbl.Text)
							local low = txt:lower()
							if low == "duped" or low == "dupe" or low:find("duped", 1, true) then
								modalDuped = true
							end
							if low == "shiny" or low:match("^shiny%s+") then
								modalShiny = true
							end
							local isMetaField = low:find("signed by", 1, true) ~= nil
								or low:find("trait", 1, true) ~= nil
								or low:find("enchant", 1, true) ~= nil
								or low:find("cooldown", 1, true) ~= nil
								or low:find("damage", 1, true) ~= nil
								or low:find("range", 1, true) ~= nil
								or low:find("dps", 1, true) ~= nil
							if not isMetaField and prefNorm ~= "" and normUnitName(txt) == prefNorm then
								exactMatchName = PRICES_BY_LOWER_NAME[low:gsub("^shiny%s+", "")] and PRICES_BY_LOWER_NAME[low:gsub("^shiny%s+", "")].info.n or txt
							end
							local baseLow = low:gsub("^shiny%s+", "")
							local pMatch = not isMetaField and (PRICES_BY_LOWER_NAME[low] or PRICES_BY_LOWER_NAME[baseLow]) or nil
							if pMatch then
								-- Prefer larger/higher-left title labels over small sub-badges or tags
								local sc = (lbl.AbsoluteSize.Y * 2) - (lbl.AbsolutePosition.Y - modalTop) * 0.35
								if lbl.AbsolutePosition.X < modalLeft then sc += 80 end
								if sc > bestMatchedScore then
									bestMatchedScore = sc
									bestMatchedName = pMatch.info.n
								end
							elseif not bestFallbackName and not isMetaField and lbl.AbsolutePosition.X < modalLeft and #txt >= 4 then
								local isNoise = low == "sell unit" or low == "exclusive" or low == "celestial"
									or low == "ultimate" or low == "godly" or low == "mythic"
									or low == "legendary" or low == "epic" or low == "rare" or low == "uncommon" or low == "basic"
									or low == "shiny" or low == "duped" or low == "dupe" or low == "signed"
									or low == "put on sale" or low == "cancel" or low == "n/a"
									or low:find("sell for", 1, true) ~= nil or low:find("lowest", 1, true) ~= nil
									or low:find("gem", 1, true) ~= nil or low:match("^[%+%-]?[%d%.,kmbx%s]+$") ~= nil
									or low:match("^lv%.?%s*%d+") ~= nil
								if not isNoise then
									bestFallbackName = txt
								end
							end
						end
					end
					uName = exactMatchName or bestMatchedName or bestFallbackName
					return modalObj, box, putBtn, cancelBtn, lowestVal, uName, modalShiny, modalDuped
				end
			end
			modal = modal.Parent
		end
	end
	return nil, nil, nil, nil, nil, nil, nil, nil
end

local function findListingConfirmModal(): (GuiObject?, GuiObject?, GuiObject?, number?)
	local function scan(gui: ScreenGui): (GuiObject?, GuiObject?, GuiObject?, number?)
		if not gui or not gui.Parent or not gui.Enabled then return nil, nil, nil, nil end
		for _, root in ipairs(getPopupScanRoots(gui)) do
			local confirmBtn: GuiObject? = nil
			local cancelBtn: GuiObject? = nil
			local promptLbl: GuiObject? = nil
			local promptGems: number? = nil
			for _, d in ipairs(root:GetDescendants()) do
				if (d:IsA("TextButton") or d:IsA("TextLabel")) and d.Visible then
					local raw = d.Text
					if type(raw) == "string" and #raw >= 5 then
						local clean = stripRichText(raw)
						local low = clean:lower()
						if low == "confirm" and isActuallyVisible(d) then
							confirmBtn = d :: GuiObject
						elseif low == "cancel" and isActuallyVisible(d) then
							cancelBtn = d :: GuiObject
						elseif (low:find("are you sure you want to list", 1, true) or low:find("listing item", 1, true)) and isActuallyVisible(d) then
							promptLbl = d :: GuiObject
							local gStr = low:match("for%s+([%d%.,kmb]+)%s+gem") or low:match("for%s+([%d%.,kmb]+)")
							if gStr then promptGems = parseNumberAbbrev(gStr) end
						end
					end
				end
			end
			if confirmBtn and promptLbl then
				local m: Instance? = confirmBtn.Parent
				while m and m ~= gui do
					if promptLbl:IsDescendantOf(m) then
						return m :: GuiObject, confirmBtn, cancelBtn, promptGems
					end
					m = m.Parent
				end
			end
		end
		return nil, nil, nil, nil
	end

	local cached = S.cachedMpGui
	if cached and cached.Parent == PlayerGui and cached.Enabled then
		local m, cf, cn, g = scan(cached)
		if m then return m, cf, cn, g end
	end
	return nil, nil, nil, nil
end

local function getBigNotificationObj(): GuiObject?
	local cached = S.cachedBigNotif
	if cached and cached.Parent then
		return cached
	end
	if os.clock() - (S.cachedBigNotifAt or 0) < 2.0 then
		return nil
	end
	S.cachedBigNotifAt = os.clock()
	local lobby = PlayerGui:FindFirstChild("Lobby")
	if lobby then
		local bn = lobby:FindFirstChild("BigNotification", true)
		if bn and bn:IsA("GuiObject") then
			S.cachedBigNotif = bn
			return bn
		end
	end
	for _, gui in ipairs(PlayerGui:GetChildren()) do
		if gui:IsA("ScreenGui") and gui.Name ~= GUI_NAME and gui ~= lobby then
			local bn = gui:FindFirstChild("BigNotification", true)
			if bn and bn:IsA("GuiObject") then
				S.cachedBigNotif = bn
				return bn
			end
		end
	end
	return nil
end

local function findOkayPopup(): (GuiObject?, GuiObject?, string?, string?)
	local function classifyMsg(low: string): string
		if low:find("cooldown", 1, true) or low:find("slow down", 1, true)
			or low:find("try again", 1, true) or low:find("moment", 1, true)
			or low:find("please wait", 1, true) or low:find("wait", 1, true)
			or low:find("too fast", 1, true) or low:find("fast", 1, true)
			or low:find("quick", 1, true) or low:find("shortly", 1, true)
			or low:find("chill", 1, true) or low:find("rate", 1, true)
			or low:find("second", 1, true) or low:find("a bit", 1, true) then
			return "cooldown"
		end
		if low:find("already", 1, true) or low:find("listed", 1, true) or low:find("on sale", 1, true) then
			return "already_listed"
		end
		return "other"
	end

	-- 0. O(1) Direct match for TTD's BigNotifyHandler (BigNotification -> Buttons.OkButton.Btn)
	local bn = getBigNotificationObj()
	if bn and isActuallyVisible(bn) then
		local msgLbl = bn:FindFirstChild("NotificationMessage", true)
		local msgText = (msgLbl and msgLbl:IsA("TextLabel")) and stripRichText(msgLbl.Text) or "Notification"
		local msgLow = msgText:lower()
		local buttonsFrame = bn:FindFirstChild("Buttons")
		local yesFrame = buttonsFrame and buttonsFrame:FindFirstChild("YesButton")
		local isYesNoRemove = yesFrame and yesFrame:IsA("GuiObject") and yesFrame.Visible
			and (msgLow:find("remove", 1, true) or msgLow:find("unlist", 1, true) or msgLow:find("take off", 1, true) or msgLow:find("sale", 1, true))
		if not isYesNoRemove then
			local okBtn: GuiObject? = nil
			if buttonsFrame then
				for _, name in ipairs({ "OkButton", "YesButton", "Button1" }) do
					local f = buttonsFrame:FindFirstChild(name)
					if f and f:IsA("GuiObject") and f.Visible then
						local b = f:FindFirstChild("Btn") or f:FindFirstChildWhichIsA("GuiButton") or f
						if b and b:IsA("GuiObject") then
							okBtn = b
							break
						end
					end
				end
				if not okBtn then
					for _, child in ipairs(buttonsFrame:GetChildren()) do
						if child:IsA("GuiObject") and child.Visible then
							local b = child:FindFirstChild("Btn") or child:FindFirstChildWhichIsA("GuiButton") or child
							if b and b:IsA("GuiObject") then
								okBtn = b
								break
							end
						end
					end
				end
			end
			if not okBtn then
				okBtn = bn:FindFirstChildWhichIsA("GuiButton", true) :: GuiObject?
			end
			if okBtn then
				return bn, okBtn, msgText, classifyMsg(msgLow)
			end
		end
	end

	local function scanRoot(root: Instance, stopAt: Instance): (GuiObject?, GuiObject?, string?, string?)
		local okBtn: GuiObject? = nil
		local msgText: string? = nil
		local bestKind = "other"
		for _, d in ipairs(root:GetDescendants()) do
			if (d:IsA("TextButton") or d:IsA("TextLabel")) and d.Visible then
				local raw = d.Text
				if type(raw) == "string" and #raw >= 2 and #raw <= 140 then
					local clean = stripRichText(raw)
					local low = clean:lower()
					if (low == "okay!" or low == "okay" or low == "ok" or low == "got it") and isActuallyVisible(d) then
						okBtn = d :: GuiObject
					elseif #clean >= 4 and isActuallyVisible(d) then
						local k = classifyMsg(low)
						if k ~= "other" or low:find("hey!", 1, true) or low:find("error", 1, true)
							or low:find("oops", 1, true) or low:find("sorry", 1, true)
							or low:find("can't", 1, true) or low:find("cannot", 1, true) then
							msgText = clean
							bestKind = k
						elseif not msgText and low ~= "confirm" and low ~= "cancel" and low ~= "sell unit" then
							msgText = clean
						end
					end
				end
			end
		end
		if okBtn and msgText then
			local p: Instance? = okBtn.Parent
			while p and p ~= stopAt do
				if p:IsA("GuiObject") and p.AbsoluteSize.X > 150 and p.AbsoluteSize.Y > 85 then
					return p :: GuiObject, okBtn, msgText, bestKind
				end
				p = p.Parent
			end
			if okBtn:IsA("GuiObject") then
				return okBtn :: GuiObject, okBtn, msgText, bestKind
			end
		end
		return nil, nil, nil, nil
	end

	local cached = S.cachedMpGui
	if cached and cached.Parent == PlayerGui and cached.Enabled then
		for _, root in ipairs(getPopupScanRoots(cached)) do
			local p, b, m, k = scanRoot(root, cached)
			if p then return p, b, m, k end
		end
	end
	for _, gui in ipairs(PlayerGui:GetChildren()) do
		if gui:IsA("ScreenGui") and gui.Name ~= GUI_NAME and gui ~= cached and gui.Enabled then
			local p, b, m, k = scanRoot(gui, gui)
			if p then return p, b, m, k end
		end
	end
	return nil, nil, nil, nil
end

local function closeAuctionFrameIfOpen()
	if not S.framework then return end
	pcall(function()
		local gfm = S.framework:WaitForModule("GuiFramesManager")
		local mgr = gfm and gfm:WaitForManager("UIFramesManager")
		if mgr and type(mgr.IsFrameOpen) == "function" and mgr:IsFrameOpen("Auction") then
			pcall(mgr.CloseFrame, mgr, "Auction")
		end
	end)
end

local ensureSellUnitsTabOpen: () -> (ScreenGui?, number?, number?)

local function reopenMarketplaceBoothIfNeeded(): ScreenGui?
	closeAuctionFrameIfOpen()
	local gui = findMarketplaceGui()
	if gui then return gui end
	-- Try native UIFramesManager first (BigNotify hides MarketplaceFrame temporarily)
	if S.framework then
		pcall(function()
			local gfm = S.framework:WaitForModule("GuiFramesManager")
			local mgr = gfm and gfm:WaitForManager("UIFramesManager")
			if mgr and type(mgr.OpenFrame) == "function" then
				pcall(mgr.OpenFrame, mgr, "MarketplaceFrame")
				pcall(mgr.OpenFrame, mgr, "Marketplace")
			end
		end)
		task.wait(0.15)
		gui = ensureSellUnitsTabOpen()
		if gui then return gui end
	end
	local lobby = PlayerGui:FindFirstChild("Lobby")
	local mpFrame = lobby and lobby:FindFirstChild("MarketplaceFrame")
	if lobby and lobby:IsA("ScreenGui") and lobby.Enabled and mpFrame and mpFrame:IsA("GuiObject") then
		mpFrame.Visible = true
		task.wait(0.15)
		gui = ensureSellUnitsTabOpen()
		if gui then return gui end
	end
	return nil
end

local function dismissOkayPopupIfAny(): (string?, string?)
	local firstMsg, firstKind = nil, nil
	for attempt = 1, 3 do
		local p, b, msg, kind = findOkayPopup()
		if not p or not b then break end
		if not firstMsg then
			firstMsg, firstKind = msg, kind
		end
		clickGuiObj(b, function() return findOkayPopup() == nil end, true, true)
		if findOkayPopup() ~= nil then
			local targetBtn: GuiButton? = b:IsA("GuiButton") and (b :: GuiButton) or b:FindFirstChildWhichIsA("GuiButton", true)
			if targetBtn then
				fireConnectionsOnSignal(targetBtn.Activated)
				fireConnectionsOnSignal(targetBtn.MouseButton1Click)
				if type(firesignal) == "function" then
					pcall(firesignal, targetBtn.Activated)
					pcall(firesignal, targetBtn.MouseButton1Click)
				end
			end
			if VirtualInputManager and b:IsA("GuiObject") and isActuallyVisible(b) and findOkayPopup() ~= nil then
				local sgP = b:FindFirstAncestorWhichIsA("ScreenGui")
				local insetY = (sgP and sgP.IgnoreGuiInset) and 0 or GuiService:GetGuiInset().Y
				local cx = b.AbsolutePosition.X + b.AbsoluteSize.X * 0.5
				local cy = b.AbsolutePosition.Y + b.AbsoluteSize.Y * 0.5 + insetY
				if not isPointInOwnHud(cx, cy) then
					pcall(function()
						VirtualInputManager:SendMouseMoveEvent(cx, cy, game)
						task.wait(0.03)
						VirtualInputManager:SendMouseButtonEvent(cx, cy, 0, true, game, 1)
						task.wait(0.04)
						VirtualInputManager:SendMouseButtonEvent(cx, cy, 0, false, game, 1)
					end)
				end
			end
		end
		task.wait(0.14)
	end
	return firstMsg, firstKind
end

local function findSellUnitModal(preferredName: string?): (GuiObject?, TextBox?, GuiObject?, GuiObject?, number?, string?, boolean?, boolean?)
	local cached = S.cachedMpGui
	if cached and cached.Parent == PlayerGui and cached.Enabled then
		local m, b, p, c, lv, un, ms, md = scanGuiForSellUnitModal(cached, preferredName)
		if m then return m, b, p, c, lv, un, ms, md end
	end
	return nil, nil, nil, nil, nil, nil, nil, nil
end

local function scanGuiForMarketplace(gui: ScreenGui): (GuiObject?, GuiObject?)
	if not gui or not gui.Parent or not gui.Enabled then return nil, nil end
	local sellTabBtn: GuiObject? = nil
	local yourUnitsLbl: GuiObject? = nil
	local forSaleLbl: GuiObject? = nil
	local scanRoot = getMarketplaceRoot(gui)
	for _, d in ipairs(scanRoot:GetDescendants()) do
		if (d:IsA("TextButton") or d:IsA("TextLabel")) and d.Visible then
			local raw = d.Text
			if type(raw) == "string" and #raw >= 8 and #raw <= 32 then
				local t = stripRichText(raw):lower()
				if t == "sell units" then
					if isActuallyVisible(d) then sellTabBtn = d :: GuiObject end
				elseif t == "your units" then
					if isActuallyVisible(d) then yourUnitsLbl = d :: GuiObject end
				elseif t:find("your units for sale", 1, true) then
					if isActuallyVisible(d) then forSaleLbl = d :: GuiObject end
				end
			end
		end
	end
	if sellTabBtn or (yourUnitsLbl and forSaleLbl) then
		return sellTabBtn, forSaleLbl
	end
	return nil, nil
end

findMarketplaceGui = function(): (ScreenGui?, GuiObject?, GuiObject?)
	local lobby = PlayerGui:FindFirstChild("Lobby")
	local mpFrame = lobby and lobby:FindFirstChild("MarketplaceFrame")
	if lobby and lobby:IsA("ScreenGui") and mpFrame and mpFrame:IsA("GuiObject") then
		S.cachedMpGui = lobby
		S.cachedMpRoot = mpFrame
		if not lobby.Enabled or not mpFrame.Visible then
			return nil, nil, nil
		end
		local sBtn, fsLbl = scanGuiForMarketplace(lobby)
		if sBtn or fsLbl then
			return lobby, sBtn, fsLbl
		end
	end

	local cached = S.cachedMpGui
	if cached and cached.Parent == PlayerGui then
		if cached.Enabled then
			local sBtn, fsLbl = scanGuiForMarketplace(cached)
			if sBtn or fsLbl then
				return cached, sBtn, fsLbl
			end
		end
		if os.clock() - (S.lastFullGuiScanAt or 0) < 4.0 then
			return nil, nil, nil
		end
	end
	S.lastFullGuiScanAt = os.clock()
	for _, gui in ipairs(PlayerGui:GetChildren()) do
		if gui:IsA("ScreenGui") and gui.Name ~= GUI_NAME and gui.Enabled and gui ~= cached then
			local sBtn, fsLbl = scanGuiForMarketplace(gui)
			if sBtn or fsLbl then
				S.cachedMpGui = gui
				return gui, sBtn, fsLbl
			end
		end
	end
	return nil, nil, nil
end

local function getBoothSlotsFromUI(gui: ScreenGui?): (number?, number?)
	if not gui then return nil, nil end
	local cached = S.cachedSlotLabel
	if cached and cached.Parent and cached:IsDescendantOf(gui) and isActuallyVisible(cached) then
		local t = stripRichText(cached.Text)
		local u, m = t:match("^(%d+)%s*/%s*(%d+)$")
		if u and m then
			local used, maxS = tonumber(u), tonumber(m)
			if used and maxS and maxS >= 1 and maxS <= 50 then
				return used, maxS
			end
		end
	end
	local scanRoot = getMarketplaceRoot(gui)
	for _, d in ipairs(scanRoot:GetDescendants()) do
		if d:IsA("TextLabel") and d.Visible then
			local raw = d.Text
			if type(raw) == "string" and #raw >= 3 and #raw <= 10 and isActuallyVisible(d) then
				local t = stripRichText(raw)
				local u, m = t:match("^(%d+)%s*/%s*(%d+)$")
				if u and m then
					local used, maxS = tonumber(u), tonumber(m)
					if used and maxS and maxS >= 1 and maxS <= 50 then
						S.cachedSlotLabel = d
						return used, maxS
					end
				end
			end
		end
	end
	return nil, nil
end

ensureSellUnitsTabOpen = function(): (ScreenGui?, number?, number?)
	closeAuctionFrameIfOpen()
	local gui, sellTabBtn, forSaleLbl = findMarketplaceGui()
	if not gui then return nil, nil, nil end
	if not forSaleLbl and sellTabBtn then
		clickGuiObj(sellTabBtn, function()
			local _, _, fs = findMarketplaceGui()
			return fs ~= nil
		end)
		task.wait(0.2)
		gui, _, forSaleLbl = findMarketplaceGui()
	end
	local u, m = getBoothSlotsFromUI(gui)
	if u and m then
		S.listedCount = u
		S.listedMaxSlots = m
	end
	return gui, u, m
end

local function hasUnsafeRobuxOrLockText(inst: Instance): boolean
	for _, d in ipairs(inst:GetDescendants()) do
		if (d:IsA("TextLabel") or d:IsA("TextButton")) and d.Visible then
			local t = stripRichText(d.Text):lower()
			if t:find("robux", 1, true) or t:find("r$", 1, true)
				or t:find("row 1", 1, true) or t:find("row 2", 1, true)
				or t:find("row 3", 1, true) or t:find("row 4", 1, true) or t:find("row 5", 1, true) then
				return true
			end
		end
	end
	if inst:IsA("TextLabel") or inst:IsA("TextButton") then
		local t = stripRichText((inst :: TextLabel).Text):lower()
		if t:find("robux", 1, true) or t:find("r$", 1, true) then
			return true
		end
	end
	return false
end

local function findLeftUnitsScrollerAndSearch(gui: ScreenGui): (ScrollingFrame?, TextBox?)
	local yourUnitsLbl: GuiObject? = nil
	local forSaleLbl: GuiObject? = nil
	local searchBox: TextBox? = nil
	local scanRoot = getMarketplaceRoot(gui)

	for _, d in ipairs(scanRoot:GetDescendants()) do
		if (d:IsA("TextLabel") or d:IsA("TextButton")) and d.Visible then
			local raw = d.Text
			if type(raw) == "string" and #raw >= 8 and #raw <= 32 and isActuallyVisible(d) then
				local t = stripRichText(raw):lower()
				if t == "your units" then
					yourUnitsLbl = d :: GuiObject
				elseif t:find("your units for sale", 1, true) then
					forSaleLbl = d :: GuiObject
				end
			end
		elseif d:IsA("TextBox") and d.Visible and isActuallyVisible(d) then
			local ph = stripRichText(d.PlaceholderText):lower()
			local nm = d.Name:lower()
			if ph:find("search", 1, true) or nm:find("search", 1, true) then
				searchBox = d
			end
		end
	end

	local scroller: ScrollingFrame? = nil
	local bestScore = -1e9
	local splitX = forSaleLbl and forSaleLbl.AbsolutePosition.X
		or (yourUnitsLbl and (yourUnitsLbl.AbsolutePosition.X + yourUnitsLbl.AbsoluteSize.X + 80))
		or (gui.AbsoluteSize.X * 0.45)

	for _, d in ipairs(scanRoot:GetDescendants()) do
		if d:IsA("ScrollingFrame") and d.Visible and isActuallyVisible(d) then
			local cx = d.AbsolutePosition.X + d.AbsoluteSize.X * 0.5
			local area = d.AbsoluteSize.X * d.AbsoluteSize.Y
			if area > 10000 and cx < splitX and not hasUnsafeRobuxOrLockText(d) then
				local score = area
				if searchBox then
					local sCx = searchBox.AbsolutePosition.X + searchBox.AbsoluteSize.X * 0.5
					score -= math.abs(cx - sCx) * 200
				end
				if yourUnitsLbl then
					local yCx = yourUnitsLbl.AbsolutePosition.X + yourUnitsLbl.AbsoluteSize.X * 0.5
					score -= math.abs(cx - yCx) * 200
				end
				if score > bestScore then
					bestScore = score
					scroller = d
				end
			end
		end
	end
	return scroller, searchBox
end

local function getCardClickTargets(scroller: ScrollingFrame): { GuiObject }
	local out: { GuiObject } = {}
	local seen: { [Instance]: boolean } = {}
	local function hasCardAncestorInList(inst: Instance): boolean
		local p = inst.Parent
		while p and p ~= scroller do
			if seen[p] then return true end
			p = p.Parent
		end
		return false
	end

	-- Pass 1: Strict nearly-square GuiButtons inside left Your Units scroller (excludes wide 131x44 Robux buttons)
	for _, d in ipairs(scroller:GetDescendants()) do
		if d:IsA("GuiButton") and isActuallyVisible(d) then
			local sx, sy = d.AbsoluteSize.X, d.AbsoluteSize.Y
			if sx >= 44 and sx <= 155 and sy >= 44 and sy <= 155 and math.abs(sx - sy) <= 24
				and not hasCardAncestorInList(d) and not hasUnsafeRobuxOrLockText(d) then
				seen[d] = true
				table.insert(out, d)
			end
		end
	end
	-- Pass 2: Nearly-square Frame/ImageLabel cards if no square GuiButtons exist
	if #out == 0 then
		for _, d in ipairs(scroller:GetDescendants()) do
			if (d:IsA("Frame") or d:IsA("ImageLabel")) and isActuallyVisible(d) then
				local sx, sy = d.AbsoluteSize.X, d.AbsoluteSize.Y
				if sx >= 48 and sx <= 155 and sy >= 48 and sy <= 155 and math.abs(sx - sy) <= 24
					and not hasCardAncestorInList(d) and not hasUnsafeRobuxOrLockText(d) then
					seen[d] = true
					table.insert(out, d :: GuiObject)
				end
			end
		end
	end

	table.sort(out, function(a, b)
		if math.abs(a.AbsolutePosition.Y - b.AbsolutePosition.Y) > 12 then
			return a.AbsolutePosition.Y < b.AbsolutePosition.Y
		end
		return a.AbsolutePosition.X < b.AbsolutePosition.X
	end)
	return out
end

local function serverPriceKey(name: string?, shiny: boolean?, duped: boolean?): string
	return normUnitName(name) .. "|" .. (shiny and "S" or "R") .. "|" .. (duped and "D" or "N")
end

local function getCachedServerLow(name: string?, shiny: boolean?, duped: boolean?): number?
	local key = serverPriceKey(name, shiny, duped)
	local e = S.serverLowestCache[key]
	if e and (os.clock() - e.updatedAt) <= 95 and e.price > 0 then
		return e.price
	end
	return nil
end

local function getOwnListingPriceInfo(name: string?, shiny: boolean?, duped: boolean?): (number?, { [number]: number }, number)
	local targetKey = serverPriceKey(name, shiny, duped)
	local minOwn: number? = nil
	local priceCounts: { [number]: number } = {}
	local totalOwn = 0
	for _, meta in pairs(S.listingMeta) do
		if serverPriceKey(meta.name, meta.shiny, meta.duped) == targetKey and (meta.curPrice or 0) > 0 then
			local p = meta.curPrice
			totalOwn += 1
			priceCounts[p] = (priceCounts[p] or 0) + 1
			if not minOwn or p < minOwn then
				minOwn = p
			end
		end
	end
	local rec = S.recentOwnSubmitted[targetKey]
	if rec and (os.clock() - rec.at) <= 180 and rec.price > 0 then
		if not priceCounts[rec.price] then
			priceCounts[rec.price] = 1
			totalOwn += 1
		end
		if not minOwn or rec.price < minOwn then
			minOwn = rec.price
		end
	end
	return minOwn, priceCounts, totalOwn
end

local function computeQuickPriceForModal(unit: any, lowestVal: number?): number
	local mult = tonumber(CONFIG.PriceMultiplier) or 0.90
	local flat = tonumber(CONFIG.UndercutFlat) or 500
	local minP = tonumber(CONFIG.MinPrice) or 10
	local sitePriceNow, _, _, liveDem = computeListingPrice(tostring(unit.itemId or ""), tostring(unit.rarity or ""), unit.shiny == true, unit.duped == true, unit.name)
	local effDemand = liveDem or unit.demand
	local isLowDemand = CONFIG.LowDemandEnabled and effDemand ~= nil and effDemand >= 0 and effDemand <= (tonumber(CONFIG.LowDemandMax) or 2)
	local lowDemMult = tonumber(CONFIG.LowDemandMultiplier) or 0.5
	local marketTarget = math.max(minP, (sitePriceNow > 0) and sitePriceNow or (unit.price or minP))
	local cachedComp = getCachedServerLow(unit.name, unit.shiny, unit.duped)
	local ownMin, _ownCounts = getOwnListingPriceInfo(unit.name, unit.shiny, unit.duped)

	local serverLow = lowestVal
	local serverIsOwnOnly = false
	if serverLow and serverLow > 0 then
		-- TTD's Current Lowest Price includes our own booth listings.
		-- Never subtract 500 against our own minimum price unless Buy Units confirmed a strictly cheaper seller.
		if ownMin and serverLow >= ownMin then
			if cachedComp and cachedComp < ownMin then
				serverLow = cachedComp
			else
				serverIsOwnOnly = true
			end
		end
	else
		serverLow = cachedComp
	end
	local chosen: number = marketTarget

	-- Match our own active min listing if no cheaper competitor exists; otherwise undercut competitor (after website bait-price verification)
	if serverLow and serverLow > 0 then
		if serverIsOwnOnly and ownMin then
			chosen = unit.duped and math.min(ownMin, marketTarget) or ownMin
		elseif CONFIG.PriceMode == "beat_lowest" or serverLow < marketTarget then
			local isBait, freshTarget = verifySuspiciousServerPrice(unit.itemId, unit.rarity, unit.shiny, unit.duped, unit.name, marketTarget, serverLow)
			if freshTarget > 0 then
				marketTarget = freshTarget
			end
			if isBait then
				logMsg(string.format("[BAIT] %s %s < VVX (%s) -> цена с сайта %s",
					tostring(unit.name), formatCompact(serverLow), formatCompact(marketTarget), formatCompact(marketTarget)))
				chosen = marketTarget
			else
				local p: number
				if CONFIG.UndercutMode == "flat_500" then
					local dropAmt = (serverLow > (flat + minP)) and flat or (serverLow > 100 and 50 or 10)
					p = math.max(minP, serverLow - dropAmt)
				else
					p = math.floor(serverLow * mult)
					if p >= serverLow then p = serverLow - 1 end
					if serverLow >= 1000 and p >= 100 then
						p = math.floor(p / 10) * 10
						if p >= serverLow then p = serverLow - 10 end
					end
					p = math.max(minP, p)
				end

				if unit.duped then
					-- Duped unit must never be listed above VaultedValuesX Duped market price
					chosen = math.min(p, marketTarget)
				elseif unit.shiny and (unit.marketBase or 0) > 0 and serverLow < math.floor((unit.marketBase :: number) * 0.25) then
					-- Guard Shiny unit if server lowest only reflects cheap Regular copy
					chosen = marketTarget
				else
					-- Never list OVER VaultedValuesX fair/low-demand market price because of an overpriced troll server listing
					chosen = (marketTarget > 0) and math.min(p, marketTarget) or p
				end
				if isLowDemand and not ownMin then
					local halfSrv = math.max(minP, roundNaturalPrice(serverLow * lowDemMult, minP))
					chosen = math.min(chosen, marketTarget, halfSrv)
					logMsg(string.format("[LOW] %s (%.1f/10): цена %s Gems", tostring(unit.name), tonumber(effDemand) or 0, formatCompact(chosen)))
				end
			end
		end
	elseif ownMin and ownMin > 0 then
		-- Server lowest temporarily missing/N/A: keep consistent with our existing booth price
		chosen = unit.duped and math.min(ownMin, marketTarget) or ownMin
	else
		-- Unit is NOT listed on this server at all -> fetch fresh price directly from vaultedvaluesx.com & list at site value (or 50% if low demand)
		local nowC = os.clock()
		if (S.vvxSource ~= "live" or (nowC - (S.lastVvxSyncAt or 0)) > 180) and (nowC - (S.lastSiteFetchNoServerAt or 0)) >= 20 then
			S.lastSiteFetchNoServerAt = nowC
			fetchVaultedLivePrices(false)
		end
		local _, siteBase, siteSrc, siteDem = computeListingPrice(tostring(unit.itemId or ""), tostring(unit.rarity or ""), unit.shiny == true, unit.duped == true, unit.name)
		local demNow = siteDem or effDemand
		local lowDemNow = CONFIG.LowDemandEnabled and demNow ~= nil and demNow >= 0 and demNow <= (tonumber(CONFIG.LowDemandMax) or 2)
		if siteBase > 0 then
			local multSite = lowDemNow and lowDemMult or 1.0
			chosen = math.max(minP, roundNaturalPrice(siteBase * multSite, minP))
			logMsg(string.format("[%s] %s: цена с сайта %s Gems (%s)",
				lowDemNow and "1/10" or "VVX", tostring(unit.name), formatCompact(chosen), tostring(siteSrc)))
		end
	end

	-- Duplicate copies of the exact same unit must never list higher than our own lowest active listing
	if ownMin and ownMin > 0 then
		chosen = math.min(chosen, ownMin)
	end

	local ov = unit and unit.uid and S.priceOverrideByUid[unit.uid] or nil
	if ov and ov.expiresAt > os.clock() and ov.price > 0 then
		if ov.exact then
			return math.max(minP, ov.price)
		end
		-- When re-listing cheaper (competitor -500 or stale drop), honor the reduced price
		return math.max(minP, math.min(chosen, ov.price))
	end
	return chosen
end

local function closeAllBlockingModals(maxWait: number?): boolean
	local closedOkay = false
	local deadline = os.clock() + (maxWait or 0.85)
	while os.clock() < deadline and not RUN.cancelled do
		local okP = findOkayPopup()
		if okP then
			dismissOkayPopupIfAny()
			closedOkay = true
			task.wait(0.05)
			continue
		end
		local cfM, _, cfCancel = findListingConfirmModal()
		if cfM and cfCancel then
			clickGuiObj(cfCancel, function() return findListingConfirmModal() == nil end, true, true)
			task.wait(0.06)
			continue
		end
		local suM, _, _, suCancel = findSellUnitModal()
		if suM and suCancel then
			clickGuiObj(suCancel, function() return findSellUnitModal() == nil end, true, true)
			task.wait(0.06)
			continue
		end
		break
	end
	return closedOkay
end

local function cardsSignature(cards: { GuiObject }): string
	if #cards == 0 then return "0" end
	local parts = { tostring(#cards) }
	for i = 1, math.min(4, #cards) do
		local c = cards[i]
		table.insert(parts, string.format("%s:%.0f,%.0f", c.Name, c.AbsolutePosition.X, c.AbsolutePosition.Y))
	end
	return table.concat(parts, "|")
end

local function waitForSearchSettle(scroller: ScrollingFrame, prevSig: string): { GuiObject }
	local t0 = os.clock()
	local lastSig = prevSig
	local stableTicks = 0
	local cards = getCardClickTargets(scroller)
	while os.clock() - t0 < 0.85 and not RUN.cancelled do
		task.wait(0.08)
		cards = getCardClickTargets(scroller)
		local sig = cardsSignature(cards)
		local elapsed = os.clock() - t0
		if sig ~= lastSig then
			lastSig = sig
			stableTicks = 0
		else
			stableTicks += 1
			if (sig ~= prevSig and stableTicks >= 2) or (elapsed >= 0.34 and stableTicks >= 2) then
				break
			end
		end
	end
	return cards
end

local function isCardLockedOrKnownMismatch(card: GuiObject, unit: any): boolean
	local known = S.cardKnownName[card]
	if known and unit.name and normUnitName(known) ~= normUnitName(unit.name) then
		return true
	end
	if unit.itemId and card.Name ~= "" and PRICES[card.Name] and card.Name ~= unit.itemId then
		return true
	end
	local cw = math.max(1, card.AbsoluteSize.X)
	local ch = math.max(1, card.AbsoluteSize.Y)
	for _, d in ipairs(card:GetDescendants()) do
		if (d:IsA("ImageLabel") or d:IsA("ImageButton")) and d.Visible then
			local dw, dh = d.AbsoluteSize.X, d.AbsoluteSize.Y
			if dw >= cw * 0.24 and dh >= ch * 0.24 and dw <= cw * 1.15 then
				local nm = d.Name:lower()
				if nm:find("cross", 1, true) or nm:find("listed", 1, true) or nm:find("onsale", 1, true)
					or nm:find("unavailable", 1, true) or nm:find("lock", 1, true) or nm == "x" then
					return true
				end
				local c = d.ImageColor3
				if c and c.R > 0.72 and c.G < 0.35 and c.B < 0.35 and d.Image ~= "" then
					return true
				end
			end
		elseif (d:IsA("TextLabel") or d:IsA("TextButton")) and d.Visible then
			local txt = stripRichText(d.Text)
			local low = txt:lower()
			if low:find("listed", 1, true) or low:find("on sale", 1, true)
				or low:find("selling", 1, true) or low:find("locked", 1, true)
				or low:find("equipped", 1, true) then
				return true
			end
			if #txt >= 4 then
				local baseLow = low:gsub("^shiny%s+", "")
				local match = PRICES_BY_LOWER_NAME[low] or PRICES_BY_LOWER_NAME[baseLow]
				if match and unit.name and normUnitName(match.info.n) ~= normUnitName(unit.name) then
					return true
				end
			end
		end
	end
	return false
end

local function listSingleUnitViaUI(unit: any): (boolean, string)
	local hadOkayPopup = closeAllBlockingModals(0.70)

	local gui, usedBefore = ensureSellUnitsTabOpen()
	if not gui and hadOkayPopup then
		reopenMarketplaceBoothIfNeeded()
		gui, usedBefore = ensureSellUnitsTabOpen()
	end
	if not gui then
		return false, "Open the Booth (Buy/Sell Units window) first"
	end
	local u0, m0 = getBoothSlotsFromUI(gui)
	if u0 and m0 and u0 >= m0 then
		return false, string.format("Booth full (%d/%d)", u0, m0)
	end
	usedBefore = u0 or S.listedCount

	local scroller, searchBox = findLeftUnitsScrollerAndSearch(gui)
	if not scroller then
		return false, "Your Units list not found in Sell Units UI"
	end

	-- Re-type Search cleanly when unit name changes OR when >16 unfiltered cards remain
	local initialCards = getCardClickTargets(scroller)
	if searchBox and unit.name and unit.name ~= "" then
		local needSearch = normUnitName(searchBox.Text) ~= normUnitName(unit.name)
		if not needSearch and #initialCards > 16 then
			-- Guard: TTD occasionally keeps previous cards if Search didn't re-apply after modal/booth reopen
			needSearch = true
		end
		if needSearch then
			S.skipCardRefs = {}
			pcall(function() scroller.CanvasPosition = Vector2.new(0, 0) end)
			local prevSig = cardsSignature(initialCards)
			setBoxText(searchBox, unit.name)
			waitForSearchSettle(scroller, prevSig)
		end
	end

	local cards = getCardClickTargets(scroller)
	if #cards == 0 then
		-- Newly returned/loaded inventory after unlist or server join may need brief UI settle + re-search
		task.wait(0.45)
		if searchBox and unit.name and unit.name ~= "" then
			pcall(function() scroller.CanvasPosition = Vector2.new(0, 0) end)
			setBoxText(searchBox, unit.name)
			waitForSearchSettle(scroller, "")
		end
		cards = getCardClickTargets(scroller)
		if #cards == 0 then
			return false, "Card not visible in Your Units (" .. tostring(unit.name) .. ")"
		end
	end

	local function cardMatchScore(card: GuiObject): number
		local score = 0
		local targetNorm = normUnitName(unit.name)
		local known = S.cardKnownName[card]
		if known then
			if normUnitName(known) == targetNorm then return 120 end
			return -100
		end
		if unit.itemId and card.Name == unit.itemId then score = 100 end
		local okAttr, attrs = pcall(function() return card:GetAttributes() end)
		if okAttr and type(attrs) == "table" then
			for _, v in pairs(attrs) do
				if type(v) == "string" and v ~= "" then
					if v == unit.itemId or normUnitName(v) == targetNorm then
						return 100
					end
				end
			end
		end
		for _, d in ipairs(card:GetDescendants()) do
			if (d:IsA("TextLabel") or d:IsA("TextButton")) and d.Visible then
				local txt = stripRichText(d.Text)
				if #txt >= 4 then
					local dn = normUnitName(txt)
					if dn == targetNorm then
						return 95
					elseif targetNorm ~= "" and dn:find(targetNorm, 1, true) then
						score = math.max(score, 40)
					end
				end
			end
		end
		return score
	end

	local function ensureCardInViewport(sc: ScrollingFrame, card: GuiObject)
		pcall(function()
			local viewTop = sc.AbsolutePosition.Y
			local viewBot = viewTop + sc.AbsoluteSize.Y
			local cTop = card.AbsolutePosition.Y
			local cBot = cTop + card.AbsoluteSize.Y
			if cTop < viewTop + 4 or cBot > viewBot - 4 then
				local curY = sc.CanvasPosition.Y
				local targetY = math.max(0, curY + (cTop - viewTop) - math.max(0, (sc.AbsoluteSize.Y - card.AbsoluteSize.Y) * 0.5))
				sc.CanvasPosition = Vector2.new(sc.CanvasPosition.X, targetY)
				task.wait(0.05)
			end
		end)
	end

	local orderPos = 1
	local function buildTryOrder()
		local maxIdx = math.min(#cards, 30)
		local snap = S.lastCardsSnapshot[unit.name]
		local preferredStart = 1
		if snap and #cards == snap.count and snap.usedIdx >= 1 and snap.usedIdx < maxIdx then
			preferredStart = snap.usedIdx + 1
		end
		local scoredIdx = {}
		for k = 1, maxIdx do
			local c = cards[k]
			local sc = cardMatchScore(c)
			local relOrder = (k >= preferredStart) and (k - preferredStart) or (maxIdx + k)
			table.insert(scoredIdx, { idx = k, score = sc, rel = relOrder })
		end
		table.sort(scoredIdx, function(a, b)
			if a.score ~= b.score then return a.score > b.score end
			return a.rel < b.rel
		end)
		local outOrd = {}
		for _, it in ipairs(scoredIdx) do
			table.insert(outOrd, it.idx)
		end
		return outOrd
	end

	local tryOrder = buildTryOrder()

	local function handleCooldownWait(msgText: string)
		CONFIG.PostListCooldown = math.min(4.0, (tonumber(CONFIG.PostListCooldown) or 2.2) + 0.5)
		logMsg(string.format("[CD] %s -> OK, waiting %.1fs...", tostring(msgText), CONFIG.PostListCooldown))
		closeAllBlockingModals(0.50)
		local w = 0
		while w < CONFIG.PostListCooldown and not RUN.cancelled do
			task.wait(0.20)
			w += 0.20
		end
		reopenMarketplaceBoothIfNeeded()
		gui = ensureSellUnitsTabOpen() or gui
		local newSc, newSb = findLeftUnitsScrollerAndSearch(gui)
		if newSc then
			scroller = newSc
			pcall(function() scroller.CanvasPosition = Vector2.new(0, 0) end)
			if newSb and unit.name and unit.name ~= "" then
				local prevSig = cardsSignature(getCardClickTargets(scroller))
				setBoxText(newSb, unit.name)
				waitForSearchSettle(scroller, prevSig)
			end
			cards = getCardClickTargets(scroller)
			tryOrder = buildTryOrder()
			orderPos = 1
		end
	end

	local function refreshAfterAlreadyListedPopup()
		reopenMarketplaceBoothIfNeeded()
		gui = ensureSellUnitsTabOpen() or gui
		if gui then
			local sc, sb = findLeftUnitsScrollerAndSearch(gui)
			if sc then
				scroller = sc
				pcall(function() scroller.CanvasPosition = Vector2.new(0, 0) end)
				if sb and unit.name and normUnitName(sb.Text) ~= normUnitName(unit.name) then
					local prevSig = cardsSignature(getCardClickTargets(scroller))
					setBoxText(sb, unit.name)
					waitForSearchSettle(scroller, prevSig)
				end
				cards = getCardClickTargets(scroller)
				tryOrder = buildTryOrder()
			end
		end
	end

	local cdRetries = 0
	local priceRetries = 0
	while orderPos <= #tryOrder do
		if RUN.cancelled then break end
		local cardIdx = tryOrder[orderPos]
		local card = cards[cardIdx]

		if not card or S.skipCardRefs[card] == unit.name or isCardLockedOrKnownMismatch(card, unit) then
			orderPos += 1
			continue
		end

		closeAllBlockingModals(0.35)
		ensureCardInViewport(scroller, card)

		local openedModal, priceBox, putBtn, cancelBtn, lowestVal, modalName, modalShiny, modalDuped = nil, nil, nil, nil, nil, nil, nil, nil
		local okOpen = clickGuiObj(card, function()
			return findSellUnitModal(unit.name) ~= nil or findOkayPopup() ~= nil
		end, false, true)

		local okMsg, okKind = dismissOkayPopupIfAny()
		if okMsg then
			if okKind == "cooldown" and cdRetries < 3 then
				cdRetries += 1
				handleCooldownWait(okMsg)
				continue -- retry SAME card without advancing
			end
			S.skipCardRefs[card] = unit.name
			refreshAfterAlreadyListedPopup()
			orderPos += 1
			continue
		end

		if okOpen then
			-- Allow SellUnitModal tween & text labels to settle completely before reading/typing
			task.wait(0.14)
			openedModal, priceBox, putBtn, cancelBtn, lowestVal, modalName, modalShiny, modalDuped = findSellUnitModal(unit.name)
			if openedModal and lowestVal == nil then
				for _ = 1, 2 do
					task.wait(0.06)
					local m3, b3, p3, c3, lv3, mn3, ms3, md3 = findSellUnitModal(unit.name)
					if m3 then
						openedModal, priceBox, putBtn, cancelBtn, modalName, modalShiny, modalDuped = m3, b3, p3, c3, mn3, ms3, md3
						if lv3 ~= nil then
							lowestVal = lv3
							break
						end
					end
				end
			end
		end
		if not openedModal or not priceBox or not putBtn then
			local diag = string.format("cards=%d #%d %s %.0fx%.0f", #cards, cardIdx, card.ClassName, card.AbsoluteSize.X, card.AbsoluteSize.Y)
			return false, "Could not open modal for " .. tostring(unit.name) .. " [" .. diag .. "]"
		end

		-- Strict identity guard: cache mismatch and close ONLY if modal explicitly matched a DIFFERENT known unit name
		if modalName and unit.name and normUnitName(modalName) ~= normUnitName(unit.name) then
			local baseModalLow = stripRichText(modalName):lower():gsub("^shiny%s+", "")
			if PRICES_BY_LOWER_NAME[baseModalLow] then
				S.cardKnownName[card] = modalName
				S.skipCardRefs[card] = unit.name
				logMsg(string.format("[FIND] %s != %s (next card)", tostring(modalName), tostring(unit.name)))
				if cancelBtn then
					clickGuiObj(cancelBtn, function() return findSellUnitModal(unit.name) == nil end, true, true)
				end
				closeAllBlockingModals(0.45)
				orderPos += 1
				continue
			end
		end

		local realShiny = (modalShiny == true) or (unit.shiny == true)
		local realDuped = (modalDuped == true) or (unit.duped == true)
		local effectiveUnit = unit
		local activeName = modalName or unit.name
		if modalName or (realShiny ~= unit.shiny) or (realDuped ~= unit.duped) then
			local baseLow = stripRichText(activeName):lower():gsub("^shiny%s+", "")
			local matched = PRICES_BY_LOWER_NAME[baseLow]
			local rId = matched and matched.id or unit.itemId
			local rRarity = matched and matched.info.r or unit.rarity
			local rName = matched and matched.info.n or activeName
			local modalPrice, modalBase, _, modalDem = computeListingPrice(rId, rRarity, realShiny, realDuped, rName)
			if isUnitTrashOrIlliquid(modalBase, modalPrice, modalDem) then
				S.skipCardRefs[card] = unit.name
				if cancelBtn then clickGuiObj(cancelBtn, function() return findSellUnitModal(unit.name) == nil end, true, true) end
				closeAllBlockingModals(0.40)
				return false, "Skipped trash/illiquid unit (" .. rName .. ")"
			end
			effectiveUnit = {
				uid = unit.uid,
				category = unit.category,
				itemId = rId,
				name = rName,
				rarity = rRarity,
				shiny = realShiny,
				duped = realDuped,
				price = modalPrice,
				marketBase = modalBase,
				demand = modalDem,
			}
		end

		refreshCurrencyStats()
		local targetPrice = computeQuickPriceForModal(effectiveUnit, lowestVal)
		local confModal, confBtn, confCancel, confGems = nil, nil, nil, nil
		local modalPopupMsg, modalPopupKind = nil, nil

		-- Retry price entry + Put on Sale INSIDE the already-open SellUnitModal before ever cancelling
		for putTry = 1, 2 do
			local curM, curBox, curPut, curCancel = findSellUnitModal(unit.name)
			if curM and curBox and curPut then
				priceBox, putBtn, cancelBtn = curBox, curPut, curCancel or cancelBtn
			end

			setBoxText(priceBox, tostring(targetPrice), true)
			task.wait(0.05)
			local textNum = parseNumberAbbrev(priceBox.Text)
			local phNum = parseNumberAbbrev(priceBox.PlaceholderText)
			if textNum ~= targetPrice and phNum ~= targetPrice then
				pcall(function()
					priceBox.Text = tostring(targetPrice)
					priceBox:CaptureFocus()
				end)
				task.wait(0.04)
				pcall(function() priceBox.Text = tostring(targetPrice) end)
				pcall(function() priceBox:ReleaseFocus(true) end)
				task.wait(0.05)
				textNum = parseNumberAbbrev(priceBox.Text)
				phNum = parseNumberAbbrev(priceBox.PlaceholderText)
				if phNum ~= targetPrice and textNum ~= targetPrice then
					pcall(function() priceBox.Text = tostring(targetPrice) end)
					fireConnectionsOnSignal(priceBox.FocusLost, true)
					task.wait(0.05)
					textNum = parseNumberAbbrev(priceBox.Text)
					phNum = parseNumberAbbrev(priceBox.PlaceholderText)
				end
			end

			if (not textNum or textNum <= 0) and (not phNum or phNum <= 0) then
				if putTry == 1 then
					task.wait(0.08)
					continue
				end
				if cancelBtn then clickGuiObj(cancelBtn, function() return findSellUnitModal(unit.name) == nil end, true, true) end
				return false, "Price stayed 0 in Sell For box (" .. activeName .. ")"
			end

			-- Ensure Sell For box has cleanly released focus before clicking Put on Sale so it never fires empty FocusLost
			pcall(function()
				GuiService.SelectedObject = nil
				local okIsF, isFNow = pcall(function() return priceBox:IsFocused() end)
				if okIsF and isFNow then
					priceBox:ReleaseFocus(false)
				end
			end)
			local okPut = clickGuiObj(putBtn, function()
				return findSellUnitModal(unit.name) == nil or findListingConfirmModal() ~= nil or findOkayPopup() ~= nil
			end, true, true)
			modalPopupMsg, modalPopupKind = dismissOkayPopupIfAny()
			if modalPopupMsg then break end

			local confDeadline = os.clock() + 1.35
			local retriedPut = false
			while os.clock() < confDeadline and not RUN.cancelled do
				if findOkayPopup() then break end
				confModal, confBtn, confCancel, confGems = findListingConfirmModal()
				if confModal then break end
				if not retriedPut and not okPut and os.clock() > (confDeadline - 0.80) then
					retriedPut = true
					local _, _, curPut2 = findSellUnitModal(unit.name)
					if curPut2 then
						clickGuiObj(curPut2, function()
							return findSellUnitModal(unit.name) == nil or findListingConfirmModal() ~= nil or findOkayPopup() ~= nil
						end, true, true)
					end
				end
				task.wait(0.08)
			end

			modalPopupMsg, modalPopupKind = dismissOkayPopupIfAny()
			if modalPopupMsg or confModal then break end

			-- If SellUnitModal stayed open and Confirm showed neither popup nor prompt, retry once in-place
			if findSellUnitModal(unit.name) ~= nil and putTry == 1 then
				logMsg("[RETRY] Confirm didn't open for " .. activeName .. ", re-typing price...")
				task.wait(0.10)
				continue
			end
		end

		if modalPopupMsg then
			if modalPopupKind == "cooldown" and cdRetries < 3 then
				cdRetries += 1
				handleCooldownWait(modalPopupMsg)
				continue
			end
			S.skipCardRefs[card] = unit.name
			refreshAfterAlreadyListedPopup()
			orderPos += 1
			continue
		end

		if not confModal and findSellUnitModal(unit.name) ~= nil then
			if cancelBtn then clickGuiObj(cancelBtn, function() return findSellUnitModal(unit.name) == nil end, true, true) end
			closeAllBlockingModals(0.45)
			return false, "Put on Sale did not open Confirm for " .. activeName
		end

		if confModal and confBtn then
			if confGems ~= nil and (confGems <= 0 or confGems < math.floor(targetPrice * 0.5)) then
				if confCancel then
					clickGuiObj(confCancel, function() return findListingConfirmModal() == nil end, true, true)
				end
				if priceRetries < 2 then
					priceRetries += 1
					closeAllBlockingModals(0.35)
					task.wait(0.12)
					continue -- retry typing price on the SAME unit instead of jumping to another!
				end
				return false, string.format("Safety Cancel: prompt showed %s gems (wanted %s)", tostring(confGems), formatCompact(targetPrice))
			end
			clickGuiObj(confBtn, function() return findListingConfirmModal() == nil or findOkayPopup() ~= nil end, true, true)
			task.wait(0.12)
		end

		local afterConfirmMsg, afterConfirmKind = dismissOkayPopupIfAny()
		if afterConfirmMsg then
			if afterConfirmKind == "cooldown" and cdRetries < 3 then
				cdRetries += 1
				handleCooldownWait(afterConfirmMsg)
				continue
			end
			S.skipCardRefs[card] = unit.name
			refreshAfterAlreadyListedPopup()
			orderPos += 1
			continue
		end

		-- Wait up to 2.2s until transaction completes OR BigNotification error appears
		local deadline = os.clock() + 2.20
		local confirmedSlot = false
		while os.clock() < deadline and not RUN.cancelled do
			if findOkayPopup() then break end
			local curGui = findMarketplaceGui()
			local uNow, mNow = curGui and getBoothSlotsFromUI(curGui)
			if uNow and mNow then
				S.listedCount = uNow
				S.listedMaxSlots = mNow
			end
			local listedNow = unit.uid and getListedUidSet(getReplicaData())[unit.uid] == true
			local modalsGone = (findListingConfirmModal() == nil and findSellUnitModal() == nil)
			if modalsGone and ((uNow and uNow > usedBefore) or listedNow) then
				confirmedSlot = true
				break
			end
			-- If MarketplaceFrame disappeared without slot confirmation, BigNotify likely fired right behind it -> give 0.25s to catch it
			if not curGui and modalsGone and not confirmedSlot then
				task.wait(0.18)
				if findOkayPopup() then break end
			end
			task.wait(0.08)
		end

		local postMsg, postKind = dismissOkayPopupIfAny()
		if postMsg then
			if postKind == "cooldown" and cdRetries < 3 then
				cdRetries += 1
				handleCooldownWait(postMsg)
				continue
			end
			S.skipCardRefs[card] = unit.name
			refreshAfterAlreadyListedPopup()
			orderPos += 1
			continue
		end

		closeAllBlockingModals(0.45)
		-- Ensure booth UI stays visible for the next unit if a transient popup hid it
		if not findMarketplaceGui() then
			reopenMarketplaceBoothIfNeeded()
		end
		if unit and unit.uid then
			S.priceOverrideByUid[unit.uid] = nil
		end
		S.skipCardRefs[card] = unit.name
		S.lastCardsSnapshot[unit.name] = { count = #cards, usedIdx = cardIdx }
		local subKey = serverPriceKey(activeName, realShiny, realDuped)
		local prevSub = S.recentOwnSubmitted[subKey]
		local minSubPrice = (prevSub and (os.clock() - prevSub.at) <= 180 and prevSub.price > 0)
			and math.min(prevSub.price, targetPrice)
			or targetPrice
		S.recentOwnSubmitted[subKey] = {
			price = minSubPrice,
			at = os.clock(),
		}

		local tagNote = (realShiny and " ★" or "") .. (realDuped and " [DUPED]" or "")
		local lowNote = lowestVal and ("lowest=" .. formatCompact(lowestVal)) or "lowest=N/A"
		if confirmedSlot then
			return true, string.format("%s%s -> Listed %s Gems (%s)", activeName, tagNote, formatCompact(targetPrice), lowNote)
		end
		return true, string.format("%s%s -> Submitted %s Gems (%s)", activeName, tagNote, formatCompact(targetPrice), lowNote)
	end
	return false, "Skipped (" .. tostring(unit.name) .. ": no matching un-listed copy)"
end

-- ============================================================================
-- STALE LISTING UNLIST & AUTO PRICE DROP (Your Units For Sale right panel)
-- ============================================================================
local function findRemoveConfirmModal(): (GuiObject?, GuiObject?, GuiObject?)
	-- Check BigNotification Yes/No confirmation first (MUST verify it's a remove/unlist prompt, NEVER a Buy/Spend prompt!)
	local bn = getBigNotificationObj()
	if bn and isActuallyVisible(bn) then
		local buttonsFrame = bn:FindFirstChild("Buttons")
		local yesFrame = buttonsFrame and buttonsFrame:FindFirstChild("YesButton")
		if yesFrame and yesFrame:IsA("GuiObject") and yesFrame.Visible then
			local hasRemoveText = false
			local hasSpendOrBuyText = false
			for _, d in ipairs(bn:GetDescendants()) do
				if (d:IsA("TextLabel") or d:IsA("TextButton")) and d.Visible and (not buttonsFrame or not d:IsDescendantOf(buttonsFrame)) then
					local low = stripRichText(d.Text):lower()
					if #low >= 2 then
						if low:find("buy", 1, true) or low:find("purchase", 1, true) or low:find("spend", 1, true)
							or low:find("bid", 1, true) or low:find("unlock", 1, true) or low:find("robux", 1, true)
							or low:find("gift", 1, true) or low:find("crate", 1, true) or low:find("auction", 1, true)
							or low:find("trade in", 1, true) then
							hasSpendOrBuyText = true
						end
						if low:find("remove", 1, true) or low:find("unlist", 1, true) or low:find("take off", 1, true)
							or low:find("off sale", 1, true) or low:find("from sale", 1, true) or low:find("stop selling", 1, true)
							or low:find("cancel listing", 1, true) then
							hasRemoveText = true
						end
					end
				end
			end
			if hasRemoveText and not hasSpendOrBuyText then
				local yesBtn = (yesFrame:FindFirstChild("Btn") or yesFrame:FindFirstChildWhichIsA("GuiButton") or yesFrame) :: GuiObject
				local noFrame = buttonsFrame:FindFirstChild("NoButton")
				local noBtn = (noFrame and (noFrame:FindFirstChild("Btn") or noFrame:FindFirstChildWhichIsA("GuiButton") or noFrame)) :: GuiObject?
				return bn, yesBtn, noBtn
			end
			return nil, nil, nil
		end
	end

	local function scan(gui: ScreenGui): (GuiObject?, GuiObject?, GuiObject?)
		if not gui or not gui.Parent or not gui.Enabled then return nil, nil, nil end
		for _, root in ipairs(getPopupScanRoots(gui)) do
			local yesBtn: GuiObject? = nil
			local cancelBtn: GuiObject? = nil
			local hasListingPrompt = false
			local hasSpendOrBuyText = false
			local hasRemovePrompt = false
			for _, d in ipairs(root:GetDescendants()) do
				if (d:IsA("TextButton") or d:IsA("TextLabel")) and d.Visible then
					local clean = stripRichText(d.Text)
					local low = clean:lower()
					if low:find("are you sure you want to list", 1, true) or low:find("listing item", 1, true) then
						hasListingPrompt = true
					elseif low:find("buy", 1, true) or low:find("purchase", 1, true) or low:find("spend", 1, true)
						or low:find("bid", 1, true) or low:find("unlock", 1, true) or low:find("robux", 1, true)
						or low:find("gift", 1, true) or low:find("crate", 1, true) or low:find("auction", 1, true) then
						hasSpendOrBuyText = true
					elseif (low:find("remove", 1, true) or low:find("take off", 1, true) or low:find("unlist", 1, true)
						or low:find("off sale", 1, true) or low:find("from sale", 1, true)
						or low:find("cancel listing", 1, true) or low:find("stop selling", 1, true)) and isActuallyVisible(d) then
						hasRemovePrompt = true
					end
					if (low == "remove" or low == "confirm" or low == "yes" or low == "take off" or low == "unlist") and isActuallyVisible(d) then
						if not yesBtn then yesBtn = d :: GuiObject end
					elseif (low == "cancel" or low == "no") and isActuallyVisible(d) then
						cancelBtn = d :: GuiObject
					end
				end
			end
			if not hasListingPrompt and not hasSpendOrBuyText and yesBtn and hasRemovePrompt then
				local p: Instance? = yesBtn.Parent
				while p and p ~= gui do
					if p:IsA("GuiObject") and p.AbsoluteSize.X > 160 and p.AbsoluteSize.Y > 95 then
						return p :: GuiObject, yesBtn, cancelBtn
					end
					p = p.Parent
				end
			end
		end
		return nil, nil, nil
	end

	local cached = S.cachedMpGui
	if cached and cached.Parent == PlayerGui and cached.Enabled then
		local m, y, c = scan(cached)
		if m then return m, y, c end
	end
	return nil, nil, nil
end

local function findRightForSaleSlotTargets(gui: ScreenGui): ({ { obj: GuiObject, btn: GuiObject?, price: number? } }, ScrollingFrame?)
	local forSaleLbl: GuiObject? = nil
	local yourUnitsLbl: GuiObject? = nil
	local scanRoot = getMarketplaceRoot(gui)
	for _, d in ipairs(scanRoot:GetDescendants()) do
		if (d:IsA("TextLabel") or d:IsA("TextButton")) and d.Visible then
			local raw = d.Text
			if type(raw) == "string" and #raw >= 8 and #raw <= 32 and isActuallyVisible(d) then
				local t = stripRichText(raw):lower()
				if t == "your units" then
					yourUnitsLbl = d :: GuiObject
				elseif t:find("your units for sale", 1, true) then
					forSaleLbl = d :: GuiObject
				end
			end
		end
	end

	-- Strictly require "Your Units For Sale" to be visible so Buy Units cards can NEVER be clicked as booth slots!
	if not forSaleLbl or not isActuallyVisible(forSaleLbl) then
		return {}, nil
	end

	local splitX = forSaleLbl.AbsolutePosition.X - 24
	local minY = forSaleLbl.AbsolutePosition.Y + forSaleLbl.AbsoluteSize.Y * 0.5

	local forSaleScroller: ScrollingFrame? = nil
	for _, d in ipairs(scanRoot:GetDescendants()) do
		if d:IsA("ScrollingFrame") and d.Visible and isActuallyVisible(d) then
			local cx = d.AbsolutePosition.X + d.AbsoluteSize.X * 0.5
			if cx >= splitX and (d.AbsoluteSize.X * d.AbsoluteSize.Y) > 12000 then
				forSaleScroller = d
				break
			end
		end
	end

	local searchContainer: Instance = forSaleScroller or scanRoot
	local candidates: { { obj: GuiObject, btn: GuiObject?, price: number?, y: number, x: number } } = {}
	local seen: { [Instance]: boolean } = {}
	for _, d in ipairs(searchContainer:GetDescendants()) do
		if (d:IsA("GuiButton") or d:IsA("Frame")) and isActuallyVisible(d) then
			local sx, sy = d.AbsoluteSize.X, d.AbsoluteSize.Y
			local px, py = d.AbsolutePosition.X, d.AbsolutePosition.Y
			if px >= splitX and py >= minY and sx >= 30 and sx <= 220 and sy >= 38 and sy <= 240 then
				local foundPrice = 0
				local blockedSlot = false
				local rmBtn: GuiObject? = nil
				local bestRmScore = -1e9
				for _, sub in ipairs(d:GetDescendants()) do
					if sub:IsA("GuiButton") and isActuallyVisible(sub) then
						local bName = sub.Name:lower()
						local bSx, bSy = sub.AbsoluteSize.X, sub.AbsoluteSize.Y
						local sc = 0
						if bName:find("remove", 1, true) or bName:find("cancel", 1, true) or bName:find("close", 1, true) or bName == "x" then
							sc += 500
						end
						if sub.AbsolutePosition.X >= px + sx * 0.45 and sub.AbsolutePosition.Y <= py + sy * 0.45 then
							sc += 200
						end
						if bSx >= 14 and bSx <= 48 and bSy >= 14 and bSy <= 48 then
							sc += 100
						end
						if sc > bestRmScore then
							bestRmScore = sc
							rmBtn = sub :: GuiObject
						end
					elseif (sub:IsA("TextLabel") or sub:IsA("TextButton")) and sub.Visible then
						local t = stripRichText(sub.Text)
						local low = t:lower()
						if low == "free" or low == "vip" or low == "premium" or low == "extra row"
							or low:find("robux", 1, true) or low:find("r$", 1, true)
							or low:find("row ", 1, true) or low:find("locked", 1, true) then
							blockedSlot = true
							break
						end
						if low ~= "n/a" and not low:find("/", 1, true) and not low:find("lv", 1, true) then
							local p = parseNumberAbbrev(t)
							if p and p > 0 then
								-- Prefer lower price tag label or largest Gem price on card (avoid small Lv/x1 badges)
								local isBottomTag = (sub.AbsolutePosition.Y >= py + sy * 0.52)
								if isBottomTag or p > foundPrice then
									foundPrice = p
								end
							end
						end
					end
				end
				if not blockedSlot and foundPrice > 0 then
					local pSeen = false
					local anc = d.Parent
					while anc and anc ~= searchContainer do
						if seen[anc] then pSeen = true break end
						anc = anc.Parent
					end
					if not pSeen then
						seen[d] = true
						table.insert(candidates, { obj = d :: GuiObject, btn = rmBtn or (d :: GuiObject), price = foundPrice, y = py, x = px })
					end
				end
			end
		end
	end

	table.sort(candidates, function(a, b)
		if math.abs(a.y - b.y) > 16 then return a.y < b.y end
		return a.x < b.x
	end)
	local out = {}
	for _, c in ipairs(candidates) do
		table.insert(out, { obj = c.obj, btn = c.btn, price = c.price })
	end
	return out, forSaleScroller
end

local function unlistSingleSlotViaUI(gui: ScreenGui, meta: any): (boolean, boolean)
	local cdRetries = 0
	for scrollPass = 0, 2 do
		if RUN.cancelled then break end
		local okMsg, okKind = dismissOkayPopupIfAny()
		if okMsg then
			if okKind == "cooldown" and cdRetries < 4 then
				cdRetries += 1
				local cd = math.min(4.0, (tonumber(CONFIG.PostUnlistCooldown) or 2.4) + 0.4)
				CONFIG.PostUnlistCooldown = cd
				logMsg(string.format("[CD] %s -> OK, waiting %.1fs...", tostring(okMsg), cd))
				task.wait(cd)
			end
			gui = reopenMarketplaceBoothIfNeeded() or gui
		end
		closeAllBlockingModals(0.55)

		local sGui = ensureSellUnitsTabOpen()
		if sGui then gui = sGui end
		local _, _, fsCheck = findMarketplaceGui()
		if not fsCheck then
			gui = reopenMarketplaceBoothIfNeeded() or gui
			sGui = ensureSellUnitsTabOpen()
			if sGui then gui = sGui end
			_, _, fsCheck = findMarketplaceGui()
			if not fsCheck then return false, cdRetries > 0 end
		end

		local targets, forSaleScroller = findRightForSaleSlotTargets(gui)
		if scrollPass > 0 and forSaleScroller then
			pcall(function()
				local maxY = math.max(0, forSaleScroller.AbsoluteCanvasSize.Y - forSaleScroller.AbsoluteWindowSize.Y)
				if maxY > 10 then
					local wantY = (scrollPass == 1) and math.min(maxY, 180) or maxY
					forSaleScroller.CanvasPosition = Vector2.new(0, wantY)
				end
			end)
			task.wait(0.10)
			targets = findRightForSaleSlotTargets(gui)
		elseif scrollPass == 0 and forSaleScroller and forSaleScroller.CanvasPosition.Y > 5 then
			pcall(function() forSaleScroller.CanvasPosition = Vector2.new(0, 0) end)
			task.wait(0.08)
			targets = findRightForSaleSlotTargets(gui)
		end

		if #targets > 0 then
			-- Sort targets by closeness to meta.curPrice so we try exact match first, then fallback
			local ordered = {}
			for _, t in ipairs(targets) do table.insert(ordered, t) end
			table.sort(ordered, function(a, b)
				local da = a.price and math.abs(a.price - meta.curPrice) or 1e15
				local db = b.price and math.abs(b.price - meta.curPrice) or 1e15
				return da < db
			end)

			for tryIdx = 1, math.min(2, #ordered) do
				if RUN.cancelled then break end
				if not getListedUidSet(getReplicaData())[meta.uid] then
					return true, false
				end
				local cand = ordered[tryIdx]
				local clickTarget = cand.btn or cand.obj
				clickGuiObj(clickTarget, function()
					local stillListed = getListedUidSet(getReplicaData())[meta.uid] == true
					return (not stillListed) or (findRemoveConfirmModal() ~= nil) or (findOkayPopup() ~= nil)
				end, true, true)

				local rmDeadline = os.clock() + 1.10
				while os.clock() < rmDeadline and not RUN.cancelled do
					if not getListedUidSet(getReplicaData())[meta.uid] then
						S.recentOwnSubmitted[serverPriceKey(meta.name, meta.shiny, meta.duped)] = nil
						return true, false
					end
					local pMsg, pKind = dismissOkayPopupIfAny()
					if pMsg then
						if pKind == "cooldown" and cdRetries < 3 then
							cdRetries += 1
							local cd = math.min(4.0, (tonumber(CONFIG.PostListCooldown) or 2.4) + 0.4)
							CONFIG.PostListCooldown = cd
							logMsg(string.format("[CD] %s -> OK, waiting %.1fs...", tostring(pMsg), cd))
							task.wait(cd)
							gui = reopenMarketplaceBoothIfNeeded() or gui
							break
						end
					end
					local rmModal, rmYes = findRemoveConfirmModal()
					if rmModal and rmYes then
						clickGuiObj(rmYes, function() return findRemoveConfirmModal() == nil end, true, true)
						task.wait(0.10)
						break
					end
					task.wait(0.08)
				end

				local waitOff = os.clock() + 1.60
				while os.clock() < waitOff and not RUN.cancelled do
					if not getListedUidSet(getReplicaData())[meta.uid] then
						S.recentOwnSubmitted[serverPriceKey(meta.name, meta.shiny, meta.duped)] = nil
						return true, false
					end
					local pMsg, pKind = dismissOkayPopupIfAny()
					if pMsg then
						if pKind == "cooldown" then
							cdRetries += 1
							local cd = math.min(4.0, (tonumber(CONFIG.PostListCooldown) or 2.4) + 0.4)
							CONFIG.PostListCooldown = cd
							logMsg(string.format("[CD] %s -> OK, waiting %.1fs...", tostring(pMsg), cd))
							task.wait(cd)
							gui = reopenMarketplaceBoothIfNeeded() or gui
							break
						end
					end
					task.wait(0.08)
				end
			end
		end
	end
	return false, cdRetries > 0
end

local function findBuyUnitsTabAndSearch(gui: ScreenGui): (GuiObject?, TextBox?, ScrollingFrame?)
	local buyBtn: GuiObject? = nil
	local searchBox: TextBox? = nil
	local fallbackBox: TextBox? = nil
	local scroller: ScrollingFrame? = nil
	local scanRoot = getMarketplaceRoot(gui)
	local bestArea = 0
	for _, d in ipairs(scanRoot:GetDescendants()) do
		if (d:IsA("TextButton") or d:IsA("TextLabel")) and d.Visible then
			local raw = d.Text
			if type(raw) == "string" and #raw >= 8 and #raw <= 20 and isActuallyVisible(d) then
				if stripRichText(raw):lower() == "buy units" then
					buyBtn = d :: GuiObject
				end
			end
		elseif d:IsA("TextBox") and d.Visible and isActuallyVisible(d) then
			local ph = stripRichText(d.PlaceholderText):lower()
			local nm = d.Name:lower()
			if ph:find("search", 1, true) or nm:find("search", 1, true) then
				searchBox = d
			elseif not fallbackBox and d.AbsoluteSize.X >= 80 then
				fallbackBox = d
			end
		elseif d:IsA("ScrollingFrame") and d.Visible and isActuallyVisible(d) then
			local area = d.AbsoluteSize.X * d.AbsoluteSize.Y
			if area > bestArea then
				bestArea = area
				scroller = d
			end
		end
	end
	return buyBtn, searchBox or fallbackBox, scroller
end

local function scanBuyUnitsServerPrices(gui: ScreenGui, forceScan: boolean?): number
	if S.busyListing or S.repricingBusy or RUN.cancelled then return 0 end
	if not forceScan and os.clock() - (S.lastServerScanAt or 0) < (tonumber(CONFIG.ServerScanIntervalSec) or 20) then
		return 0
	end
	local queries: { [string]: { name: string, shiny: boolean, duped: boolean, ourMinPrice: number, ourCounts: { [number]: number }, totalOwn: number } } = {}
	local qCount = 0
	for _, meta in pairs(S.listingMeta) do
		if meta.name and meta.name ~= "" and (meta.curPrice or 0) > 0 and meta.name ~= tostring(meta.uid) then
			local k = serverPriceKey(meta.name, meta.shiny, meta.duped)
			local q = queries[k]
			if not q then
				q = { name = meta.name, shiny = meta.shiny, duped = meta.duped, ourMinPrice = meta.curPrice, ourCounts = {}, totalOwn = 0 }
				queries[k] = q
				qCount += 1
			elseif meta.curPrice < q.ourMinPrice then
				q.ourMinPrice = meta.curPrice
			end
			q.totalOwn += 1
			q.ourCounts[meta.curPrice] = (q.ourCounts[meta.curPrice] or 0) + 1
		end
	end
	if qCount == 0 then
		if forceScan then logMsg("[5M] Нет распознанных лотов для проверки") end
		return 0
	end
	S.lastServerScanAt = os.clock()

	local buyBtn = findBuyUnitsTabAndSearch(gui)
	if buyBtn then
		clickGuiObj(buyBtn, function()
			local _, _, fs = findMarketplaceGui()
			return fs == nil
		end, true, true)
		task.wait(0.32)
	end

	local myNameLow = LocalPlayer.Name:lower()
	local myDispLow = (LocalPlayer.DisplayName or ""):lower()
	local updated = 0

	local curGui = findMarketplaceGui() or gui
	local _, searchBox, scroller = findBuyUnitsTabAndSearch(curGui)
	if scroller then
		for k, q in pairs(queries) do
			if RUN.cancelled or not findMarketplaceGui() then break end
			local rec = S.recentOwnSubmitted[k]
			if rec and (os.clock() - rec.at) <= 20 and rec.price > 0 then
				if rec.price < q.ourMinPrice then q.ourMinPrice = rec.price end
				if not q.ourCounts[rec.price] then q.ourCounts[rec.price] = 1 end
			end
			pcall(function() scroller.CanvasPosition = Vector2.new(0, 0) end)
			if searchBox then
				setBoxText(searchBox, q.name)
				task.wait(0.45)
			end

			local minSrv: number? = nil
			local seenByPrice: { [number]: number } = {}
			local sawAnyOwnerLabel = false
			local hasCompAtOwn = false
			local wantNorm = normUnitName(q.name)
			local siteTarget = computeListingPrice("", "", q.shiny, q.duped, q.name)
			local matchedCards: { [Instance]: boolean } = {}
			local function hasMatchedAnc(inst: Instance): boolean
				local p = inst.Parent
				while p and p ~= scroller do
					if matchedCards[p] then return true end
					p = p.Parent
				end
				return false
			end

			for _, card in ipairs(scroller:GetDescendants()) do
				if (card:IsA("Frame") or card:IsA("GuiButton")) and isActuallyVisible(card) and not hasMatchedAnc(card) then
					local sx, sy = card.AbsoluteSize.X, card.AbsoluteSize.Y
					if sx >= 45 and sx <= 580 and sy >= 45 and sy <= 580 then
						local isOwnCard = false
						local cardShiny, cardDuped = false, false
						local matchesName = false
						local hasBuyOrSeeMore = false
						local stockCount = 0
						local cardPrice = 0

						for _, sub in ipairs(card:GetDescendants()) do
							if (sub:IsA("TextLabel") or sub:IsA("TextButton")) and sub.Visible then
								local txt = stripRichText(sub.Text)
								local low = txt:lower()
								if (myNameLow ~= "" and low:find(myNameLow, 1, true))
									or (myDispLow ~= "" and myDispLow ~= myNameLow and low:find(myDispLow, 1, true))
									or low == "you" or low == "your" or low == "your booth" then
									isOwnCard = true
									sawAnyOwnerLabel = true
									break
								end
								if low == "buy" or low == "see more" then hasBuyOrSeeMore = true end
								if low:find("robux", 1, true) or low:find("r$", 1, true) then
									cardPrice = 0
									matchesName = false
									break
								end
								local stNum = low:match("stock%s*:%s*(%d+)")
								if stNum then
									stockCount = math.max(stockCount, tonumber(stNum) or 0)
								end
								if low == "duped" or low == "dupe" then cardDuped = true end
								if low == "shiny" or low:match("^shiny%s+") then cardShiny = true end
								if normUnitName(txt) == wantNorm then
									matchesName = true
								end
								local isPriceLabel = low:find("gem", 1, true)
									or (sub.AbsolutePosition.Y >= card.AbsolutePosition.Y + sy * 0.40)
								if isPriceLabel and low ~= "n/a"
									and not low:find("stock", 1, true)
									and not low:find("see more", 1, true)
									and not low:find("buy", 1, true)
									and not low:find("/", 1, true) and not low:find("lv", 1, true) and not low:find("%", 1, true)
									and not low:find("dps", 1, true) and not low:find("dmg", 1, true)
									and not low:find("cd", 1, true) and not low:find("range", 1, true)
									and not low:match("^x%d+") and not low:match("^#%d+") then
									local p = parseNumberAbbrev(txt)
									if p and p >= (tonumber(CONFIG.MinPrice) or 10) then
										if low:find("gem", 1, true) or p > cardPrice then
											cardPrice = p
										end
									end
								end
							end
						end

						if not isOwnCard and matchesName and cardPrice > 0 and cardShiny == q.shiny and cardDuped == q.duped then
							matchedCards[card] = true
							local isBait, updTarget = verifySuspiciousServerPrice("", "", q.shiny, q.duped, q.name, siteTarget, cardPrice)
							if updTarget > 0 then siteTarget = updTarget end
							if not isBait then
								seenByPrice[cardPrice] = (seenByPrice[cardPrice] or 0) + 1
								-- Grouped card (Buy + See More + Stock) ALWAYS shows the server's lowest price across all sellers!
								local isGroupedLowest = hasBuyOrSeeMore or stockCount > 0
								local ownAtPrice = q.ourCounts[cardPrice] or 0
								if cardPrice < q.ourMinPrice then
									if not minSrv or cardPrice < minSrv then
										minSrv = cardPrice
									end
								elseif isGroupedLowest and cardPrice == q.ourMinPrice and stockCount > q.totalOwn then
									hasCompAtOwn = true
								elseif cardPrice > q.ourMinPrice and not isGroupedLowest and seenByPrice[cardPrice] > ownAtPrice then
									if not minSrv or cardPrice < minSrv then
										minSrv = cardPrice
									end
								elseif cardPrice == q.ourMinPrice and (sawAnyOwnerLabel or seenByPrice[cardPrice] > ownAtPrice) then
									hasCompAtOwn = true
								end
							end
						end
					end
				end
			end

			if minSrv and minSrv > 0 and minSrv < q.ourMinPrice then
				S.serverLowestCache[k] = { price = minSrv, updatedAt = os.clock() }
				updated += 1
			elseif hasCompAtOwn or (seenByPrice[q.ourMinPrice] or 0) > (q.ourCounts[q.ourMinPrice] or 0) then
				S.serverLowestCache[k] = { price = q.ourMinPrice, updatedAt = os.clock(), competitorAtOwn = true }
				updated += 1
			else
				S.serverLowestCache[k] = nil
			end
		end
		if searchBox and stripRichText(searchBox.Text) ~= "" then
			setBoxText(searchBox, "")
		end
	end

	-- Return cleanly back to Sell Units tab
	ensureSellUnitsTabOpen()
	task.wait(0.18)
	return updated
end

local function repriceStaleListings(gui: ScreenGui, stepOverride: number?, forceExact: boolean?): number
	if S.repricingBusy or RUN.cancelled or (not forceExact and CONFIG.PriceMode ~= "beat_lowest") then return 0 end
	S.repricingBusy = true
	local okRun, countDropped = pcall(function()
		refreshCurrencyStats()
		local now = os.clock()
		local compFloorRatio = tonumber(CONFIG.CompMinFloorRatio) or 0.45
		local flatUndercut = tonumber(stepOverride) or tonumber(CONFIG.UndercutFlat) or 500
		local hardMin = math.max(tonumber(CONFIG.MinPrice) or 10, tonumber(CONFIG.TrashGemThreshold) or 1000)

		local due = {}
		for _, meta in pairs(S.listingMeta) do
			if not forceExact and (now - (meta.listedAt or now)) < 25 then
				continue
			end
			local key = serverPriceKey(meta.name, meta.shiny, meta.duped)
			local srvEntry = S.serverLowestCache[key]
			local srvLow = (srvEntry and (now - srvEntry.updatedAt) <= 95 and srvEntry.price > 0) and srvEntry.price or nil
			local compAtOwn = (srvEntry and srvEntry.competitorAtOwn == true) or false
			if srvLow and srvLow > 0 and (srvLow < meta.curPrice or (forceExact and compAtOwn and srvLow <= meta.curPrice)) then
				local isBait, freshTarget = verifySuspiciousServerPrice(meta.itemId, "", meta.shiny, meta.duped, meta.name, meta.startPrice, srvLow)
				if isBait then
					S.serverLowestCache[key] = nil
					continue
				end
				local compFloor = math.max(hardMin, roundNaturalPrice(math.max(meta.startPrice, freshTarget) * compFloorRatio, hardMin))
				local refLow = math.min(meta.curPrice, srvLow)
				local stepAmt = (refLow > (flatUndercut + compFloor)) and flatUndercut or (refLow > 100 and 50 or 10)
				local nextP = math.max(compFloor, refLow - stepAmt)
				if nextP < meta.curPrice then
					table.insert(due, {
						meta = meta,
						nextPrice = nextP,
						reason = string.format("SRV<%s (-%d)", formatCompact(meta.curPrice), flatUndercut),
						priority = 1,
					})
				end
			end
		end
		if #due == 0 then return 0 end

		table.sort(due, function(a, b)
			return a.meta.listedAt < b.meta.listedAt
		end)
		local dropped = 0
		for _, item in ipairs(due) do
			if RUN.cancelled then break end
			local hadMsg = dismissOkayPopupIfAny()
			if hadMsg then
				task.wait(tonumber(CONFIG.PostUnlistCooldown) or 1.9)
				gui = reopenMarketplaceBoothIfNeeded() or gui
			end
			local activeGui = findMarketplaceGui() or gui
			if not activeGui then break end

			local meta = item.meta
			local nextPrice = item.nextPrice
			if nextPrice < meta.curPrice then
				local okUnlist = unlistSingleSlotViaUI(activeGui, meta)
				if okUnlist then
					S.repriceHistory[meta.uid] = {
						startPrice = meta.startPrice,
						drops = meta.drops + 1,
					}
					S.priceOverrideByUid[meta.uid] = {
						price = nextPrice,
						expiresAt = os.clock() + 300,
						exact = forceExact == true,
					}
					dropped += 1
					logMsg(string.format("[%s] %s: %s -> %s Gems (relist)",
						item.reason, meta.name, formatCompact(meta.curPrice), formatCompact(nextPrice)))
					local cdWait = tonumber(CONFIG.PostUnlistCooldown) or 1.9
					local wt = 0
					while wt < cdWait and not RUN.cancelled do
						task.wait(math.min(0.25, cdWait - wt))
						wt += 0.25
					end
				end
			end
		end
		return dropped
	end)
	S.repricingBusy = false
	return (okRun and tonumber(countDropped)) or 0
end

local runAutoSellerLoop: (singlePassOnly: boolean?) -> ()

local function runServerReprice5m(isManual: boolean?)
	if S.reprice5mRunning or S.busyListing or S.unlistingAll or S.relistingAll or not S.ready or RUN.cancelled then
		return
	end
	S.reprice5mRunning = true
	local step = tonumber(CONFIG.AutoRepriceUndercut) or 100
	local interval = tonumber(CONFIG.AutoRepriceIntervalSec) or 300
	local okRun = pcall(function()
		refreshCurrencyStats()
		if next(S.listingMeta) == nil and S.listedCount <= 0 then
			if isManual then logMsg("[5M] Нет выставленных юнитов") end
			return
		end
		logMsg(string.format("[5M] Парсинг цен сервера (-%d💎)...", step))
		local mp = findMarketplaceGui()
		if not mp then
			mp = reopenMarketplaceBoothIfNeeded()
		end
		if not mp then
			logMsg("[5M] Подойди к стойке или открой Booth UI для перепарса")
			return
		end
		scanBuyUnitsServerPrices(mp, true)
		mp = findMarketplaceGui() or mp
		local dropped = repriceStaleListings(mp, step, true)
		if dropped > 0 then
			logMsg(string.format("[5M] Перевыставляю %d юн. на %d💎 дешевле сервера", dropped, step))
			S.running = true
			runAutoSellerLoop(true)
		else
			logMsg(string.format("[5M] Цены актуальны (ниже сервера или нет конкурентов)"))
		end
	end)
	if not okRun then
		logMsg("[5M] Ошибка цикла перепарса")
	end
	S.nextReprice5mAt = os.clock() + interval
	S.reprice5mRunning = false
	if updateUI then pcall(updateUI, true) end
end

local function unlistAllUnitsFromBooth(relistAfter: boolean?)
	if S.unlistingAll or S.relistingAll then
		S.unlistingAll = false
		S.relistingAll = false
		S.running = false
		logMsg(relistAfter and "[RELIST] Остановка перевыставления..." or "[UNLIST] Остановка снятия с продажи...")
		if updateUI then pcall(updateUI, true) end
		return
	end
	if not S.ready then
		logMsg(relistAfter and "[RELIST] Ожидание подключения MultiboxFramework..." or "[UNLIST] Ожидание подключения MultiboxFramework...")
		return
	end
	S.running = false
	S.manualRun = false
	S.unlistingAll = true
	S.relistingAll = relistAfter == true
	S.busyListing = true
	S.boothTriggeredThisVisit = true
	if relistAfter then
		CONFIG.Mode = "booth"
		S.serverLowestCache = {}
		S.priceOverrideByUid = {}
		S.repriceHistory = {}
		logMsg("[RELIST] Снимаю юнитов с продажи и перевыставляю под актуальный сервер...")
	end

	local completedCleanly = false
	pcall(function()
		local function recoverSellUnitsGui(): ScreenGui?
			for _ = 1, 6 do
				if not S.unlistingAll or RUN.cancelled then return nil end
				dismissOkayPopupIfAny()
				closeAllBlockingModals(0.30)
				local g = ensureSellUnitsTabOpen() or reopenMarketplaceBoothIfNeeded()
				if g then
					local _, _, fsVis = findMarketplaceGui()
					if fsVis then return g end
					ensureSellUnitsTabOpen()
					task.wait(0.12)
					g, _, fsVis = findMarketplaceGui()
					if g and fsVis then return g end
				end
				task.wait(0.25)
			end
			return nil
		end

		dismissOkayPopupIfAny()
		local gui = recoverSellUnitsGui()
		if not gui then
			logMsg("[UNLIST] Откройте окно стойки (Sell Units), чтобы снять лоты")
			return
		end

		refreshCurrencyStats()
		S.recentOwnSubmitted = {}
		local removedCount = 0
		local totalAttempts = 0
		local failStreak = 0
		while S.unlistingAll and not RUN.cancelled and totalAttempts < 90 do
			totalAttempts += 1
			refreshCurrencyStats()

			local remaining = {}
			for _, meta in pairs(S.listingMeta) do
				table.insert(remaining, meta)
			end
			table.sort(remaining, function(a, b) return (a.order or 0) < (b.order or 0) end)

			if #remaining == 0 then
				completedCleanly = S.unlistingAll and not RUN.cancelled
				break
			end

			local activeGui = recoverSellUnitsGui()
			if not activeGui then
				logMsg("[UNLIST] Окно стойки закрыто, останавливаюсь")
				break
			end

			S.unlistProgress = string.format("Снимаю... (ост. %d)", #remaining)
			if updateUI then pcall(updateUI, true) end

			local meta = remaining[1]
			local beforeListedTotal = #remaining
			local okRm, hitCd = unlistSingleSlotViaUI(activeGui, meta)
			if not okRm then
				activeGui = recoverSellUnitsGui() or activeGui
				-- Fallback: click first visible occupied right-side slot's (X) button directly
				local targets, scroller = findRightForSaleSlotTargets(activeGui)
				if #targets == 0 and scroller then
					pcall(function()
						local maxY = math.max(0, scroller.AbsoluteCanvasSize.Y - scroller.AbsoluteWindowSize.Y)
						scroller.CanvasPosition = Vector2.new(0, math.min(maxY, 180))
					end)
					task.wait(0.10)
					targets = findRightForSaleSlotTargets(activeGui)
				end
				if #targets > 0 then
					local beforeCount = S.listedCount
					local fbTarget = targets[1].btn or targets[1].obj
					clickGuiObj(fbTarget, function()
						return findRemoveConfirmModal() ~= nil or findOkayPopup() ~= nil
					end, true, true)
					local dLine = os.clock() + 1.0
					while os.clock() < dLine and S.unlistingAll and not RUN.cancelled do
						local rmM, rmY = findRemoveConfirmModal()
						if rmM and rmY then
							clickGuiObj(rmY, function() return findRemoveConfirmModal() == nil end, true, true)
							break
						end
						local _, pKind = dismissOkayPopupIfAny()
						if pKind then
							if pKind == "cooldown" then hitCd = true end
							break
						end
						task.wait(0.08)
					end
					local wOff = os.clock() + 1.4
					while os.clock() < wOff and S.unlistingAll and not RUN.cancelled do
						refreshCurrencyStats()
						if S.listedCount < beforeCount then
							okRm = true
							break
						end
						task.wait(0.10)
					end
				end
			end

			refreshCurrencyStats()
			if okRm or S.listedCount < beforeListedTotal then
				removedCount += 1
				failStreak = 0
				S.priceOverrideByUid[meta.uid] = nil
				logMsg(string.format("[UNLIST] Снят: %s (%s Gems)", meta.name, formatCompact(meta.curPrice)))
			else
				failStreak += 1
				logMsg(string.format("[UNLIST] Повтор снятия %s (попытка %d/8)...", meta.name, failStreak))
				if failStreak >= 8 then
					logMsg("[UNLIST] Не удалось снять лот после 8 попыток, останавливаюсь")
					break
				end
				task.wait(hitCd and 1.2 or 0.5)
			end

			local cdWait = tonumber(CONFIG.PostUnlistCooldown) or 1.9
			local wt = 0
			while wt < cdWait and S.unlistingAll and not RUN.cancelled do
				local step = math.min(0.25, cdWait - wt)
				task.wait(step)
				wt += step
			end
		end

		refreshCurrencyStats()
		auditInventory()
		logMsg(string.format("[UNLIST] Готово! Снято юнитов: %d | На продаже: %d", removedCount, S.listedCount))
		if S.listedCount == 0 and S.unlistingAll and not RUN.cancelled then
			completedCleanly = true
		end
	end)

	local shouldRelist = (relistAfter == true) and completedCleanly and S.relistingAll and not RUN.cancelled
	S.unlistingAll = false
	S.unlistProgress = ""
	S.busyListing = false
	S.boothTriggeredThisVisit = true
	if updateUI then pcall(updateUI, false) end

	if shouldRelist then
		S.serverLowestCache = {}
		S.recentOwnSubmitted = {}
		S.lastServerScanAt = os.clock()
		task.wait(0.8)
		if S.relistingAll and not RUN.cancelled then
			refreshCurrencyStats()
			auditInventory()
			logMsg("[RELIST] Выставляю юнитов заново под текущие цены сервера...")
			S.running = true
			pcall(runAutoSellerLoop, true)
		end
	end
	S.relistingAll = false
	if updateUI then pcall(updateUI, false) end
end

local function executeListUnit(unit: any): (boolean, string)
	if not S.ready or not S.patchOk then
		return false, "Framework or IsVaild guard not ready"
	end
	if CONFIG.Mode == "auction" then
		local okCall, okRes, errText = pcall(S.origInvoke, "Auction_List", unit.uid, unit.price, unit.category or "Troops", false)
		if not okCall then return false, tostring(okRes) end
		if okRes then return true, "Auction_List OK" end
		return false, tostring(errText or "Auction_List rejected")
	end
	return listSingleUnitViaUI(unit)
end

-- ============================================================================
-- SERVER AUTO-HOP TO LARGEST POPULATED PLAZA SERVER
-- ============================================================================
local function isServerOnCooldown(jobId: string, now: number): boolean
	if S.failedJobIds[jobId] then return true end
	local untilT = S.failedJobUntil[jobId]
	return untilT ~= nil and untilT > now
end

local function getPoorServerMap(): { [string]: number }
	local out: { [string]: number } = {}
	if type(readfile) ~= "function" or type(isfile) ~= "function" then return out end
	pcall(function()
		if not isfile(CONFIG.PoorServersFile) then return end
		local dec = HttpService:JSONDecode(readfile(CONFIG.PoorServersFile))
		if type(dec) ~= "table" then return end
		local now = os.time()
		for jid, ts in pairs(dec) do
			if type(jid) == "string" and tonumber(ts) and (now - (tonumber(ts) :: number)) <= 720 then
				out[jid] = tonumber(ts) :: number
			end
		end
	end)
	return out
end

local function markPoorServer(jobId: string, isPoor: boolean)
	if type(jobId) ~= "string" or jobId == "" then return end
	if type(writefile) ~= "function" then return end
	pcall(function()
		local map = getPoorServerMap()
		if isPoor then
			map[jobId] = os.time()
		else
			map[jobId] = nil
		end
		writefile(CONFIG.PoorServersFile, HttpService:JSONEncode(map))
	end)
end

local function clearPoorServersCache()
	if type(writefile) == "function" then
		pcall(writefile, CONFIG.PoorServersFile, "{}")
	end
end

local function parseNametagGemsFromBillboard(bb: BillboardGui): number?
	local gemCand: number? = nil
	local fallbackCyan: number? = nil
	for _, d in ipairs(bb:GetDescendants()) do
		if d:IsA("TextLabel") and d.Visible then
			local raw = stripRichText(d.Text)
			local low = raw:lower()
			if raw ~= "" and not low:find("coin", 1, true) and not low:find("lv", 1, true)
				and not low:find("#", 1, true) and not low:find("/", 1, true)
				and not low:find("%", 1, true) and not low:find("rank", 1, true) then
				local val = parseNumberAbbrev(raw)
				if val and val >= 0 then
					local nm = d.Name:lower()
					local pNm = d.Parent and d.Parent.Name:lower() or ""
					local isGemNamed = nm:find("gem", 1, true) ~= nil or pNm:find("gem", 1, true) ~= nil
					if not isGemNamed and d.Parent then
						for _, sib in ipairs(d.Parent:GetChildren()) do
							if sib:IsA("ImageLabel") and sib.Name:lower():find("gem", 1, true) then
								isGemNamed = true
								break
							end
						end
					end
					if isGemNamed then
						if not gemCand or val > gemCand then gemCand = val end
					else
						local c = d.TextColor3
						-- TTD Gems labels are cyan/aqua/ice-blue (B & G noticeably higher than R)
						if c.B > c.R * 1.15 and c.G >= 0.45 then
							if not fallbackCyan or val > fallbackCyan then fallbackCyan = val end
						end
					end
				end
			end
		end
	end
	return gemCand or fallbackCyan
end

local function scanCurrentServerRichness(): (number, number, number, number)
	local minRich = tonumber(CONFIG.RichBuyerMinGems) or 10000
	local rich, whales, totalGems, scanned = 0, 0, 0, 0
	local byPlayer: { [Player]: number } = {}

	local function handleBillboard(bb: Instance)
		if not bb:IsA("BillboardGui") then return end
		local ownerVal = bb:FindFirstChild("OwnerVal")
		local ownerPlr: Player? = (ownerVal and ownerVal:IsA("ObjectValue") and ownerVal.Value and ownerVal.Value:IsA("Player"))
			and (ownerVal.Value :: Player)
			or nil
		if not ownerPlr then
			local ch = bb:FindFirstAncestorOfClass("Model")
			if ch then ownerPlr = Players:GetPlayerFromCharacter(ch) end
		end
		if not ownerPlr or ownerPlr == LocalPlayer or byPlayer[ownerPlr] ~= nil then return end
		local g = parseNametagGemsFromBillboard(bb)
		if g ~= nil then
			byPlayer[ownerPlr] = g
			scanned += 1
			totalGems += g
			if g >= minRich then rich += 1 end
			if g >= 100000 then whales += 1 end
		end
	end

	pcall(function()
		for _, bb in ipairs(CollectionService:GetTagged("OverheadNametag")) do
			handleBillboard(bb)
		end
	end)
	if scanned < 3 then
		for _, plr in ipairs(Players:GetPlayers()) do
			if plr ~= LocalPlayer and byPlayer[plr] == nil and plr.Character then
				local head = plr.Character:FindFirstChild("Head")
				if head then
					for _, ch in ipairs(head:GetChildren()) do
						if ch:IsA("BillboardGui") then
							handleBillboard(ch)
						end
					end
				end
			end
		end
	end

	S.serverRichBuyers = rich
	S.serverWhales = whales
	S.serverTotalGems = totalGems
	S.serverScannedCount = scanned
	local richList: { { name: string, disp: string, gems: number } } = {}
	for plr, g in pairs(byPlayer) do
		table.insert(richList, {
			name = plr.Name,
			disp = (plr.DisplayName ~= "" and plr.DisplayName) or plr.Name,
			gems = g,
		})
	end
	table.sort(richList, function(a, b)
		if a.gems ~= b.gems then return a.gems > b.gems end
		return a.name < b.name
	end)
	S.serverRichList = richList
	if scanned >= 10 then
		local isPoor = rich < (tonumber(CONFIG.MinRichBuyers) or 5)
		markPoorServer(game.JobId, isPoor)
	end
	return rich, whales, totalGems, scanned
end

local function pollServerListingsSummary(): (number, number)
	local curListings, topListings = S.curListings or 0, S.topListings or 0
	if not (S.framework and S.patchOk) then return curListings, topListings end
	pcall(function()
		local repMod = S.framework:WaitForModule("Replicate")
		local srvRep = repMod and repMod:WaitForReplica("ServersManager_Servers")
		local srvData = srvRep and srvRep:GetData()
		local list = srvData and srvData.servers
		if type(list) ~= "table" then return end
		local cL, tL = 0, 0
		for _, v in pairs(list) do
			if type(v) == "table" and type(v.jobid) == "string" then
				local lst = tonumber(v.listings or v.Listings or v.marketplace) or 0
				if lst > tL then tL = lst end
				if v.jobid == game.JobId and lst > cL then cL = lst end
			end
		end
		curListings = cL
		topListings = tL
		S.curListings = cL
		S.topListings = tL
	end)
	return curListings, topListings
end

local PREFERRED_BUYER_REGIONS: { [string]: boolean } = {
	["United States"] = true,
	["Germany"] = true,
	["Netherlands"] = true,
	["United Kingdom"] = true,
	["France"] = true,
	["Canada"] = true,
}

local function findCrowdedServers(minGain: number, allowFull: boolean): ({ { jobId: string, players: number, maxPlayers: number, listings: number, score: number, region: string, slow: boolean, source: string, placeKind: string? } }, string?)
	local curPlayers = #Players:GetPlayers()
	local maxP = math.max(curPlayers + 1, Players.MaxPlayers or 40)
	local now = os.clock()
	local curListings, topListings = 0, 0
	local poorMap = getPoorServerMap()
	local curIsPoor = (S.serverScannedCount >= 8 and S.serverRichBuyers < (tonumber(CONFIG.MinRichBuyers) or 5))
	local byId: { [string]: { jobId: string, players: number, maxPlayers: number, listings: number, score: number, region: string, slow: boolean, source: string, placeKind: string? } } = {}
	local allById: { [string]: { jobId: string, players: number, maxPlayers: number, listings: number, score: number, region: string, slow: boolean, source: string, placeKind: string? } } = {}

	-- Source 1: Game's native ServersManager_Servers replica (scores healthy high-listings US/EU servers above laggy AFK servers)
	if S.framework and S.patchOk then
		pcall(function()
			local repMod = S.framework:WaitForModule("Replicate")
			local univ = S.framework:WaitForModule("Universe")
			local isPro = univ and type(univ.IsInAllowedPlaces) == "function" and univ:IsInAllowedPlaces({ "TradingPlazaPro" })
			local placeKind = isPro and "TradingPlazaPro" or "TradingPlaza"
			local srvRep = repMod and repMod:WaitForReplica("ServersManager_Servers")
			local srvData = srvRep and srvRep:GetData()
			local list = srvData and srvData.servers
			if type(list) ~= "table" then return end

			for _, v in pairs(list) do
				if type(v) == "table" and type(v.jobid) == "string" then
					local lst = tonumber(v.listings or v.Listings or v.marketplace) or 0
					if lst > topListings then topListings = lst end
					if v.jobid == game.JobId and lst > curListings then curListings = lst end
				end
			end
			S.curListings = curListings
			S.topListings = topListings

			for _, v in pairs(list) do
				if type(v) == "table" and type(v.jobid) == "string" and v.jobid ~= "" and v.jobid ~= game.JobId
					and not isServerOnCooldown(v.jobid, now) and not poorMap[v.jobid] then
					local pc = tonumber(v.players) or 0
					local lst = tonumber(v.listings or v.Listings or v.marketplace) or 0
					local loc = tostring(v.location or "")
					local fps = tonumber(v.fps)
					local ping = tonumber(v.ping) or 0
					local isSlow = (fps ~= nil and fps < 40) or (ping > 450 and ping < 999999)
					local score = lst
						+ (PREFERRED_BUYER_REGIONS[loc] and 80 or 0)
						+ (isSlow and -100 or 20)
						+ math.floor(pc * 0.5)
					local entry = {
						jobId = v.jobid,
						players = pc,
						maxPlayers = maxP,
						listings = lst,
						score = score,
						region = loc,
						slow = isSlow,
						source = "native",
						placeKind = placeKind,
					}
					if allowFull and pc >= 25 and lst >= 120 then
						allById[v.jobid] = entry
					end
					-- When current server has no gem buyers (or manual full-hop), allow any healthy populated server (>= 120 listings) NOT in poorMap!
					local okServer = allowFull
						and (pc >= 25 and lst >= 120 and (not isSlow or lst >= 260))
						or (pc < maxP and pc >= 25 and not isSlow and (
							(curIsPoor and lst >= 140)
							or (curListings > 0 and lst >= (curListings + 6))
							or (curListings == 0 and pc >= (curPlayers + minGain))
						))
					if okServer then
						byId[v.jobid] = entry
					end
				end
			end
		end)
	end

	-- Source 2: Roblox Public Servers API fallback only when native list returned zero servers
	if next(byId) == nil and next(allById) == nil and curListings == 0 then
		local url = string.format("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Desc&limit=100", game.PlaceId)
		local dec = httpGetJson(url)
		if type(dec) == "table" and type(dec.data) == "table" then
			for _, srv in ipairs(dec.data) do
				if type(srv) == "table" and type(srv.id) == "string" and srv.id ~= "" and srv.id ~= game.JobId
					and not isServerOnCooldown(srv.id, now) and not poorMap[srv.id] then
					local pc = tonumber(srv.playing) or 0
					local mp = tonumber(srv.maxPlayers) or maxP
					local entry = {
						jobId = srv.id,
						players = pc,
						maxPlayers = mp,
						listings = 0,
						score = pc,
						region = "?",
						slow = false,
						source = "roblox_api",
						placeKind = nil,
					}
					if allowFull and pc >= 1 and not allById[srv.id] then allById[srv.id] = entry end
					local okCount = allowFull
						and (pc >= math.max(1, math.floor(mp * 0.65)))
						or (pc < mp and pc >= (curPlayers + minGain))
					if okCount and not byId[srv.id] then
						byId[srv.id] = entry
					end
				end
			end
		end
	end

	local chosenMap = (next(byId) ~= nil) and byId or (allowFull and allById or byId)
	local out = {}
	for _, entry in pairs(chosenMap) do
		table.insert(out, entry)
	end
	table.sort(out, function(a, b)
		if a.score ~= b.score then return a.score > b.score end
		if a.listings ~= b.listings then return a.listings > b.listings end
		return a.players > b.players
	end)
	if #out == 0 then
		return out, allowFull and "All non-poor servers tried; refreshing..." or string.format("No open non-poor server found (Rich=%d)", S.serverRichBuyers)
	end
	return out, nil
end

local function queueSelfOnTeleport()
	if S.teleportQueued then return true end
	local qtp = (type(queue_on_teleport) == "function" and queue_on_teleport)
		or (type(queueonteleport) == "function" and queueonteleport)
		or (syn and type(syn.queue_on_teleport) == "function" and syn.queue_on_teleport)
		or (fluxus and type(fluxus.queue_on_teleport) == "function" and fluxus.queue_on_teleport)
	if not qtp then return false end
	local code = [[
		repeat task.wait(0.25) until game:IsLoaded()
		task.wait(1.0)
		loadstring(game:HttpGet("https://raw.githubusercontent.com/ormantaevdaryn-blip/kairo-ttd-hub/main/plaza.lua?t=" .. tostring(os.time())))()
	]]
	local okQ = pcall(qtp, code)
	if okQ then S.teleportQueued = true end
	return okQ
end

local function hopToLargerServer(forceNow: boolean)
	if S.hopping or S.continuousHop or RUN.cancelled then return end
	local curPlayers = #Players:GetPlayers()
	local minGain = forceNow and 1 or (tonumber(CONFIG.MinHopGain) or 4)
	S.hopping = true
	logMsg(string.format("[HOP] Searching top Marketplace server (now %d/%d)...", curPlayers, Players.MaxPlayers or 40))

	local candidates, err = findCrowdedServers(minGain, false)
	local best = candidates[1]
	if not best then
		S.hopping = false
		logMsg("[HOP] " .. tostring(err or "Current server is already top marketplace"))
		return
	end

	local queued = queueSelfOnTeleport()
	logMsg(string.format("[HOP] Jumping -> %d listings | %d/%d players (%s%s)...",
		best.listings, best.players, best.maxPlayers, best.source, queued and ", auto-reload queued" or ""))
	local failConn: RBXScriptConnection? = nil
	failConn = TeleportService.TeleportInitFailed:Connect(function(_, result)
		S.failedJobUntil[best.jobId] = os.clock() + 30
		S.hopping = false
		if failConn then failConn:Disconnect() end
		logMsg("[HOP] Failed (" .. tostring(result) .. "), cooling down server")
	end)

	local jumped = false
	if best.source == "native" and best.placeKind and S.origFire and S.patchOk then
		jumped = pcall(S.origFire, "ServerList_JoinJobId", best.jobId, best.placeKind)
	end
	if not jumped then
		local okTp, errTp = pcall(function()
			TeleportService:TeleportToPlaceInstance(game.PlaceId, best.jobId, LocalPlayer)
		end)
		if not okTp then
			S.failedJobUntil[best.jobId] = os.clock() + 30
			if failConn then failConn:Disconnect() end
			S.hopping = false
			logMsg("[HOP] Teleport error: " .. tostring(errTp))
		end
	end
	task.delay(10, function()
		if failConn then failConn:Disconnect() end
		if not S.continuousHop then S.hopping = false end
	end)
end

local function toggleContinuousHop()
	if S.continuousHop then
		S.continuousHop = false
		S.hopping = false
		logMsg("[HOP] Stopped continuous marketplace server hop")
		if updateUI then pcall(updateUI, true) end
		return
	end
	if RUN.cancelled then return end
	S.continuousHop = true
	S.hopping = true
	S.hopAttempt = 0
	S.failedJobUntil = {}
	-- Clicking Hop Srv manually means user isn't happy with buyers on current server -> remember it as skipped for 12m
	markPoorServer(game.JobId, true)
	local queued = queueSelfOnTeleport()
	logMsg("[HOP] Searching rich buyer server..." .. (queued and " (auto-reload queued)" or ""))
	if updateUI then pcall(updateUI, true) end

	task.spawn(function()
		while S.continuousHop and not RUN.cancelled do
			S.hopAttempt += 1
			if updateUI then pcall(updateUI, true) end
			dismissOkayPopupIfAny()

			local candidates, errMsg = findCrowdedServers(0, true)
			if #candidates == 0 then
				S.failedJobUntil = {}
				clearPoorServersCache()
				markPoorServer(game.JobId, true)
				logMsg("[HOP] " .. tostring(errMsg or "Resetting visited list & retrying..."))
				local wt = 0
				while wt < 1.2 and S.continuousHop and not RUN.cancelled do
					task.wait(0.15)
					wt += 0.15
				end
				continue
			end

			local best = candidates[1]
			S.failedJobUntil[best.jobId] = os.clock() + 10
			logMsg(string.format("[HOP #%d] %s | %dL | %d/%d...",
				S.hopAttempt, best.region ~= "" and best.region or best.source, best.listings, best.players, best.maxPlayers))

			local attemptDone = false
			local failConn: RBXScriptConnection? = nil
			failConn = TeleportService.TeleportInitFailed:Connect(function(_, result)
				attemptDone = true
				logMsg(string.format("[HOP #%d] %s -> next crowded server", S.hopAttempt, tostring(result)))
			end)

			local jumped = false
			if best.source == "native" and best.placeKind and S.origFire and S.patchOk and (S.hopAttempt % 2 == 1) then
				jumped = pcall(S.origFire, "ServerList_JoinJobId", best.jobId, best.placeKind)
			end
			if not jumped then
				local okTp, errTp = pcall(function()
					TeleportService:TeleportToPlaceInstance(game.PlaceId, best.jobId, LocalPlayer)
				end)
				if not okTp then
					attemptDone = true
					logMsg(string.format("[HOP #%d] Error: %s", S.hopAttempt, tostring(errTp)))
				end
			end

			local waitDeadline = os.clock() + 2.8
			while os.clock() < waitDeadline and S.continuousHop and not RUN.cancelled and not attemptDone do
				if findOkayPopup() then
					dismissOkayPopupIfAny()
					attemptDone = true
					break
				end
				task.wait(0.15)
			end
			if failConn then failConn:Disconnect() end

			if S.continuousHop and not RUN.cancelled then
				task.wait(0.35)
			end
		end
		S.hopping = false
		if updateUI then pcall(updateUI, true) end
	end)
end

-- Group units by display name sorted strictly by effective target price (never inflated marketBase on low-demand units)
local function groupSellListByName(sellList: { any }): { any }
	local groups: { [string]: { maxPrice: number, maxDemand: number, items: { any } } } = {}
	local groupArr: { { maxPrice: number, maxDemand: number, items: { any } } } = {}
	for _, u in ipairs(sellList) do
		local key = u.name or u.itemId or tostring(u.uid)
		local rankPrice = tonumber(u.price) or tonumber(u.marketBase) or 0
		local rankDem = tonumber(u.demand) or 3
		local g = groups[key]
		if not g then
			g = { maxPrice = rankPrice, maxDemand = rankDem, items = {} }
			groups[key] = g
			table.insert(groupArr, g)
		end
		if rankPrice > g.maxPrice then g.maxPrice = rankPrice end
		if rankDem > g.maxDemand then g.maxDemand = rankDem end
		table.insert(g.items, u)
	end
	for _, g in ipairs(groupArr) do
		table.sort(g.items, function(a, b)
			local pa = tonumber(a.price) or tonumber(a.marketBase) or 0
			local pb = tonumber(b.price) or tonumber(b.marketBase) or 0
			if pa ~= pb then return pa > pb end
			local da = tonumber(a.demand) or 3
			local db = tonumber(b.demand) or 3
			if da ~= db then return da > db end
			return tostring(a.uid) < tostring(b.uid)
		end)
	end
	table.sort(groupArr, function(a, b)
		if a.maxPrice ~= b.maxPrice then
			if CONFIG.SortMode == "cheap_first" then return a.maxPrice < b.maxPrice end
			return a.maxPrice > b.maxPrice
		end
		if a.maxDemand ~= b.maxDemand then return a.maxDemand > b.maxDemand end
		return (a.items[1] and a.items[1].name or "") < (b.items[1] and b.items[1].name or "")
	end)
	local flat = {}
	for _, g in ipairs(groupArr) do
		for _, item in ipairs(g.items) do
			table.insert(flat, item)
		end
	end
	return flat
end

-- Auto-Sell Loop: 1) Scan server Buy Units & reprice -> 2) Audit -> 3) Sell <10K & illiquid trash for Coins -> 4) Quick-sell liquid most expensive first
runAutoSellerLoop = function(singlePassOnly: boolean?)
	logMsg(string.format("Audit starting (%s, %s, step=%s)...",
		CONFIG.Mode, CONFIG.PriceMode,
		CONFIG.UndercutMode == "flat_500" and ("-" .. formatCompact(CONFIG.UndercutFlat)) or (math.floor(CONFIG.PriceMultiplier * 100) .. "%")))
	while (S.running or singlePassOnly) and not RUN.cancelled do
		if S.vvxSource ~= "live" and (os.clock() - (S.lastSiteFetchNoServerAt or 0)) >= 8 then
			S.lastSiteFetchNoServerAt = os.clock()
			fetchVaultedLivePrices(false)
		end
		if CONFIG.Mode == "booth" and CONFIG.PriceMode == "beat_lowest" then
			local guiNow = findMarketplaceGui()
			if guiNow then
				S.busyListing = false
				if next(S.listingMeta) ~= nil and (os.clock() - (S.lastServerScanAt or 0) >= (tonumber(CONFIG.ServerScanIntervalSec) or 20)) then
					scanBuyUnitsServerPrices(guiNow)
				end
				repriceStaleListings(guiNow)
			end
		end
		S.busyListing = true

		refreshCurrencyStats()
		local trashList, rawSellList = auditInventory()
		local sellList = groupSellListByName(rawSellList)
		local estMarketSum = 0
		for _, u in ipairs(sellList) do estMarketSum += u.price end
		logMsg(string.format("[AUDIT] Ликвид (>=10K): %d (~%s Gems) | Мусор (<10K/неликв): %d",
			#sellList, formatCompact(estMarketSum), #trashList))

		if (S.running or singlePassOnly) and CONFIG.SellTrashForCoins and #trashList > 0 then
			sellTrashUnitsForCoins(trashList)
			trashList, rawSellList = auditInventory()
			sellList = groupSellListByName(rawSellList)
		end

		if (S.running or singlePassOnly) and #sellList > 0 then
			if CONFIG.Mode == "booth" then
				local gui, uNow, mNow = ensureSellUnitsTabOpen()
				if not gui then
					gui = reopenMarketplaceBoothIfNeeded()
					if gui then
						gui, uNow, mNow = ensureSellUnitsTabOpen()
					end
				end
				if not gui then
					logMsg("[WAIT] Open your Booth (Buy/Sell Units UI) to list units")
				elseif uNow and mNow and uNow >= mNow then
					logMsg(string.format("[DONE] Booth full (%d/%d)", uNow, mNow))
					if singlePassOnly and not S.manualRun then break end
				else
					S.skipCardRefs = {}
					S.cardKnownName = {}
					S.lastCardsSnapshot = {}
					local exhaustedNames: { [string]: boolean } = {}
					local limitSlots = mNow or CONFIG.MaxSlots
					for _, u in ipairs(sellList) do
						if (not S.running and not singlePassOnly) or RUN.cancelled then break end
						if exhaustedNames[u.name] then continue end
						local curU, curM = getBoothSlotsFromUI(gui)
						if curU and curM and curU >= curM then
							logMsg(string.format("[DONE] Booth full (%d/%d)", curU, curM))
							break
						end
						if S.listedCount >= limitSlots then break end

						local ok, info = executeListUnit(u)
						if not ok and not RUN.cancelled and (S.running or singlePassOnly)
							and not info:find("Booth full", 1, true)
							and not info:find("Open the Booth", 1, true)
							and not info:find("Skipped cheap unit", 1, true) then
							-- Recover transient post-unlist/post-join UI settle miss before ever skipping an expensive unit
							logMsg(string.format("[RETRY] %s (%s) -> повтор...", tostring(u.name), tostring(info)))
							S.skipCardRefs = {}
							dismissOkayPopupIfAny()
							closeAllBlockingModals(0.35)
							task.wait(0.55)
							gui = ensureSellUnitsTabOpen() or reopenMarketplaceBoothIfNeeded() or gui
							if gui then
								local _, sbReset = findLeftUnitsScrollerAndSearch(gui)
								if sbReset and stripRichText(sbReset.Text) ~= "" then
									setBoxText(sbReset, "")
									task.wait(0.15)
								end
								ok, info = executeListUnit(u)
							end
						end
						logMsg(string.format("%s %s%s%s -> %s",
							ok and "[LISTED]" or "[SKIP]",
							u.name, u.shiny and " ★" or "", u.duped and " [DUPED]" or "", info))
						if not ok then
							if info:find("Booth full", 1, true) or info:find("Open the Booth", 1, true) then
								break
							elseif info:find("no matching un-listed copy", 1, true) or info:find("Card not visible", 1, true) then
								exhaustedNames[u.name] = true
							end
						end
						local waitSec = ok and (tonumber(CONFIG.PostListCooldown) or 2.2) or (tonumber(CONFIG.DelayBetweenLists) or 0.12)
						local wt = 0
						while wt < waitSec and (S.running or singlePassOnly) and not RUN.cancelled do
							local step = math.min(0.25, waitSec - wt)
							task.wait(step)
							wt += step
						end
					end
					-- Clear Search box cleanly once at the end of pass
					local curGui = findMarketplaceGui()
					if curGui then
						local _, sb = findLeftUnitsScrollerAndSearch(curGui)
						if sb and stripRichText(sb.Text) ~= "" then
							setBoxText(sb, "")
						end
					end
				end
			else
				for _, u in ipairs(sellList) do
					if (not S.running and not singlePassOnly) or RUN.cancelled then break end
					if S.listedCount >= CONFIG.MaxSlots then break end
					local ok, info = executeListUnit(u)
					logMsg(string.format("%s %s%s%s -> %s Gems (%s)",
						ok and "[LISTED]" or "[FAIL]",
						u.name, u.shiny and " ★" or "", u.duped and " [DUPED]" or "",
						formatCompact(u.price), info))
					task.wait(CONFIG.DelayBetweenLists)
				end
			end
		end
		if (S.running or singlePassOnly) and CONFIG.SellTrashForCoins and #trashList > 0 then
			sellTrashUnitsForCoins(trashList)
		end
		if updateUI then pcall(updateUI, false) end
		if singlePassOnly and not S.manualRun then break end
		local t = 0
		while t < CONFIG.LoopInterval and S.running and not RUN.cancelled do
			task.wait(0.25)
			t += 0.25
		end
	end
	S.busyListing = false
	S.lastServerScanAt = os.clock()
	S.lastRepriceCheckAt = os.clock()
	if CONFIG.AutoReprice5mEnabled and (S.listedCount > 0 or next(S.listingMeta) ~= nil) then
		S.nextReprice5mAt = os.clock() + (tonumber(CONFIG.AutoRepriceIntervalSec) or 300)
	end
	if singlePassOnly and not S.manualRun then S.running = false end
	if updateUI then pcall(updateUI, false) end
	logMsg("Auto-Seller pass finished")
end

-- ============================================================================
-- KAIRO PLAZA • MODULAR ANIMATED HUD (log-free, smooth tweens, Anti-AFK)
-- ============================================================================
local function buildHud()
local sg = Instance.new("ScreenGui")
sg.Name = GUI_NAME
sg.ResetOnSpawn = false
sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
sg.Parent = PlayerGui

local FULL_W = 452
local FULL_H = 564
local MINI_H = 44
local isMinimized = false

local C_BG = Color3.fromRGB(11, 15, 21)
local C_BLOCK = Color3.fromRGB(17, 22, 31)
local C_CARD = Color3.fromRGB(24, 31, 42)
local C_BORDER = Color3.fromRGB(46, 54, 68)
local C_TEXT = Color3.fromRGB(240, 246, 252)
local C_MUTED = Color3.fromRGB(139, 148, 158)
local C_CYAN = Color3.fromRGB(56, 189, 248)
local C_GREEN = Color3.fromRGB(34, 150, 74)
local C_RED = Color3.fromRGB(218, 54, 51)
local C_AMBER = Color3.fromRGB(251, 191, 36)

local main = Instance.new("Frame")
main.Size = UDim2.fromOffset(FULL_W, FULL_H)
main.Position = UDim2.new(1, -(FULL_W + 18), 0.5, -math.floor(FULL_H / 2))
main.BackgroundColor3 = C_BG
main.BackgroundTransparency = 0.03
main.BorderSizePixel = 0
main.ClipsDescendants = true
main.Active = true
main.Parent = sg
Instance.new("UICorner", main).CornerRadius = UDim.new(0, 14)

local mainScale = Instance.new("UIScale", main)
mainScale.Scale = 0.90

local mStroke = Instance.new("UIStroke", main)
mStroke.Color = C_BORDER
mStroke.Thickness = 1.2

local tweenCache: { [Instance]: { [string]: any } } = {}
local function smoothSet(inst: Instance, props: { [string]: any }, dur: number?, style: Enum.EasingStyle?)
	local cache = tweenCache[inst]
	if not cache then
		cache = {}
		tweenCache[inst] = cache
	end
	local changedProps = {}
	local hasDiff = false
	for k, v in pairs(props) do
		if cache[k] ~= v then
			cache[k] = v
			changedProps[k] = v
			hasDiff = true
		end
	end
	if not hasDiff then return end
	pcall(function()
		TweenService:Create(
			inst,
			TweenInfo.new(dur or 0.18, style or Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			changedProps
		):Play()
	end)
end

local function attachHoverTween(btn: TextButton, getBaseCol: () -> Color3)
	btn.AutoButtonColor = false
	local sc = Instance.new("UIScale", btn)
	sc.Scale = 1
	btn.MouseEnter:Connect(function()
		local b = getBaseCol()
		local h = Color3.new(math.min(1, b.R + 0.055), math.min(1, b.G + 0.055), math.min(1, b.B + 0.07))
		pcall(function()
			TweenService:Create(btn, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { BackgroundColor3 = h }):Play()
		end)
	end)
	btn.MouseLeave:Connect(function()
		pcall(function()
			TweenService:Create(btn, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { BackgroundColor3 = getBaseCol() }):Play()
			TweenService:Create(sc, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		end)
	end)
	btn.MouseButton1Down:Connect(function()
		pcall(function()
			TweenService:Create(sc, TweenInfo.new(0.07, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Scale = 0.965 }):Play()
		end)
	end)
	btn.MouseButton1Up:Connect(function()
		pcall(function()
			TweenService:Create(sc, TweenInfo.new(0.12, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		end)
	end)
end

-- Header Bar (44px) with smooth UIS drag
local header = Instance.new("Frame", main)
header.Size = UDim2.new(1, 0, 0, 44)
header.BackgroundColor3 = C_BLOCK
header.BorderSizePixel = 0
Instance.new("UICorner", header).CornerRadius = UDim.new(0, 14)

local headerDivider = Instance.new("Frame", header)
headerDivider.Position = UDim2.new(0, 0, 1, -1)
headerDivider.Size = UDim2.new(1, 0, 0, 1)
headerDivider.BackgroundColor3 = C_BORDER
headerDivider.BorderSizePixel = 0

do
	local dragging = false
	local dragInput: InputObject? = nil
	local dragStartPos = Vector2.new()
	local frameStartPos = main.Position
	header.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			dragInput = input
			dragStartPos = Vector2.new(input.Position.X, input.Position.Y)
			frameStartPos = main.Position
		end
	end)
	UserInputService.InputChanged:Connect(function(input)
		if dragging and (input == dragInput or input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			local delta = Vector2.new(input.Position.X - dragStartPos.X, input.Position.Y - dragStartPos.Y)
			local targetPos = UDim2.new(
				frameStartPos.X.Scale, frameStartPos.X.Offset + delta.X,
				frameStartPos.Y.Scale, frameStartPos.Y.Offset + delta.Y
			)
			pcall(function()
				TweenService:Create(main, TweenInfo.new(0.06, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Position = targetPos }):Play()
			end)
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end)
end

local statusDot = Instance.new("Frame", header)
statusDot.Position = UDim2.fromOffset(14, 17)
statusDot.Size = UDim2.fromOffset(9, 9)
statusDot.BackgroundColor3 = C_MUTED
statusDot.BorderSizePixel = 0
Instance.new("UICorner", statusDot).CornerRadius = UDim.new(1, 0)

local title = Instance.new("TextLabel", header)
title.Position = UDim2.fromOffset(30, 0)
title.Size = UDim2.fromOffset(102, 44)
title.BackgroundTransparency = 1
title.Text = "Kairo Plaza"
title.TextColor3 = C_TEXT
title.Font = Enum.Font.GothamBold
title.TextSize = 14
title.TextXAlignment = Enum.TextXAlignment.Left

local modeBtn = Instance.new("TextButton", header)
modeBtn.Position = UDim2.fromOffset(134, 10)
modeBtn.Size = UDim2.fromOffset(72, 24)
modeBtn.BackgroundColor3 = C_CARD
modeBtn.Text = "Booth UI"
modeBtn.TextColor3 = C_CYAN
modeBtn.Font = Enum.Font.GothamSemibold
modeBtn.TextSize = 10
Instance.new("UICorner", modeBtn).CornerRadius = UDim.new(0, 7)
local modeSt = Instance.new("UIStroke", modeBtn)
modeSt.Color = C_BORDER
modeSt.Thickness = 1
attachHoverTween(modeBtn, function() return C_CARD end)

local syncVvxBtn = Instance.new("TextButton", header)
syncVvxBtn.Position = UDim2.new(1, -130, 0, 10)
syncVvxBtn.Size = UDim2.fromOffset(62, 24)
syncVvxBtn.BackgroundColor3 = C_CARD
syncVvxBtn.Text = "↻ VVX"
syncVvxBtn.TextColor3 = C_TEXT
syncVvxBtn.Font = Enum.Font.GothamSemibold
syncVvxBtn.TextSize = 10
Instance.new("UICorner", syncVvxBtn).CornerRadius = UDim.new(0, 7)
local vvxSt = Instance.new("UIStroke", syncVvxBtn)
vvxSt.Color = C_BORDER
vvxSt.Thickness = 1
attachHoverTween(syncVvxBtn, function() return C_CARD end)

local minBtn = Instance.new("TextButton", header)
minBtn.Position = UDim2.new(1, -62, 0, 10)
minBtn.Size = UDim2.fromOffset(24, 24)
minBtn.BackgroundColor3 = C_CARD
minBtn.Text = "—"
minBtn.TextColor3 = C_MUTED
minBtn.Font = Enum.Font.GothamBold
minBtn.TextSize = 12
Instance.new("UICorner", minBtn).CornerRadius = UDim.new(0, 7)
attachHoverTween(minBtn, function() return C_CARD end)

local closeBtn = Instance.new("TextButton", header)
closeBtn.Position = UDim2.new(1, -34, 0, 10)
closeBtn.Size = UDim2.fromOffset(24, 24)
closeBtn.BackgroundColor3 = Color3.fromRGB(43, 24, 29)
closeBtn.Text = "✕"
closeBtn.TextColor3 = Color3.fromRGB(248, 113, 113)
closeBtn.Font = Enum.Font.GothamBold
closeBtn.TextSize = 11
Instance.new("UICorner", closeBtn).CornerRadius = UDim.new(0, 7)
attachHoverTween(closeBtn, function() return Color3.fromRGB(43, 24, 29) end)
closeBtn.MouseButton1Click:Connect(function()
	RUN.cancelled = true
	S.running = false
	S.continuousHop = false
	S.relistingAll = false
	S.unlistingAll = false
	pcall(function()
		TweenService:Create(mainScale, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Scale = 0.88 }):Play()
		TweenService:Create(main, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { BackgroundTransparency = 1 }):Play()
	end)
	task.delay(0.17, function()
		if sg and sg.Parent then sg:Destroy() end
	end)
end)

local body = Instance.new("Frame", main)
body.Position = UDim2.fromOffset(0, 44)
body.Size = UDim2.new(1, 0, 1, -44)
body.BackgroundTransparency = 1

minBtn.MouseButton1Click:Connect(function()
	isMinimized = not isMinimized
	minBtn.Text = isMinimized and "+" or "—"
	if not isMinimized then body.Visible = true end
	pcall(function()
		local tw = TweenService:Create(main, TweenInfo.new(0.24, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), {
			Size = UDim2.fromOffset(FULL_W, isMinimized and MINI_H or FULL_H),
		})
		tw.Completed:Connect(function()
			if isMinimized then body.Visible = false end
		end)
		tw:Play()
	end)
end)

-- Smooth entrance pop-in animation
pcall(function()
	TweenService:Create(mainScale, TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
end)

local function makeSectionBlock(yPos: number, height: number, titleTxt: string): (Frame, TextLabel)
	local blk = Instance.new("Frame", body)
	blk.Position = UDim2.fromOffset(14, yPos)
	blk.Size = UDim2.new(1, -28, 0, height)
	blk.BackgroundColor3 = C_BLOCK
	blk.BorderSizePixel = 0
	Instance.new("UICorner", blk).CornerRadius = UDim.new(0, 11)
	local st = Instance.new("UIStroke", blk)
	st.Color = C_BORDER
	st.Thickness = 1

	local hdr = Instance.new("TextLabel", blk)
	hdr.Position = UDim2.fromOffset(12, 7)
	hdr.Size = UDim2.new(0.50, -12, 0, 12)
	hdr.BackgroundTransparency = 1
	hdr.Text = titleTxt
	hdr.TextColor3 = C_MUTED
	hdr.Font = Enum.Font.GothamBold
	hdr.TextSize = 9
	hdr.TextXAlignment = Enum.TextXAlignment.Left

	local rightTag = Instance.new("TextLabel", blk)
	rightTag.Position = UDim2.new(0.45, 0, 0, 7)
	rightTag.Size = UDim2.new(0.55, -12, 0, 12)
	rightTag.BackgroundTransparency = 1
	rightTag.Text = ""
	rightTag.TextColor3 = C_CYAN
	rightTag.Font = Enum.Font.GothamMedium
	rightTag.TextSize = 9
	rightTag.TextXAlignment = Enum.TextXAlignment.Right
	rightTag.TextTruncate = Enum.TextTruncate.AtEnd

	return blk, rightTag
end

-- BLOCK 1: Metrics & Live Status (y=8, h=88)
local metricsBlk, liveStateLbl = makeSectionBlock(8, 88, "ЭКОНОМИКА И СТОЙКА")
liveStateLbl.Text = "Ready"

local metricsGrid = Instance.new("Frame", metricsBlk)
metricsGrid.Position = UDim2.fromOffset(4, 22)
metricsGrid.Size = UDim2.new(1, -8, 1, -24)
metricsGrid.BackgroundTransparency = 1

local function makeMetricCol(xScale: number, wScale: number, titleTxt: string, valCol: Color3, hasRightSep: boolean)
	local col = Instance.new("Frame", metricsGrid)
	col.Position = UDim2.new(xScale, 0, 0, 0)
	col.Size = UDim2.new(wScale, 0, 1, 0)
	col.BackgroundTransparency = 1

	local lbl = Instance.new("TextLabel", col)
	lbl.Position = UDim2.fromOffset(10, 2)
	lbl.Size = UDim2.new(1, -14, 0, 12)
	lbl.BackgroundTransparency = 1
	lbl.Text = titleTxt
	lbl.TextColor3 = C_MUTED
	lbl.Font = Enum.Font.GothamMedium
	lbl.TextSize = 10
	lbl.TextXAlignment = Enum.TextXAlignment.Left

	local val = Instance.new("TextLabel", col)
	val.Position = UDim2.fromOffset(10, 16)
	val.Size = UDim2.new(1, -14, 0, 20)
	val.BackgroundTransparency = 1
	val.Text = "—"
	val.TextColor3 = valCol
	val.Font = Enum.Font.GothamBold
	val.TextSize = 16
	val.TextXAlignment = Enum.TextXAlignment.Left
	val.TextTruncate = Enum.TextTruncate.AtEnd

	local sub = Instance.new("TextLabel", col)
	sub.Position = UDim2.fromOffset(10, 38)
	sub.Size = UDim2.new(1, -14, 0, 12)
	sub.BackgroundTransparency = 1
	sub.Text = "+0"
	sub.TextColor3 = C_MUTED
	sub.Font = Enum.Font.Gotham
	sub.TextSize = 10
	sub.TextXAlignment = Enum.TextXAlignment.Left
	sub.TextTruncate = Enum.TextTruncate.AtEnd

	if hasRightSep then
		local sep = Instance.new("Frame", col)
		sep.Position = UDim2.new(1, -1, 0, 6)
		sep.Size = UDim2.new(0, 1, 1, -12)
		sep.BackgroundColor3 = C_BORDER
		sep.BorderSizePixel = 0
	end
	return val, sub
end

local gemsValLbl, gemsSubLbl = makeMetricCol(0.00, 0.33, "Gems", C_CYAN, true)
local coinsValLbl, coinsSubLbl = makeMetricCol(0.33, 0.33, "Coins", C_AMBER, true)
local boothValLbl, boothSubLbl = makeMetricCol(0.66, 0.34, "Booth / Server", C_TEXT, false)

-- BLOCK 2: Primary Booth & Server Actions (y=102, h=98)
local actionsBlk, queueStateLbl = makeSectionBlock(102, 98, "УПРАВЛЕНИЕ СТОЙКОЙ")
queueStateLbl.TextColor3 = C_MUTED
queueStateLbl.Text = "Queue: 0 • Trash: 0"

local actionRow = Instance.new("Frame", actionsBlk)
actionRow.Position = UDim2.fromOffset(10, 23)
actionRow.Size = UDim2.new(1, -20, 0, 32)
actionRow.BackgroundTransparency = 1

local startBtn = Instance.new("TextButton", actionRow)
startBtn.Size = UDim2.new(0.66, 0, 1, 0)
startBtn.BackgroundColor3 = C_GREEN
startBtn.TextColor3 = C_TEXT
startBtn.Font = Enum.Font.GothamBold
startBtn.TextSize = 12
startBtn.Text = "▶  Start Auto-Seller"
Instance.new("UICorner", startBtn).CornerRadius = UDim.new(0, 8)
attachHoverTween(startBtn, function() return S.running and C_RED or C_GREEN end)

local hopNowBtn = Instance.new("TextButton", actionRow)
hopNowBtn.Position = UDim2.new(0.68, 0, 0, 0)
hopNowBtn.Size = UDim2.new(0.32, 0, 1, 0)
hopNowBtn.BackgroundColor3 = C_CARD
hopNowBtn.TextColor3 = Color3.fromRGB(196, 181, 253)
hopNowBtn.Font = Enum.Font.GothamSemibold
hopNowBtn.TextSize = 11
hopNowBtn.Text = "Hop Srv ↗"
Instance.new("UICorner", hopNowBtn).CornerRadius = UDim.new(0, 8)
local hopSt = Instance.new("UIStroke", hopNowBtn)
hopSt.Color = Color3.fromRGB(124, 58, 237)
hopSt.Thickness = 1
hopSt.Transparency = 0.45
attachHoverTween(hopNowBtn, function()
	return S.continuousHop and Color3.fromRGB(127, 29, 29) or C_CARD
end)

local row3 = Instance.new("Frame", actionsBlk)
row3.Position = UDim2.fromOffset(10, 60)
row3.Size = UDim2.new(1, -20, 0, 30)
row3.BackgroundTransparency = 1

local unlistAllBtn = Instance.new("TextButton", row3)
unlistAllBtn.Position = UDim2.new(0.00, 0, 0, 0)
unlistAllBtn.Size = UDim2.new(0.49, 0, 1, 0)
unlistAllBtn.BackgroundColor3 = Color3.fromRGB(43, 24, 29)
unlistAllBtn.TextColor3 = Color3.fromRGB(252, 165, 165)
unlistAllBtn.Font = Enum.Font.GothamBold
unlistAllBtn.TextSize = 11
unlistAllBtn.Text = "Снять с продажи"
unlistAllBtn.TextTruncate = Enum.TextTruncate.AtEnd
Instance.new("UICorner", unlistAllBtn).CornerRadius = UDim.new(0, 8)
local unlistSt = Instance.new("UIStroke", unlistAllBtn)
unlistSt.Color = Color3.fromRGB(248, 113, 113)
unlistSt.Thickness = 1
unlistSt.Transparency = 0.45
attachHoverTween(unlistAllBtn, function()
	return (S.unlistingAll and not S.relistingAll) and Color3.fromRGB(153, 27, 27) or Color3.fromRGB(43, 24, 29)
end)

local relistAllBtn = Instance.new("TextButton", row3)
relistAllBtn.Position = UDim2.new(0.51, 0, 0, 0)
relistAllBtn.Size = UDim2.new(0.49, 0, 1, 0)
relistAllBtn.BackgroundColor3 = Color3.fromRGB(20, 36, 54)
relistAllBtn.TextColor3 = Color3.fromRGB(125, 211, 252)
relistAllBtn.Font = Enum.Font.GothamBold
relistAllBtn.TextSize = 11
relistAllBtn.Text = "Перевыставить"
relistAllBtn.TextTruncate = Enum.TextTruncate.AtEnd
Instance.new("UICorner", relistAllBtn).CornerRadius = UDim.new(0, 8)
local relistSt = Instance.new("UIStroke", relistAllBtn)
relistSt.Color = C_CYAN
relistSt.Thickness = 1
relistSt.Transparency = 0.45
attachHoverTween(relistAllBtn, function()
	return S.relistingAll and Color3.fromRGB(14, 116, 144) or Color3.fromRGB(20, 36, 54)
end)

-- BLOCK 3: Settings & Anti-AFK (y=206, h=154)
local settingsBlk, vvxSummaryLbl = makeSectionBlock(206, 154, "НАСТРОЙКИ И ЗАЩИТА")
vvxSummaryLbl.TextColor3 = C_MUTED
vvxSummaryLbl.Text = "VVX syncing..."

local function makeSwitchBtn(parent: Instance, xS: number, wS: number, txt: string): (TextButton, UIStroke)
	local b = Instance.new("TextButton", parent)
	b.Position = UDim2.new(xS, 0, 0, 0)
	b.Size = UDim2.new(wS, 0, 1, 0)
	b.BackgroundColor3 = C_CARD
	b.TextColor3 = C_TEXT
	b.Font = Enum.Font.GothamSemibold
	b.TextSize = 10
	b.Text = txt
	b.TextTruncate = Enum.TextTruncate.AtEnd
	Instance.new("UICorner", b).CornerRadius = UDim.new(0, 8)
	local st = Instance.new("UIStroke", b)
	st.Color = C_BORDER
	st.Thickness = 1
	attachHoverTween(b, function() return C_CARD end)
	return b, st
end

local row1 = Instance.new("Frame", settingsBlk)
row1.Position = UDim2.fromOffset(10, 23)
row1.Size = UDim2.new(1, -20, 0, 28)
row1.BackgroundTransparency = 1
local priceModeBtn, priceSt = makeSwitchBtn(row1, 0.00, 0.49, "Price: Beat Low")
local multBtn, multSt = makeSwitchBtn(row1, 0.51, 0.49, "Step: -500")

local row2 = Instance.new("Frame", settingsBlk)
row2.Position = UDim2.fromOffset(10, 55)
row2.Size = UDim2.new(1, -20, 0, 28)
row2.BackgroundTransparency = 1
local trashBtn, trashSt = makeSwitchBtn(row2, 0.00, 0.49, "<10K+Нел<=1: ON")
local boothAutoBtn, boothAutoSt = makeSwitchBtn(row2, 0.51, 0.49, "Auto Booth: ON")

local row4 = Instance.new("Frame", settingsBlk)
row4.Position = UDim2.fromOffset(10, 87)
row4.Size = UDim2.new(1, -20, 0, 28)
row4.BackgroundTransparency = 1
local autoHopBtn, autoHopSt = makeSwitchBtn(row4, 0.00, 0.49, "AutoHop: ON")
local antiAfkBtn, antiAfkSt = makeSwitchBtn(row4, 0.51, 0.49, "Anti-AFK (20m): ON")

local row5 = Instance.new("Frame", settingsBlk)
row5.Position = UDim2.fromOffset(10, 119)
row5.Size = UDim2.new(1, -20, 0, 28)
row5.BackgroundTransparency = 1
local reprice5mBtn, reprice5mSt = makeSwitchBtn(row5, 0.00, 0.62, "5m Сервер (-100💎): ON")
local repriceNowBtn, repriceNowSt = makeSwitchBtn(row5, 0.64, 0.36, "Парсить -100")

-- BLOCK 4: Rich Players Gems Leaderboard (y=366, h=132)
local richBlk, richSummaryLbl = makeSectionBlock(366, 132, "ИГРОКИ СЕРВЕРА (GEMS)")
richSummaryLbl.TextColor3 = C_CYAN
richSummaryLbl.Text = "Scanning..."

local richScroll = Instance.new("ScrollingFrame", richBlk)
richScroll.Position = UDim2.fromOffset(8, 22)
richScroll.Size = UDim2.new(1, -16, 1, -26)
richScroll.BackgroundTransparency = 1
richScroll.BorderSizePixel = 0
richScroll.ScrollBarThickness = 3
richScroll.ScrollBarImageColor3 = C_BORDER
richScroll.CanvasSize = UDim2.fromOffset(0, 0)
richScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
local richLayout = Instance.new("UIListLayout", richScroll)
richLayout.SortOrder = Enum.SortOrder.LayoutOrder
richLayout.Padding = UDim.new(0, 2)

local richRowPool: { { row: Frame, left: TextLabel, right: TextLabel } } = {}
local lastRichRenderSig = ""
local function refreshRichPlayersTable()
	local list = S.serverRichList or {}
	local sig = string.format("%d:%d:%d", #list, list[1] and list[1].gems or 0, S.serverTotalGems or 0)
	if sig == lastRichRenderSig then return end
	lastRichRenderSig = sig
	richSummaryLbl.Text = string.format("Rich(10K+): %d • %s", S.serverRichBuyers or 0, formatCompact(S.serverTotalGems or 0))
	local minR = tonumber(CONFIG.RichBuyerMinGems) or 10000
	local totalShow = #list
	for i = 1, math.max(totalShow, #richRowPool) do
		local entry = list[i]
		local item = richRowPool[i]
		if entry then
			if not item then
				local r = Instance.new("Frame", richScroll)
				r.Size = UDim2.new(1, -6, 0, 17)
				r.BorderSizePixel = 0
				Instance.new("UICorner", r).CornerRadius = UDim.new(0, 5)
				local l = Instance.new("TextLabel", r)
				l.Position = UDim2.fromOffset(6, 0)
				l.Size = UDim2.new(0.68, -6, 1, 0)
				l.BackgroundTransparency = 1
				l.Font = Enum.Font.GothamMedium
				l.TextSize = 10
				l.TextXAlignment = Enum.TextXAlignment.Left
				l.TextTruncate = Enum.TextTruncate.AtEnd
				local rt = Instance.new("TextLabel", r)
				rt.Position = UDim2.new(0.68, 0, 0, 0)
				rt.Size = UDim2.new(0.32, -6, 1, 0)
				rt.BackgroundTransparency = 1
				rt.Font = Enum.Font.GothamBold
				rt.TextSize = 10
				rt.TextXAlignment = Enum.TextXAlignment.Right
				item = { row = r, left = l, right = rt }
				richRowPool[i] = item
			end
			item.row.LayoutOrder = i
			item.row.Visible = true
			item.row.BackgroundColor3 = (i % 2 == 1) and C_CARD or C_BLOCK
			item.row.BackgroundTransparency = (i <= 3) and 0.15 or 0.45
			local labelTxt = (entry.disp ~= entry.name)
				and string.format("#%d  %s (@%s)", i, entry.disp, entry.name)
				or string.format("#%d  %s", i, entry.name)
			item.left.Text = labelTxt
			item.right.Text = formatCompact(entry.gems) .. " 💎"
			local col = (entry.gems >= 100000) and C_AMBER
				or ((entry.gems >= minR) and C_CYAN or C_MUTED)
			item.left.TextColor3 = (entry.gems >= minR) and C_TEXT or C_MUTED
			item.right.TextColor3 = col
		elseif item then
			item.row.Visible = false
		end
	end
end

-- Clean Footer Pill (no logs, just compact protection & VVX status)
local footerLbl = Instance.new("TextLabel", body)
footerLbl.Position = UDim2.fromOffset(16, 503)
footerLbl.Size = UDim2.new(1, -32, 0, 14)
footerLbl.BackgroundTransparency = 1
footerLbl.Text = "Anti-AFK (20m+): ACTIVE  •  Resets: 0"
footerLbl.TextColor3 = Color3.fromRGB(74, 222, 128)
footerLbl.Font = Enum.Font.GothamMedium
footerLbl.TextSize = 10
footerLbl.TextXAlignment = Enum.TextXAlignment.Left
footerLbl.TextTruncate = Enum.TextTruncate.AtEnd

local STEP_PRESETS = {
	{ mode = "flat_500", flat = 100, mult = 0.90 },
	{ mode = "flat_500", flat = 500, mult = 0.90 },
	{ mode = "flat_500", flat = 1000, mult = 0.90 },
	{ mode = "pct", flat = 500, mult = 0.90 },
	{ mode = "pct", flat = 500, mult = 0.95 },
}
local stepIdx = 1
multBtn.MouseButton1Click:Connect(function()
	stepIdx = (stepIdx % #STEP_PRESETS) + 1
	local p = STEP_PRESETS[stepIdx]
	CONFIG.UndercutMode = p.mode
	CONFIG.UndercutFlat = p.flat
	CONFIG.PriceMultiplier = p.mult
	saveLearnedSpec()
	if updateUI then updateUI(true) end
end)

trashBtn.MouseButton1Click:Connect(function()
	if not CONFIG.SellTrashForCoins then
		CONFIG.SellTrashForCoins = true
		CONFIG.TrashIlliquidEnabled = true
		CONFIG.TrashIlliquidMaxDemand = 1
	elseif CONFIG.TrashIlliquidEnabled and (tonumber(CONFIG.TrashIlliquidMaxDemand) or 1) <= 1 then
		CONFIG.TrashIlliquidMaxDemand = 2
	else
		CONFIG.SellTrashForCoins = false
	end
	if S.ready and not S.busyListing then
		auditInventory()
	end
	saveLearnedSpec()
	if updateUI then updateUI(true) end
end)

boothAutoBtn.MouseButton1Click:Connect(function()
	CONFIG.AutoTriggerAtBooth = not CONFIG.AutoTriggerAtBooth
	saveLearnedSpec()
	if updateUI then updateUI(true) end
end)

modeBtn.MouseButton1Click:Connect(function()
	CONFIG.Mode = (CONFIG.Mode == "booth") and "auction" or "booth"
	saveLearnedSpec()
	if updateUI then updateUI(true) end
end)

priceModeBtn.MouseButton1Click:Connect(function()
	CONFIG.PriceMode = (CONFIG.PriceMode == "beat_lowest") and "market" or "beat_lowest"
	saveLearnedSpec()
	if updateUI then updateUI(true) end
end)

autoHopBtn.MouseButton1Click:Connect(function()
	CONFIG.AutoHopEnabled = not CONFIG.AutoHopEnabled
	saveLearnedSpec()
	if updateUI then updateUI(true) end
end)

antiAfkBtn.MouseButton1Click:Connect(function()
	CONFIG.AntiAfkEnabled = not CONFIG.AntiAfkEnabled
	saveLearnedSpec()
	if updateUI then updateUI(true) end
end)

reprice5mBtn.MouseButton1Click:Connect(function()
	CONFIG.AutoReprice5mEnabled = not CONFIG.AutoReprice5mEnabled
	if CONFIG.AutoReprice5mEnabled and (S.listedCount > 0 or next(S.listingMeta) ~= nil) then
		S.nextReprice5mAt = os.clock() + (tonumber(CONFIG.AutoRepriceIntervalSec) or 300)
	elseif not CONFIG.AutoReprice5mEnabled then
		S.nextReprice5mAt = 0
	end
	saveLearnedSpec()
	if updateUI then updateUI(true) end
end)

repriceNowBtn.MouseButton1Click:Connect(function()
	task.spawn(runServerReprice5m, true)
end)

hopNowBtn.MouseButton1Click:Connect(function()
	toggleContinuousHop()
end)

unlistAllBtn.MouseButton1Click:Connect(function()
	task.spawn(unlistAllUnitsFromBooth, false)
end)

relistAllBtn.MouseButton1Click:Connect(function()
	task.spawn(unlistAllUnitsFromBooth, true)
end)

syncVvxBtn.MouseButton1Click:Connect(function()
	if S.vvxLoading then return end
	syncVvxBtn.Text = "..."
	task.spawn(function()
		local ok = fetchVaultedLivePrices(false)
		if ok and S.ready then
			auditInventory()
		end
		if updateUI then pcall(updateUI, true) end
	end)
end)

startBtn.MouseButton1Click:Connect(function()
	if not S.ready then
		logMsg("Connecting to MultiboxFramework...")
		return
	end
	S.running = not S.running
	S.manualRun = S.running
	if updateUI then updateUI(true) end
	if S.running then
		task.spawn(runAutoSellerLoop, false)
	end
end)

local function styleToggle(btn: TextButton, st: UIStroke, active: boolean, accentCol: Color3)
	smoothSet(btn, { TextColor3 = active and C_TEXT or C_MUTED }, 0.16)
	smoothSet(st, { Color = active and accentCol or C_BORDER, Transparency = active and 0.35 or 0 }, 0.16)
end

updateUI = function(skipStatsRefresh: boolean?)
	if not skipStatsRefresh and (os.clock() - (S.lastStatsRefreshAt or 0) >= 0.5) then
		S.lastStatsRefreshAt = os.clock()
		refreshCurrencyStats()
	end
	if os.clock() - (S.lastSrvPollAt or 0) >= 3.0 then
		S.lastSrvPollAt = os.clock()
		pollServerListingsSummary()
	end
	if os.clock() - (S.lastRichScanAt or 0) >= 3.0 then
		S.lastRichScanAt = os.clock()
		scanCurrentServerRichness()
	end
	refreshRichPlayersTable()
	local curP = #Players:GetPlayers()
	local maxP = math.max(curP, Players.MaxPlayers or 40)

	gemsValLbl.Text = formatCompact(S.currentGems)
	gemsSubLbl.Text = "+" .. formatCompact(S.sessionEarned) .. " session"
	coinsValLbl.Text = formatCompact(S.currentCoins)
	coinsSubLbl.Text = "+" .. formatCompact(S.coinsEarned) .. " session"
	boothValLbl.Text = string.format("%d / %d", S.listedCount, S.listedMaxSlots)
	local richTag = (S.serverScannedCount > 0)
		and string.format("R:%d (%s)", S.serverRichBuyers, formatCompact(S.serverTotalGems))
		or ((S.curListings > 0) and (S.curListings .. "L") or (S.atBooth and "SELL UI" or "IDLE"))
	boothSubLbl.Text = string.format("%d/%d • %s", curP, maxP, richTag)
	smoothSet(boothValLbl, { TextColor3 = S.atBooth and Color3.fromRGB(74, 222, 128) or C_TEXT }, 0.18)

	local vvxTag = S.vvxCount > 0
		and string.format("VVX %s: %d (%d dupes)", S.vvxSource, S.vvxCount, S.vvxDupedCount)
		or "VVX: built-in"
	vvxSummaryLbl.Text = vvxTag
	queueStateLbl.Text = string.format("Queue: %d  •  Trash: %d", S.lastSellCount, S.lastTrashCount)
	liveStateLbl.Text = S.lastStatus or "Ready"
	syncVvxBtn.Text = S.vvxLoading and "..." or "↻ VVX"

	local dotCol = S.running and Color3.fromRGB(74, 222, 128)
		or (S.continuousHop and Color3.fromRGB(192, 132, 252))
		or (S.atBooth and C_CYAN or C_MUTED)
	smoothSet(statusDot, { BackgroundColor3 = dotCol }, 0.2)

	if CONFIG.UndercutMode == "flat_500" then
		multBtn.Text = "Step: -" .. formatCompact(CONFIG.UndercutFlat or 500)
	elseif CONFIG.PriceMode == "beat_lowest" then
		local pctOff = math.max(1, math.floor((1 - CONFIG.PriceMultiplier) * 100 + 0.5))
		multBtn.Text = string.format("Step: -%d%%", pctOff)
	else
		multBtn.Text = string.format("Rate: %d%%", math.floor(CONFIG.PriceMultiplier * 100 + 0.5))
	end
	if not CONFIG.SellTrashForCoins then
		trashBtn.Text = "Мусор->Coins: OFF"
	elseif CONFIG.TrashIlliquidEnabled and (tonumber(CONFIG.TrashIlliquidMaxDemand) or 1) >= 2 then
		trashBtn.Text = "<10K+Нел<=2: ON"
	else
		trashBtn.Text = "<10K+Нел<=1: ON"
	end
	boothAutoBtn.Text = CONFIG.AutoTriggerAtBooth and "Auto Booth: ON" or "Auto Booth: OFF"
	modeBtn.Text = CONFIG.Mode == "booth" and "Booth UI" or "Auction"
	priceModeBtn.Text = CONFIG.PriceMode == "beat_lowest" and "Price: Beat Low" or "Price: Vaulted"
	autoHopBtn.Text = CONFIG.AutoHopEnabled and "AutoHop: ON" or "AutoHop: OFF"
	antiAfkBtn.Text = CONFIG.AntiAfkEnabled and "Anti-AFK (20m): ON" or "Anti-AFK (20m): OFF"

	local step5m = tonumber(CONFIG.AutoRepriceUndercut) or 100
	if not CONFIG.AutoReprice5mEnabled then
		reprice5mBtn.Text = string.format("5m Сервер (-%d💎): OFF", step5m)
	elseif S.reprice5mRunning then
		reprice5mBtn.Text = string.format("5m Сервер (-%d💎): Скан...", step5m)
	elseif (S.listedCount > 0 or next(S.listingMeta) ~= nil) and (S.nextReprice5mAt or 0) > os.clock() then
		local rem = math.max(0, math.ceil((S.nextReprice5mAt :: number) - os.clock()))
		reprice5mBtn.Text = string.format("5m (-%d💎): %02d:%02d", step5m, math.floor(rem / 60), rem % 60)
	else
		reprice5mBtn.Text = string.format("5m Сервер (-%d💎): ON", step5m)
	end
	repriceNowBtn.Text = S.reprice5mRunning and "Сканю..." or ("Парсить -" .. tostring(step5m))

	hopNowBtn.Text = S.continuousHop and string.format("Stop (%d)", math.max(1, S.hopAttempt))
		or (S.hopping and "Hopping..." or "Hop Srv ↗")
	smoothSet(hopNowBtn, {
		BackgroundColor3 = S.continuousHop and Color3.fromRGB(127, 29, 29) or C_CARD,
		TextColor3 = S.continuousHop and C_TEXT or Color3.fromRGB(196, 181, 253),
	}, 0.18)
	smoothSet(hopSt, { Color = S.continuousHop and C_RED or Color3.fromRGB(124, 58, 237) }, 0.18)

	styleToggle(priceModeBtn, priceSt, true, C_CYAN)
	styleToggle(multBtn, multSt, true, C_BORDER)
	styleToggle(trashBtn, trashSt, CONFIG.SellTrashForCoins, C_AMBER)
	styleToggle(boothAutoBtn, boothAutoSt, CONFIG.AutoTriggerAtBooth, C_CYAN)
	styleToggle(autoHopBtn, autoHopSt, CONFIG.AutoHopEnabled, Color3.fromRGB(74, 222, 128))
	styleToggle(antiAfkBtn, antiAfkSt, CONFIG.AntiAfkEnabled, Color3.fromRGB(52, 211, 153))
	styleToggle(reprice5mBtn, reprice5mSt, CONFIG.AutoReprice5mEnabled, Color3.fromRGB(56, 189, 248))
	styleToggle(repriceNowBtn, repriceNowSt, not S.reprice5mRunning, Color3.fromRGB(168, 85, 247))

	startBtn.Text = S.running and "■  Stop Seller" or "▶  Start Seller"
	smoothSet(startBtn, { BackgroundColor3 = S.running and C_RED or C_GREEN }, 0.18)

	unlistAllBtn.Text = (S.unlistingAll and not S.relistingAll)
		and (S.unlistProgress ~= "" and S.unlistProgress or "Снимаю...")
		or "Снять с продажи"
	smoothSet(unlistAllBtn, {
		BackgroundColor3 = (S.unlistingAll and not S.relistingAll)
			and Color3.fromRGB(153, 27, 27) or Color3.fromRGB(43, 24, 29),
	}, 0.18)

	relistAllBtn.Text = S.relistingAll
		and (S.unlistProgress ~= "" and S.unlistProgress or "Перевыставляю...")
		or "Перевыставить"
	smoothSet(relistAllBtn, {
		BackgroundColor3 = S.relistingAll
			and Color3.fromRGB(14, 116, 144) or Color3.fromRGB(20, 36, 54),
	}, 0.18)

	footerLbl.Text = CONFIG.AntiAfkEnabled
		and string.format("Anti-AFK (20m+): ACTIVE  •  Resets: %d", S.antiAfkCount)
		or "Anti-AFK (20m+): OFF"
	smoothSet(footerLbl, {
		TextColor3 = CONFIG.AntiAfkEnabled and Color3.fromRGB(74, 222, 128) or C_MUTED,
	}, 0.18)
end

-- Gentle breathing status dot pulse animation
task.spawn(function()
	while not RUN.cancelled and sg.Parent do
		local active = S.running or S.continuousHop or S.relistingAll or S.unlistingAll
		if active then
			pcall(function()
				TweenService:Create(statusDot, TweenInfo.new(0.65, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), { BackgroundTransparency = 0.55 }):Play()
			end)
			task.wait(0.65)
			pcall(function()
				TweenService:Create(statusDot, TweenInfo.new(0.65, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), { BackgroundTransparency = 0 }):Play()
			end)
			task.wait(0.65)
		else
			if statusDot.BackgroundTransparency ~= 0 then
				statusDot.BackgroundTransparency = 0
			end
			task.wait(0.5)
		end
	end
end)
end
buildHud()

-- Anti-AFK (prevents 20-minute Roblox idle kick via Idled hook + 150s proactive reset)
local function performAntiAfkNudge()
	local okVu = pcall(function()
		local vu = game:GetService("VirtualUser")
		vu:CaptureController()
		vu:ClickButton2(Vector2.new(0, 0))
	end)
	if not okVu and VirtualInputManager then
		pcall(function()
			VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.RightControl, false, game)
			task.wait(0.03)
			VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.RightControl, false, game)
		end)
	end
	S.antiAfkCount += 1
	S.lastAntiAfkAt = os.clock()
	if updateUI then pcall(updateUI, true) end
end

local idleConn: RBXScriptConnection? = nil
idleConn = LocalPlayer.Idled:Connect(function()
	if RUN.cancelled then
		if idleConn then idleConn:Disconnect() end
		return
	end
	if CONFIG.AntiAfkEnabled then
		performAntiAfkNudge()
	end
end)

task.spawn(function()
	while not RUN.cancelled do
		task.wait(150)
		if RUN.cancelled then break end
		if CONFIG.AntiAfkEnabled then
			performAntiAfkNudge()
		end
	end
	if idleConn then idleConn:Disconnect() end
end)

task.spawn(function()
	loadSavedConfig()
	if loadVvxCacheFromDisk() then
		logMsg(string.format("[VVX] Loaded cached prices (%d units, %d dupes)", S.vvxCount, S.vvxDupedCount))
	end
	task.spawn(function()
		local okVvx = fetchVaultedLivePrices(false)
		if okVvx and S.ready and not S.busyListing then
			auditInventory()
			if updateUI then pcall(updateUI, true) end
		end
	end)
	if connectFramework() then
		refreshCurrencyStats()
		auditInventory()
		local auditQueued = false
		pcall(function()
			S.replica:ConnectIndexesChanged({ "Currencies" }, function()
				if not RUN.cancelled and updateUI then pcall(updateUI, false) end
			end)
			S.replica:ConnectIndexesChanged({ "MarketplaceUnitsSelling", "InventoryItems" }, function()
				refreshCurrencyStats()
				if not auditQueued and not S.busyListing then
					auditQueued = true
					task.delay(0.90, function()
						auditQueued = false
						if not RUN.cancelled and not S.busyListing then
							auditInventory()
							if updateUI then pcall(updateUI, true) end
						end
					end)
				end
			end)
		end)
		-- Lightweight O(1) watcher (1.5s, zero GetDescendants): clears stray OK popups & triggers booth/reprice
		task.spawn(function()
			while not RUN.cancelled do
				if not S.busyListing and not S.repricingBusy and findOkayPopup() then
					local msg = dismissOkayPopupIfAny()
					if msg then
						reopenMarketplaceBoothIfNeeded()
					end
				end
				local near = detectPlayerAtBooth()
				local changed = (near ~= S.atBooth)
				S.atBooth = near
				local hasListings = (S.listedCount > 0) or (next(S.listingMeta) ~= nil)
				if CONFIG.AutoReprice5mEnabled and hasListings and not S.running and not S.busyListing and not S.reprice5mRunning and not S.unlistingAll then
					if (S.nextReprice5mAt or 0) <= 0 then
						S.nextReprice5mAt = os.clock() + (tonumber(CONFIG.AutoRepriceIntervalSec) or 300)
					end
				elseif not hasListings then
					S.nextReprice5mAt = 0
				end
				if near and CONFIG.AutoTriggerAtBooth and not S.boothTriggeredThisVisit and not S.running and not S.unlistingAll then
					S.boothTriggeredThisVisit = true
					logMsg("Booth UI opened -> starting audit & quick-sell!")
					S.running = true
					task.spawn(runAutoSellerLoop, true)
				elseif CONFIG.AutoReprice5mEnabled and hasListings and not S.running and not S.busyListing and not S.repricingBusy and not S.reprice5mRunning and not S.unlistingAll
					and (S.nextReprice5mAt or 0) > 0 and os.clock() >= (S.nextReprice5mAt :: number) then
					runServerReprice5m(false)
				elseif not CONFIG.AutoReprice5mEnabled and near and CONFIG.PriceMode == "beat_lowest" and not S.running and not S.repricingBusy and not S.unlistingAll
					and (os.clock() - (S.lastRepriceCheckAt or 0) >= 5.0) then
					S.lastRepriceCheckAt = os.clock()
					local mpNow = findMarketplaceGui()
					if mpNow then
						if next(S.listingMeta) ~= nil and (os.clock() - (S.lastServerScanAt or 0) >= (tonumber(CONFIG.ServerScanIntervalSec) or 20)) then
							scanBuyUnitsServerPrices(mpNow)
						end
						local needReprice = false
						local now = os.clock()
						for _, meta in pairs(S.listingMeta) do
							if (now - (meta.listedAt or now)) >= 25 then
								local srvLow = getCachedServerLow(meta.name, meta.shiny, meta.duped)
								if srvLow and srvLow > 0 and srvLow < meta.curPrice then
									needReprice = true
									break
								end
							end
						end
						if needReprice then
							local mpRe = findMarketplaceGui() or mpNow
							if repriceStaleListings(mpRe) > 0 then
								S.running = true
								task.spawn(runAutoSellerLoop, true)
							end
						end
					end
				elseif not near then
					S.boothTriggeredThisVisit = false
				end
				if changed or (CONFIG.AutoReprice5mEnabled and hasListings) then
					if updateUI then pcall(updateUI, false) end
				end
				task.wait(1.5)
			end
		end)
		-- Auto-Hop watcher: scans live player Gems overhead; skips broke/AFK servers until a server with real Gem buyers is found
		task.spawn(function()
			task.wait(7.0)
			while not RUN.cancelled do
				if CONFIG.AutoHopEnabled and not S.hopping and not S.running and not S.manualRun and not S.busyListing and not S.atBooth and S.listedCount == 0 then
					local rich, _, totG, scanned = scanCurrentServerRichness()
					local minR = tonumber(CONFIG.MinRichBuyers) or 5
					local curP = #Players:GetPlayers()
					local maxP = math.max(curP + 1, Players.MaxPlayers or 40)
					if (scanned >= 10 and rich < minR) or (curP < math.floor(maxP * (tonumber(CONFIG.AutoHopRatio) or 0.75))) then
						logMsg(string.format("[HOP] Broke/low buyers (Rich=%d/%d, %sG) -> hopping...", rich, minR, formatCompact(totG)))
						hopToLargerServer(false)
					end
				end
				task.wait(tonumber(CONFIG.AutoHopInterval) or 18)
			end
		end)
	end
	if updateUI then pcall(updateUI) end
end)
