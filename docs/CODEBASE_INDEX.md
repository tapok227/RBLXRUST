# Индекс кодовой базы (File & Line Map)

> **Сгенерировано `python scripts/update_codebase_index.py` — не правь вручную.**
> Открывай только нужный диапазон (`<= 150` строк). `~Name` — local-функция. Показаны публичные `>= 10` и local `>= 40` строк, остальные — «+N мелких» (ищи по имени).
> Назначение модулей и сигнатуры — `docs/ARCHITECTURE.md`. Вендорный `src/server/Vendor/` не индексируется.

Всего: 106 файлов, 44978 строк; превышают лимит 600 строк: **17**.

## Сервер — сервисы

| Файл | Строк | Функции и диапазоны |
| --- | --- | --- |
| `src/server/Services/Base/BaseBlueprints.luau` | 758 | `BaseBlueprints.BuildSummaries` L281–351; `BaseBlueprints.SaveBlueprint` L353–401; `BaseBlueprints.LoadBlueprint` L471–756; +7 мелких |
| `src/server/Services/Base/BaseUpkeep.luau` | 719 | `BaseUpkeep.ComputeTcStorageTotals` L66–77; `BaseUpkeep.ComputeProtectedHours` L79–107; `BaseUpkeep.ComputeHourlyUpkeep` L109–126; `BaseUpkeep.ComputeBaseTier` L128–172; `BaseUpkeep.BuildToolCupboardState` L174–215; `BaseUpkeep.CanAffordInTcStorage` L217–228; `BaseUpkeep.ConsumeCostFromTcStorage` L254–264; `BaseUpkeep.ProcessUpkeepAndDecay` L305–470; `~depositIntoSavedPieceStorage` L472–517; `BaseUpkeep.DepositScrapToToolCupboard` L523–553; `BaseUpkeep.DepositItemsToPlayerBase` L555–606; `BaseUpkeep.SyncPieceStatesFromModels` L608–622; `BaseUpkeep.ValidateLoadedBasePieces` L632–717; +8 мелких |
| `src/server/Services/CombatService.luau` | 797 | `~collectMeleeCandidateModels` L133–176; `~performServerMeleeSweep` L202–264; `~launchServerProjectile` L354–511; `~onAttackRequest` L566–764; `CombatService.Init` L770–795; +14 мелких |
| `src/server/Services/InventoryService.luau` | 708 | `~addItemInternal` L91–139; `InventoryService.GetSlot` L197–206; `InventoryService.GetItemCount` L208–217; `InventoryService.HasItems` L219–245; `InventoryService.CanCraftTransaction` L247–271; `InventoryService.CanAddItems` L273–296; `InventoryService.AddItem` L315–335; `InventoryService.AddItems` L337–361; `InventoryService.RemoveItem` L363–375; `InventoryService.RemoveItems` L377–397; `InventoryService.ConsumeSlot` L399–427; `InventoryService.ClearInventory` L429–439; `InventoryService.AddItemToSlot` L441–492; `~onInventoryMove` L494–570; `~onPlayerDataLoaded` L597–685; `InventoryService.Init` L687–706; +13 мелких |
| `src/server/Services/Raid/RaidExplosives.luau` | 748 | `RaidExplosives.CreateExplosiveVisual` L61–98; `~getTargetControlPoints` L114–243; `RaidExplosives.HasExplosionLineOfSight` L275–335; `RaidExplosives.TriggerExplosion` L337–559; `RaidExplosives.DetonateExplosive` L561–600; `RaidExplosives.TriggerEmpPulse` L620–688; `RaidExplosives.TriggerSmokeCloud` L690–746; +6 мелких |
| `src/server/Services/Raid/RaidIntel.luau` | 952 | `RaidIntel.ResolveTargetName` L33–53; `~buildPresetRaidBase` L66–580; `~applyPresetVariantOverrides` L582–688; `RaidIntel.ComputeBaseIntel` L695–786; `~buildIntelCardsForTier` L799–866; `RaidIntel.GetIntelPool` L868–887; `RaidIntel.RefreshIntelPool` L889–922; `RaidIntel.ResolveTargetTier` L924–950; +4 мелких |
| `src/server/Services/RecyclerService.luau` | 686 | `~ensureAudioVisualAttachments` L223–281; `RecyclerService.RegisterRecycler` L283–388; `RecyclerService.UnregisterRecycler` L390–399; `RecyclerService.GetRecyclerState` L401–416; `~onRecyclerAction` L434–572; `~stepRecyclers` L574–632; `RecyclerService.Init` L660–684; +13 мелких |
| `src/server/Services/SurvivalService.luau` | 841 | `~spawnLootContainer` L204–260; `~bindCharacter` L296–395; `SurvivalService.ApplyConsumableEffects` L438–472; `~onUseConsumable` L474–529; `~stepStamina` L558–615; `~stepSurvivalLoop` L617–674; `SurvivalService.ApplyBleeding` L676–702; `SurvivalService.AddStamina` L731–745; `SurvivalService.ResetSprintState` L747–761; `SurvivalService.GetStats` L763–775; `SurvivalService.Init` L781–839; +22 мелких |

Меньше 600 строк (читать по grep сигнатур): `BaseGhosts.luau` (192), `BasePieces.luau` (252), `BaseState.luau` (226), `BuildRemotes.luau` (477), `RepairRemote.luau` (296), `ToolCupboardRemote.luau` (236), `BaseService.luau` (517), `BlueprintService.luau` (429), `DefensePlacement.luau` (384), `PlacementChecks.luau` (251), `Sockets.luau` (253), `Stability.luau` (307), `TcReach.luau` (390), `ValidatorShared.luau` (92), `BuildingValidator.luau` (264), `CraftingService.luau` (500), `CreativeService.luau` (246), `BaseSerialization.luau` (491), `DataState.luau` (105), `Migrations.luau` (249), `ProfileSession.luau` (452), `RaidRegistry.luau` (388), `Serialization.luau` (336), `DataService.luau` (381), `DefenseState.luau` (320), `DefenseTargeting.luau` (292), `Traps.luau` (238), `Turrets.luau` (309), `DefenseService.luau` (496), `ExtractionService.luau` (392), `LootPoi.luau` (214), `LootRemotes.luau` (351), `LootState.luau` (316), `LootService.luau` (429), `NpcBrain.luau` (459), `NpcCombat.luau` (196), `NpcCommon.luau` (240), `NpcModels.luau` (565), `NPCService.luau` (500), `RaidDefender.luau` (595), `RaidLifecycle.luau` (587), `RaidOutpost.luau` (579), `RaidPieces.luau` (354), `RaidPlacement.luau` (382), `RaidRemotes.luau` (483), `RaidStash.luau` (509), `RaidState.luau` (388), `RaidService.luau` (527), `ResourceService.luau` (273), `SecurityService.luau` (391), `TeleportService.luau` (535), `VendorModels.luau` (514), `VendorService.luau` (518), `WorldEventService.luau` (276).

## Клиент — контроллеры

| Файл | Строк | Функции и диапазоны |
| --- | --- | --- |
| `src/client/Controllers/BuildingController.luau` | 1953 | `~updateBuildUiVisuals` L393–518; `~raycastStructureUnderCursor` L520–565; `~handleHammerAction` L579–648; `~updateHammerHover` L672–840; `~updatePreviewAndHighlight` L882–1367; `~createBuildingGui` L1369–1684; `~onBaseStateSync` L1686–1727; `~syncModeFromEquippedTool` L1729–1779; `BuildingController.IsBaseMode` L1781–1791; `BuildingController.SetBuildMode` L1801–1826; `BuildingController.Init` L1858–1951; +30 мелких |
| `src/client/Controllers/CombatController.luau` | 673 | `~createCrosshairGui` L115–225; `~computeAimData` L391–440; `CombatController.Init` L553–671; +16 мелких |
| `src/client/Controllers/CraftingController.luau` | 776 | `~refreshRecipeCards` L168–213; `~buildRecipeCard` L257–365; `~createCraftingGui` L367–642; `CraftingController.SetOpen` L648–657; `CraftingController.Init` L689–774; +13 мелких |
| `src/client/Controllers/ProjectileController.luau` | 949 | `~buildFallbackRocketLauncher` L59–133; `~buildFallbackRocket` L135–229; `~buildFallbackArrow` L231–325; `~spawnVisualBallistic` L519–577; `~refreshEquippedVisual` L601–643; `~onProjectileSpawn` L702–753; `~onExplosionEffect` L755–877; `ProjectileController.SpawnLocalProjectile` L879–911; `ProjectileController.Init` L921–947; +14 мелких |
| `src/client/Controllers/RaidController.luau` | 1388 | `~createTargetRow` L150–278; `~createRaidGui` L334–827; `~onRaidListSync` L829–893; `~onRaidHudSync` L895–995; `~onRaidAlarmNotify` L1028–1100; `~tryPlaceExplosive` L1125–1184; `RaidController.OpenTargetList` L1265–1284; `RaidController.CloseTargetList` L1286–1295; `RaidController.Init` L1297–1386; +17 мелких |
| `src/client/Controllers/ToolCupboardController.luau` | 946 | `~refreshUi` L132–395; `~createGui` L397–817; `~onToolCupboardSync` L819–903; `ToolCupboardController.Init` L922–944; +7 мелких |
| `src/client/Controllers/VendorController.luau` | 696 | `~ensureStarterKitCard` L165–254; `~buildOfferCards` L256–386; `~createVendorGui` L388–549; `VendorController.SetOpen` L559–575; `VendorController.Init` L577–694; +7 мелких |

Меньше 600 строк (читать по grep сигнатур): `BlueprintController.luau` (466), `ConsumableController.luau` (88), `DefenseController.luau` (505), `ExtractionController.luau` (200), `GatheringController.luau` (429), `HotbarController.luau` (234), `InventoryController.luau` (78), `InventoryUIController.luau` (427), `LootController.luau` (399), `MovementController.luau` (204), `RecyclerController.luau` (554), `SurvivalHudController.luau` (501), `WorldEventController.luau` (389).

## Shared

| Файл | Строк | Функции и диапазоны |
| --- | --- | --- |
| `src/shared/BuildingGeometry.luau` | 1807 | `BuildingGeometry.ConvertLegacyGridPiece` L184–202; `BuildingGeometry.GetPieceWorldCFrame` L204–218; `BuildingGeometry.CreateModel` L229–874; `BuildingGeometry.ApplyTierVisuals` L878–1032; `BuildingGeometry.ApplyWearVisuals` L1042–1157; `BuildingGeometry.SetDoorOpen` L1159–1171; `BuildingGeometry.AttachDoorPanel` L1173–1200; `BuildingGeometry.GetPieceSockets` L1211–1232; `BuildingGeometry.IsSocketCompatible` L1243–1283; `BuildingGeometry.GetSocketSlotKey` L1285–1301; `BuildingGeometry.ComputeSnappedCFrame` L1303–1358; `BuildingGeometry.InferRotStepFromCFrame` L1360–1386; `BuildingGeometry.DoesPieceOccupySocket` L1388–1421; `BuildingGeometry.GetOverlapBoxes` L1423–1529; `BuildingGeometry.CheckParallelWallStacking` L1540–1608; `BuildingGeometry.IsNoBuildInstance` L1610–1629; `BuildingGeometry.CheckWorldOverlap` L1740–1805; +18 мелких |
| `src/shared/Types.luau` | 1006 | `Types.IsValidShotRequest` L896–934; `Types.IsValidExplosionRequest` L936–950; `Types.IsValidTransferPayload` L952–991; `Types.IsValidBuildPlaceArgs` L993–1004; +12 мелких |

Меньше 600 строк (читать по grep сигнатур): `Ballistics.luau` (421), `BaseSerializer.luau` (483), `Config.luau` (278), `BuildingConfig.luau` (478), `Consumables.luau` (68), `Defenses.luau` (111), `Explosives.luau` (22), `Items.luau` (300), `LootTables.luau` (160), `Nodes.luau` (37), `NPCs.luau` (160), `Projectiles.luau` (61), `Recipes.luau` (518), `Recycling.luau` (257), `Tools.luau` (46), `Vendors.luau` (280), `Weapons.luau` (122), `Janitor.luau` (71), `Net.luau` (137), `Signal.luau` (90).

## Точки входа

Меньше 600 строк (читать по grep сигнатур): `init.client.luau` (19), `init.server.luau` (40).
