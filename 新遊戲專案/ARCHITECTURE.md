# 怪物之路 Architecture

版本：v0.3.7（承 v0.3.6；**補**：§E-7 Boss 地板電報改為圓形內擴 + 戰鬥技能特效地基 `BattleSkillFxPlayer`／程序化模板／三軌手繪管線）
引擎：Godot 4（直式 360x640）

## 文件索引導覽（動畫名防雷）

- 規範主文（工程鐵則）：本檔 **§F-1 `AnimatedSprite2D 動畫名防雷`**
- 設計向說明（美術／企劃可讀）：`DESIGN_BIBLE.md` **§12.2.1 `AnimatedSprite2D 安全規範`**
- 主殼與 root 座標系脈絡：`docs/SUBVIEWPORT_ROOT_CANVAS_CONTRACT.md`（並對照本檔 **§E-6 / §E-6.1 / §E-6.2**）
- **HTML5 Export 三大雷點**（DirAccess / SubViewport free() / anchors 時機）：本檔 **§E-8**
- AI 接手入口：`AI_PROJECT_MAP.md`（必讀契約）與 `AI_SESSION_OPENING.md`（開工前必讀）

## 願景羅盤與 Domain 對照

- **權威文件**：序章 1-1～1-7 的敘事節奏、教學觸發與系統串聯，以專案根目錄 `VISION_EXPERIENCE.md` 為準；本檔描述**程式邊界與事件契約**，不複製全文劇情。
- **四階段 ↔ Domain**（便於對照需求與實作）：

| 願景階段 | 關卡範圍 | 主要 Domain | 程式上關鍵鉤子 |
|----------|----------|-------------|----------------|
| 覺醒與初試 | 1-1～1-2 | Narrative、Battle、Persistence | `dialogue_completed`、體力進關、精華掉落與結算、進化 UI（夢想的櫥窗／分歧預覽） |
| 世界擴張 | 1-3～1-6 | Battle、Economy | **`BattleSignals.battle_weather_applied`**、Boss 稀有掉落、商店解鎖提示（News Bar 語意）、材料引導回關卡 |
| 策略挫折與養成循環 | 1-7 | Battle、Economy、Home、Persistence | `stage_failed` + 三選一建議、`GameFlow` 導向刷關／甜點店／進化線、家園種植與 `pet_evolved(is_special)` |
| NPC 紙娃娃與伏筆 | 貫穿商店街 | Narrative、UI | `npc_paper_doll_mode_requested`、NPC 動態立繪資產鍵；**對話中之大立繪**與木框同座標系（§E-6、`NpcDialoguePresenter`） |

- **Home（家園）**：願景中與 Economy、Persistence 強耦合（種子、田地「燈燈燈」、展示寵物互動、引導回訪）。架構上視為 **跨 Domain 場景**：讀取 `ItemResource`／作物資料、透過 **`ProgressionSignals`**（展示寵刷新）、`SignalBus`／`GameFlow` 與 Shell 其他分頁協調，**不**在農田腳本內直接改寫戰鬥或進化內部狀態。

## 五大鐵則

1. **全資料驅動**：所有玩法數值（傷害、冷卻、掉落、體力、天氣權重）必須進入 Resource 或設定檔，禁止硬編碼常數。
2. **系統解耦**：系統間只透過 **對應總線**（`EconomySignals`、`StageSignals`、`BattleSignals`、`ProgressionSignals`）、`SignalBus`（導航／對話／存檔等）或明確介面呼叫，禁止跨系統直接讀寫內部狀態。跨場景 **導航意圖**（主殼分頁、家園商店類型、世界地圖關卡焦點、進化素材焦點）優先走 `SignalBus` 的 `game_flow_*_requested` 訊號，由 `GameFlow` Autoload 訂閱後寫入佇列；`GameFlow` 的 **`consume_*` 僅由白名單消費端讀取**（見下文「跨場景導航」），避免 UI 與佇列雙寫。
3. **即時制秒制**：所有戰鬥持續時間單位固定為秒（`float`），禁止「回合」語義進入程式碼。
4. **存檔單一真相**：玩家進度由 `SaveManager`（`user://save_data.cfg`）集中讀寫，其他系統只能請求保存，不自行落地檔案。**寵物 roster／出戰順序**僅以 `SaveManager` 的 `pets`、`player.battle_party_order` 等區段為權威；**家園作物**僅透過 `FarmGrid` 呼叫 `SaveManager.set_farm_slots` 與 `request_save` 落地，禁止平行維護第二份田格狀態。
5. **可替換骨架**：本階段僅建立資源結構與管理器骨架；若需要其他系統，只保留呼叫介面與事件，不實作對方內部邏輯。

## 場景可視化與直覺編輯契約（憲法級）

此章為硬規範：接下來的 NPC 紙娃娃、戰鬥寵物技能特效、家園互動，必須走「可視化優先」。

**主美／Cursor 協作索引（請工程與 AI 先看）**

- **「盡可能可視化」**的正式位置就是**本章全文**（A～G 與座標系 E-x）：Scene-first、`@export`、編輯器可預覽、禁止把美術要調的東西只塞在程式常數裡；**過渡期**至少遵守 **§C-1**（具名常數集中，禁止函式內散落魔術數字），再漸進接到 Inspector／`@tool`。
- **NPC 與全螢幕對話同框**時，另讀 **§E-6**（root 立繪層）與 **§E-6.1**（場景內可保留**完整** `AnimatedSprite2D` + Resource 當錨點與編輯器預覽，**不必**改成空 `Marker2D`）。
- **Cursor／工程預設**：在「有立繪／紙娃娃／站位」的需求上，**優先**在 `.tscn` 放可見節點與 Resource 綁定；**只有**在使用者或文件**明文**要求「僅錨點、不要場景內精靈」時，才採空 `Marker2D` 方案。

- **座標一致性警告**：凡是「編輯器看起來對、進遊戲看起來歪」的問題，先檢查父子層級、背景縮放策略與 NodePath 綁定是否一致；不要先用 offset 補丁或懷疑存檔。

### A. Scene-first（優先場景，不優先函式）

- 2D 世界互動（怪物站位、作物格、NPC 互動區、傳送區、技能落點區）必須優先以 `.tscn` 節點表達。
- 禁止把空間資訊只藏在程式常數（如純 `Vector2(...)` 陣列）而無場景對位入口。
- 允許程式 fallback，但場景節點必須是單一真相。

#### A-1. 美術可視化作業硬規範（戰鬥/UI/特效）

> 本條為主美需求的「憲法級補強」：**可在 2D 編輯器直接看到、直接拖拉**，不是加分項，是預設交付型態。

- **戰鬥 HUD（技能槽、血條、提示字、錨點）**：預設放在 `BattleScene.tscn` 可見節點；可調整位置的元素不得只靠 runtime `new()` 才出現。
- **優先場景實例**：可重用 UI/演出元件應以 `PackedScene` 實例掛入主場景（例如技能槽）；避免把版面與位置硬寫在程式內。
- **UI 位置真相**：若策劃/美術需反覆調位，位置真相必須在場景節點（`Control`/`Node2D`）而非函式內常數；程式僅更新數值與狀態。
- **動畫來源規範**：角色/特效動畫必須走 `SpriteFrames`/`AnimationPlayer`/`.tres` 資源；禁止以「掃資料夾檔名」作為正式動畫管線。
- **可視化驗收門檻**：凡 PR 涉及美術調位，至少要能在編輯器中直接選取該節點並預覽結果；若做不到，視為規格未完成。

**A-1.1 最終執行條款（不可回退）**

- 本專案後續開發以「**可視化可編輯**」為預設流程；不得回退成「執行期動態生成、編輯器看不到」作為正式方案。
- 任何新功能若違反 A-1，視為 **Bug/規格未完成**，不可標記 Done。
- AI/工程在實作前，必須先確認：主美是否能在 `BattleScene`（或對應主場景）直接看到節點並拖曳調位。
- 如需臨時 fallback（純程式生成），PR 必須同時附回補計畫（回補場景節點與資源化）與預計時程。

### B. 可視化互動區（Area/Collision）必備

- 可點擊、可接觸、可觸發、可阻擋的區域，原則上要有 `Area2D`/`CollisionShape2D` 或 `CollisionPolygon2D` 可視化。
- 若暫時不能上碰撞，至少提供 `Marker2D` + debug overlay，讓設計可在編輯器看位置與範圍。
- PR 不得以「先 hardcode 再說」長期留存；需補回可視化節點。

### C. Inspector 可調（@export）必備

- 可預期會反覆調整的參數（範圍、時間、偏移、冷卻、特效尺寸、錨點）必須 `@export`。
- 禁止把策劃/美術需要調的參數寫死在函式內。
- NodePath 綁定優先於深層 `get_node("...")` 字串硬抓取。

### C-1. 具名常數與調參漸進（禁止散落魔術數字）

- **禁止**在函式深處留下一串裸數字／裸 `Vector2(...)` 當「唯一調參入口」卻無語意（例如飛行秒數、終點縮放倍率、懸浮距離）；維護與 code review 時難找、難 grep、難交接。
- **最低標準（過渡期）**：至少改為**檔頭或區塊旁**的 **`const` 具名常數**（建議前綴語意化，如 `PROLOGUE_LIGHTBALL_*`），並用**一行註解**標明單位（秒、像素、比例）與用途。
- **目標態（與 §C／§D 對齊）**：策劃／美術會反覆試的數值，最終應落到 **`@export`**、**Resource／子資源**，或專用調參場景；需要「不進遊戲就看到動態」時，補 **`@tool`** 或等價編輯器預覽。
- **與既有程式的關係**：不要求為達標一次性大重構；**新場景／新互動／新演出段落**優先遵守；舊段落在動到該檔時再漸進收斂即可。
- **長期願景**：同類演出參數盡量集中到**可在 Inspector 編輯**的單一來源，並在文件標註預覽路徑（見 **§D**、**§E-6.1**）。

### D. 編輯器即時預覽（@tool）優先

- 以下類型優先補 `@tool` 或等價預覽能力：
  - NPC 紙娃娃對位（頭飾、表情、層級）
  - 寵物技能特效落點/範圍
  - 家園格點、作物生長視覺錨點
- 目標：調整後不必每次進遊戲跑完整流程才看結果。

### E. 座標系契約（特效必讀）

- 世界特效（跟角色/地圖同步）使用 world-space，掛在世界層容器。
- UI 特效（固定螢幕）使用 screen-space，掛 `CanvasLayer`。
- 禁止用手動 offset 修正錯誤座標系；必須先修父節點與座標轉換。

#### E-1. 家園農地對位硬規範（本次偏移事故結論）

- `FarmGrid` 必須是 `MainBg/FarmWorld` 的子節點，`Grid` 必須是 `FarmGrid` 的直系子節點；**種植格**必須掛在 `FarmGrid/Grid` 之下（目前場景為 `PlantSlot1`～`PlantSlot15`，`FarmPlantSlot.tscn` 實例；舊稿或討論中的 `PlotSlot*` 與此為**同一層級語意**的泛稱，以 `HomesteadScene.tscn` 實際節點為準）。
- `FarmWorld` 不可任意改名（例如帶 `#` 的臨時名稱）或脫離 `MainBg`；否則 `@onready`/`%UniqueName`/`$Path` 會失效，直接導致 null 與錯位誤判。
- 若需要移動/重掛節點，先同步更新腳本 NodePath，再驗證場景內 `FarmGrid -> Grid -> PlantSlot*` 層級完整。
- 農地視覺對位調整時，優先調 `PlotSlot`/`CropAnchor` 與背景對位，不以 runtime 縮放補救座標。

#### E-2. 背景顯示策略（避免「看起來作物飄走」）

- `MainBg` 的 `TextureRect.stretch_mode` 會影響「背景像素位置」與「世界節點座標」是否同一基準。
- 若農地世界座標是固定像素（目前做法），背景需採可預期的縮放策略（現階段使用 `scale`），避免 `keep_aspect_centered` 類模式在不同尺寸下造成視覺基準漂移。
- 對位問題先判斷「節點真座標是否一致」再判斷「背景呈現是否偏移」；不要先懷疑存檔或作物邏輯。

#### E-3. 快速排錯流程（必走）

1. 先看 `PlantSlot*`（或 `PlotSlot` 泛稱）、`CropAnchor`、`SlotVisual`、`Sprite` 的 global 座標是否一致。  
2. 若一致但畫面仍偏：檢查 `MainBg.get_global_rect()`、`stretch_mode`、`FarmWorld` 父節點是否為 `MainBg`。  
3. 若節點找不到（`%FarmGrid`、`$Grid`）：先修場景樹層級與命名，再談座標。  
4. 修完後回歸：播種、發芽、成熟三階段都要在土塊上；再關閉 debug log。  

#### E-4. 物理層命名（暫定表）

- 本表與**場景內** `collision_layer`／`collision_mask` 實際設定對齊；`project.godot` 的 `[layer_names]` 用於編輯器顯示名稱，新增層時請**同步**補欄位與下表。
- `scenes/farm/FarmPlotSlot.tscn`：**舊場景／備用**格點資產（亦使用 bit 8）。**主線家園**以 `FarmPlantSlot.tscn`（`HomesteadScene` 之 `PlantSlot*`）為準；新功能勿預設綁定 `FarmPlotSlot`，除非你刻意銜接遺留場景。

| Layer bit | 名稱 | 用途 |
|-----------|------|------|
| 8 | `FarmSlotPick` | 家園田格 `Area2D`（`FarmGrid`／`FarmPlantSlot`；舊案見 `FarmPlotSlot`），`collision_mask=0`，供點選／距離邏輯；其餘層位待專案擴充時補齊。 |

#### E-5. Y-Sort／戰鬥地形（適用範圍）

- **戰鬥場景**：無地形障礙與推擠需求時，不要求全域 `y_sort` 或「大地圖式」物理分層；定點演出以 `PetAnimController`（`scripts/battle/states/` 內 **狀態類別** 處理待機／攻擊／受擊／死亡／大招演出）與 `BattleConfigResource` 為準；`BattleManager` 在 `await` 後以世代號檢查避免場景卸載殘留邏輯。
- **async 檢查分層**：`_play_cut_in_and_pause` 內部已在各段 `await` 後補 `is_inside_tree()` 與世代（`_async_flow_epoch`）判斷；`trigger_player_ultimate` 外層以世代、`is_processing()`、`is_instance_valid(caster)` 為主，不重複在每一層列舉相同 guard，避免文件與程式雙重冗餘敘述。
- **主殼直向 UI**：若未新增可自由走動的俯視大地圖，**不強制**專案級 Y-Sort 聖經；未來若新增該類場景，再於本節附錄補「容器／z_index 契約」。

#### E-7. 3×3 格位走位戰鬥合約（2026-04-16 落地；**2026-04-17** 補圓形電報 + 技能特效地基）

> **動機**：在現有 ATB 自動戰鬥框架下，以最小成本引入格位走位與 Boss 電報機制（參考直式格位戰鬥類型節奏）。以下為模組邊界與互動規則（電報視覺與技能 FX 以表內最新版為準）。

**模組清單與職責**

| 腳本 | 類型 | 職責 | 單一真相 |
|------|------|------|----------|
| `scripts/battle/BattleGridManager.gd` | `Node` | 9 格世界座標計算、角色占位讀寫（`_grid_actors[9]`） | 格位狀態 |
| `scripts/battle/BattleTelegraphLayer.gd` | `Node2D`（掛在 `BattlefieldRoot`，與棋盤同座標系；`z_index` 抬高） | 每格一個 `BattleCellCircleWarning`：`show_warning(idx, dur)` 顯示**圓形外圈 + 內填隨 windup 由小長大**；`clear_warning(idx)`／`clear_all()`；計時用世代號避免重疊 timer 誤清 | 視覺電報 |
| `scripts/battle/BattleCellCircleWarning.gd` | `Control` | 單格 `_draw` 圓形警示（外弧固定半徑、內圓半徑插值）；由 `BattleTelegraphLayer` 持有 | 電報子元件 |
| `scripts/battle/skill_fx/BattleSkillFxPlayer.gd` | `Node`（`BattleScene` 同層，預設 `battlefield_root_path` → `BattlefieldRoot`） | `spawn_procedural_by_id`／`spawn_procedural_template`、`await play_anim_tracks`（三軌 `SpriteFrames`） | 戰鬥內技能／大招特效掛載點 |
| `scripts/battle/skill_fx/SkillFxProceduralTemplate.gd` 等 | `Resource` + `Node2D` runner | 內建煙／火／雨／扇形／裂縫／警示圓線等程序化 `_draw` 短特效；模板字典見 `SkillFxProceduralLibrary` | 寵物技能特效參考實作 |
| `scripts/battle/skill_fx/SkillFxAnimTracksResource.gd` + `SkillFxAnimPipelinePlayer.gd` | `Resource` + `Node2D` | 手繪三軌：**預警 → 施放 → 命中**（每軌可空或秒數 0 跳過）；動畫名空則用該 `SpriteFrames` 第一個動畫 | 手繪序列管線 |
| `scripts/battle/BattleDragController.gd` | `Node` | 觸控／滑鼠 press-move-release，分流拖曳走位（≥12px）與 Tap 大招（<180ms + <12px） | 輸入調度 |

**呼叫流程**

```
輸入 → BattleDragController
         ├─ Tap → BattleManager.can_trigger_ultimate(idx) → BattleManager.trigger_player_ultimate()
         └─ 拖曳結束 → BattleGridManager.try_move_actor(actor, target_idx)
                           └─ 成功時呼叫 actor.set_home_position(new_pos)

Boss ATB 滿 → BattleManager._play_enemy_ultimate()
                ├─ 隨機選已占格位 → BattleTelegraphLayer.show_warning(idx, 2.0s)
                ├─ await 2.0s（windup_sec）
                └─ _resolve_skill_targets("grid_cell") → 查 BattleGridManager.actor_in_cell(idx)
                     └─ 若格空（玩家已閃）→ miss；若有人 → 承傷
```

**鐵則**

1. **格位狀態單一真相**：`BattleGridManager._grid_actors` 是唯一占位記錄；任何拖曳、死亡移除、波次重置必須透過 `register_actor` / `remove_actor` / `try_move_actor` / `clear_all_actors`，禁止外部直接改陣列。
2. **電報層不持有遊戲狀態**：`BattleTelegraphLayer` 只管視覺；「這格有沒有角色」不在電報層查，查格位狀態走 `BattleGridManager`。
3. **ATB 鎖定**：`BattleManager._tick_team_atb()` 中，`actor.is_casting_ultimate == true` 時 `atb_value` 不累積；`_try_enemy_ultimate()` 若 `enemy.is_casting_ultimate` 則直接 return false，防止多重觸發。
4. **拖曳輸入邊界**：`BattleDragController.GRID_REGION`（`Rect2`，`@export` 可調）限制輸入只在格位區域響應，避免誤觸 BottomBar 技能列。
5. **格位座標 `@export`**：`BattleGridManager` 的 `grid_origin_x/y`、`cell_w/h` 皆為 `@export`，在 Inspector 調整無需改程式。

**下一波擴充預留**

- 多排敵人（未來）：`BattleGridManager` 可擴充為雙陣列（enemy_grid / ally_grid），電報邏輯不變。
- 格位特效（落地前）：`BattleTelegraphLayer.show_warning(cell_idx, duration)` 語意不變；視覺已為圓形內擴（見上表）。未來可加第三參數 `color` 或改為讀 `BattleConfigResource` 區分毒霧／冰凍等。
- **戰鬥技能特效**：`BattleManager.get_battle_skill_fx_player()` 取得 `BattleSkillFxPlayer`（`BattleManager.battle_skill_fx_player_path` 預設 `../BattleSkillFxPlayer`）。程序化 id：`smoke`、`fire`、`rain`、`fan_wave`、`fissure`、`warning_circle`、`warning_line`。空白三軌 Resource 範例：`data/skill_fx/skill_fx_anim_tracks_empty.tres`。
- 寵物血條 / 大招提示（next step）：見 `PROJECT_STATUS.md` 工程 backlog「戰鬥下一波視覺強化」。

---

#### E-8. HTML5 Export 常見雷點（2026-04-16 落地，itch.io 測試歸納）

> **動機**：Godot 4 匯出 HTML5（WebGL）與桌面版行為差異顯著，以下三個雷區在同一次 itch.io 測試中同時引爆，統一記錄以防後續迴歸。

---

**雷點①：DirAccess instance API 在 PCK 虛擬檔案系統失效**

- **症狀**：`「繼續」按鈕閃退`（新遊戲不崩，有農田存檔才崩）；背包作物顯示文字按鈕而非圖片。
- **根因**：`DirAccess.open("res://…")` 取得的 instance 在部分 Godot 4.x HTML5 導出的 PCK 虛擬檔案系統中，`list_dir_begin()` / `get_next()` 無法正確遍歷子目錄，回傳空陣列。`FarmCropResource` 定義全部遺失，已種植農田存檔在讀取時 null ref。
- **修復**：改用靜態 API。

```gdscript
# ❌ 在 HTML5 可能失效
var d := DirAccess.open(dir_path)
d.list_dir_begin()

# ✅ HTML5/PCK 安全
var files := DirAccess.get_files_at(dir_path)
var dirs  := DirAccess.get_directories_at(dir_path)
```

- **已修復檔案**：`HomesteadScene.gd`、`ShopManager.gd`、`BgmManager.gd`、`WorldMapManager.gd`。
- **硬規範**：新增任何掃描 `res://` 資源目錄的函式，**必須**使用靜態 `DirAccess.get_files_at()` / `DirAccess.get_directories_at()`；禁止以 instance API 遍歷 `res://` 子目錄。

---

**雷點②：`queue_free()` 導致 HTML5 WebGL 雙渲染目標崩潰**

- **症狀**：切換 MainShell 分頁（序幕光球飛完切戰鬥、點商店）時閃退；桌面端正常。
- **根因**：`MainShell._clear_content()` 以 `queue_free()` 刪除舊 `SubViewportContainer`，Godot 將實際釋放延遲至幀尾。若同幀立即呼叫 `_push_scene()` 建立新 SubViewport，**舊新兩個 SubViewport 在同一幀共存**，HTML5 WebGL 渲染後端無法同時管理兩個渲染目標，觸發崩潰。
- **修復**：

```gdscript
# ❌ 延遲釋放，與新 SubViewport 同幀共存
child.queue_free()

# ✅ 立即釋放，同幀不共存
child.free()
```

- **已修復檔案**：`MainShell.gd` → `_clear_content()`。
- **硬規範**：凡是「清除舊 SubViewportContainer 後同幀建立新的」，一律用 `free()`；不可用 `queue_free()` 搭配立即建立。若需非同步收尾（如淡出動畫後才刪除），必須等動畫結束後才建新的，或改用 hide/show 複用現有 SubViewport。
- **現況**：`MainShell.tscn` 內為 **單一固定** `TabSubViewportContainer`／`TabSubViewport`；切分頁僅 `free()` 子場景後掛入新場景，**不再**動態建立／銷毀整顆 SubViewport，從結構上避免同幀雙渲染目標；`_clear_content()` 仍須對子場景用 `free()` 而非 `queue_free()` 後同幀加新場景。

---

**雷點③：`set_anchors_preset()` 在未入樹時計算 offset 偏差**

- **症狀**：家園、戰鬥地圖整體偏左；頂底欄與部分 root 層角色（媽媽、嘟嘟）位置正常，只有 SubViewport 內容偏移。
- **根因**：`SubViewportContainer.set_anchors_preset(PRESET_FULL_RECT)` 若在 `add_child()` **前**呼叫，節點尚未掛入父節點，`size = (0, 0)`，Godot 以 0 計算 anchors offset，實際入樹後父容器尺寸不為零，但 offset 已固定，造成偏位。
- **修復**：

```gdscript
# ❌ add_child 之前設 anchors，offset 算在 size=0 上
subvp_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
content_host.add_child(subvp_container)

# ✅ 入樹後才設，以父節點真實尺寸計算 offset
content_host.add_child(subvp_container)
subvp_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
```

- **已修復檔案**：`MainShell.gd` → `_push_scene()`（歷史：動態建立容器時須入樹後設錨點）。**現況**：`TabSubViewportContainer` 已寫在 `MainShell.tscn`，與頂欄同為編輯器靜態錨點／`MarginContainer` 子項排版，**不再**於執行期對該容器呼叫 `set_anchors_and_offsets_preset`。
- **硬規範**：凡**執行期** `new()` 出來再掛樹的 `Control`，所有 `set_anchors_preset()` / `set_anchors_and_offsets_preset()` 呼叫仍**必須在 `add_child()` 之後**，否則在 HTML5 寬螢幕等環境會出現偏移。

---

**快速排錯矩陣（HTML5 疑似崩潰時優先查）**

| 症狀 | 首查位置 | 根因類型 |
|------|----------|---------|
| 「繼續」崩潰、新遊戲正常 | 資源掃描函式是否用 `DirAccess.open()` instance | 雷點① |
| 桌面正常、HTML5 切分頁崩潰 | `_clear_content()` 是否用 `queue_free()` | 雷點② |
| 內容偏左、頂底欄正常 | `set_anchors_preset()` 呼叫是否在 `add_child()` 前 | 雷點③ |
| 背包作物只見文字按鈕 | 同雷點①：`FarmCropResource` 未載入 | 雷點① |

---

#### E-6. NPC 對話立繪：必須與對話 UI 同座標系（root `CanvasLayer`，2026-04 落地）

> **動機**：此問題曾長期卡住（家園叫媽媽時立繪與木框對不齊、Y 偏移、序章與日常表現不一致、Dim 層級造成「框亮人暗」等）。以下為**跨專案可複製**的架構決策與雷區紀錄，供主策／美術交接後工程**優先依此搭骨架**，避免再在 SubViewport 內「硬調 offset」當主解法。

**為什麼會歪**

- 主殼分頁內容在 **`SubViewport`（邏輯 360×640）** 內渲染，再經 **`SubViewportContainer.stretch`** 映射到 `ContentHost` 的螢幕矩形（頂底欄外一塊區域；見 `docs/SUBVIEWPORT_ROOT_CANVAS_CONTRACT.md`）。
- **`NpcDialogueUI`** 掛在 **root** 的 **`CanvasLayer`**（本專案 `PresentationDirector.LAYER_DIALOGUE`，**120**），座標語意是**整個應用視窗**（或 root viewport 之螢幕像素），**不是** SubViewport 內的邏輯座標。
- 因此：在場景樹裡用「同一組設計稿數字 (x, y)」同時放木框（root）與立繪（SubViewport 內），**不能**保證螢幕上對齊；若將同顆 NPC `reparent` 到 root 演員層、日常又留在 SubViewport 內，會出現**雙軌**與視覺漂移（歷史反模式；現已禁止，見 **§E-6.2**）。

**本專案現況作法（怪物之路）**

- **`NpcDialoguePresenter`**（Autoload）在 `_ready` 建立**常駐** root 層 **`CanvasLayer`**（`PresentationDirector.LAYER_THEATER_ACTORS`，**118**，節點名 `NpcPortraitLayer`），其下 **`NpcPortraitRoot`（`Node2D`）**。
- **序章劇場**：早餐可點道具、嘟嘟、光球等掛在此 root 子樹；**媽媽**為 **`MOM_NPC_SCENE` 在 118 層另行實例**（`MomTheaterPrologue`），場景內 `MomNpc` 僅錨點、**不** `reparent`（見 **§E-6.2**）。**118** 層仍常駐，`_theater_end` 不整層 `queue_free`，僅釋放 116／117 等劇場專用層並隱藏／清空演員子節點。
- **家園「叫媽媽」**：場景內 **`MomNpc` 為錨點**（執行時隱藏場景實例，讀其 `global_position`／`global_scale`／`global_rotation`）；玩家所見為 Presenter 以 **`MOM_NPC_SCENE` 實例**掛在 `NpcPortraitRoot`。編輯器內仍建議保留**完整立繪**排版，見 **§E-6.1**（非「只能空錨點」）。
- **公開介面**（商店等多 NPC 時複用同一模式）：`show_npc_portrait_bust_at_anchor(anchor: Node2D, bust_scene: PackedScene) -> Node`、`hide_npc_portrait_bust()`、`is_homestead_mom_call_active()`（防連點）；實作見 `managers/NpcDialoguePresenter.gd`。
- **Dim／劇場模式**：非劇場全屏 Dim 與演員層疊法見 `docs/THEATER_VS_HOMESTEAD_LINES.md`；家園短對話仍以 `set_theater_mode(true)` 關閉對話樹內建 Dim，避免壓暗 SubViewport 內錨點（歷史問題已記錄於該檔與本節）。
- **主按鈕攔截契約（倉庫/互動對話）**：`NpcDialogueUI` 提供 `primary_action_pressed(dialogue_id)` 與 `set_hold_on_last_line_primary_action(bool)`；當需自訂「最後一句主按鈕」行為（如先播媽媽淡隱、或確認種植不收框）時，外層流程必須先啟用 hold，再由業務腳本決定何時 emit/close，避免內建 `_on_next_pressed` 先行自動關閉造成閃框或時序錯位。

**鐵則（建議列為新專案預設，除非產品明文改契約）**

1. **凡與「root 級全螢幕／整窗」對話木框同框的 NPC 大立繪**，其**可見**精靈／`AnimatedSprite2D` 必須掛在與 **`NpcDialogueUI` 相同 viewport 座標系**的節點下（本專案 = Presenter 管理的常駐 **118**；名稱可改，層級與 `PresentationDirector` 表需同步）。
2. **`SubViewport` 內分頁場景**負責：**按鈕／觸發**與**錨點**（見下 **E-6.1**：錨點可以是**帶完整 `AnimatedSprite2D` + Resource 的 `NpcActor2D` 實例**——編輯器預覽用；執行時由 Presenter 在 root 複製顯示）。**不**承擔「對話進行中**實際畫在螢幕上**的那個立繪」的最終合成（除非整殼 1:1 像素契約，見 `SUBVIEWPORT_ROOT_CANVAS_CONTRACT.md`）。
3. **禁止**在未做座標變換的前提下，假設「設計座標 (166, 259) 在 SubViewport 與在 root UI 上代表同一螢幕位置」。
4. NPC **僅對話／交易／氣泡、無場景碰撞、無與田或障礙物互動**時，**優先**本模式；`MainShell` 已固定單一 `TabSubViewport` 僅換子場景，仍避免把演員在 **SubViewport ↔ root** 間 `reparent` 當唯一真相。
5. **跨 `SubViewport` 與 root `CanvasLayer` 的演員顯示**，一律遵守 **§E-6.2**：**禁止**以 `reparent()` 搬運「唯一一顆」場景節點當真相；**必須**錨點留在分頁場景、在目標座標系 **`instantiate`** 副本並對齊（`get_global_transform_with_canvas()` 等），演畢釋放副本。**多節點、調資源、可視化** 優先於 **少節點、硬搬樹**。

**雷區／反模式（審 code review 時對照）**

- 在 `HomesteadScene`／商店場景內對 **`MomNpc` 類節點 `visible = true`** 播大立繪，同時用 root 上 **`NpcDialogueUI`** 播台詞，卻未統一座標系或層級。
- **禁止**再以序章為由把 NPC `reparent` 到 root 演員層（見 **§E-6.2**）；若新流程仍將「同一實例」跨 viewport 搬動，會造成**雙軌**與視覺漂移。
- 非劇場下仍讓 **`NpcDialogueUI` 內建全屏 `Dim`** 與 SubViewport 內角色同幀顯示，出現「框亮、角色像在濾鏡下變暗」。
- 在 **`open_dialogue` 之後**插入長 **`await`（如等動畫）**，**才**開始 `await dialogue_completed`；若玩家已在該段按完對話，可能**錯過** `dialogue_completed` 訊號，後續 `visible = false`／`hide_npc_portrait_bust()` 不執行（本專案以 `if ui.visible:` 等條件防死等，類似模式新流程須再檢查）。

**美術／策劃協作**

- 錨點在場景內**可視化**調整即可；與木框的相對關係由工程在 root 層保證。商店 2～3 名 NPC 時：各放錨點 + 各一 `PackedScene`，呼叫同一套 `show_npc_portrait_bust_at_anchor`。

##### E-6.1 美術工作流：編輯器即時預覽（不必改成「只有空 Marker」）

- **可以、也建議**在分頁場景裡放**完整**的 NPC 節點（例如 `MomNpc.tscn` → `NpcActor2D` + `AnimatedSprite2D`），在 Inspector 綁好 **`NpcResource`**（`npc_data`）、`SpriteFrames` 會依 Resource 路徑載入；在編輯器選 `AnimatedSprite2D` 即可切動畫預覽，頭飾／表情軌道仍走美術在資源裡做好的設定。
- **「錨點」語意** = 這顆場景內節點的 **`global_position`／`global_scale`／`global_rotation`** 在執行時被 Presenter 讀取，用**同一套 `PackedScene`** 在 root **118** 再實例一隻給玩家看；**外觀資料仍只有一份**（場景 prefab + `NpcResource`），不是另做一套神秘座標。
- **執行時**：家園「叫媽媽」等流程會把場景內那隻**隱藏**（避免與 root 複本重疊或雙座標系），玩家只看 118 上的複本；編輯器裡你照常調場景內那隻的位置／縮放即可對齊背景與按鈕。
- **交易按鈕、氣泡、田邊 UI**：本來就是 `Control`／`Button`，留在 SubViewport 內編排即可，與立繪錨點分開；複雜版面在編輯器一眼能看完。
- **若堅持只用 `Marker2D`**：可以，但失去動畫與紙娃娃預覽；除非搭配自製 `@tool` 外掛或子視窗預覽，否則不建議給主美排主流程。

##### E-6.2 鐵則：禁止跨 viewport「一顆節點搬來搬去」（`reparent` 當唯一實例）

> **動機**：動畫、NPC、寵物在本專案皆已 **Resource／`PackedScene` 資料驅動**；多實例一份的代價主要是節點與資源參照，並非整包貼圖複製。以 `reparent()` 把**同一顆**場景節點在 **`SubViewport` 分頁內容**與 **root `CanvasLayer`（對話／劇場／整窗 UI）** 之間搬動，省下的通常只有少寫幾行 `instantiate`，卻引入 **canvas 鏈、縮放、HTML5／WebGL 時序** 等難預測成本；與「可視化編輯、資源複用」的既定方向相反。

**硬規範（審 code review 與新功能一律適用）**

1. **禁止**為了在 root 上與 `NpcDialogueUI` 等同框演出，將 **`SubViewport` 內場景**的 NPC／寵物／任何**帶繪製**的演員節點 **`reparent` 到 `PresentationDirector` 所建 `CanvasLayer`**（或反向再搬回），當作「全世界只有這一顆節點」的唯一真相。
2. **必須**：場景內保留 **錨點**（可為完整 `NpcActor2D` + `AnimatedSprite2D` + Resource，見 **§E-6.1**）；在 **目標座標系** 以 **`PackedScene.instantiate()`** 建立演員**副本**，結束後 **`queue_free()`**（或專案內等價生命週期）；錨點的 `position`／`visible` 僅表「邏輯與編輯參考」，不承擔跨 viewport 搬運。
3. **對齊方式**：副本掛上目標父節點後，以錨點的 **`CanvasItem.get_global_transform_with_canvas()`**（或 Presenter 內與契約一致之 helper）對齊螢幕上的視覺位置；**禁止**依賴 `reparent(..., true)`「保留全域變換」當跨 viewport 的懶人解法。
4. **與「五大鐵則」之關係**：本條是 **§「場景可視化與直覺編輯契約」** 下、**§E-6** 的**執行級補強**——**多節點、調資源、可視化** 優先於 **少節點、硬搬樹**。

**允許的 `reparent`（不構成本條例外漏洞）**

- **同一 `Viewport` 內**調整父子關係（例如家園將 `MomNpc` 掛到 `MainBg` 與農地座標一致：`_reparent_mom_npc_under_main_bg_if_needed`）——**不得**藉此「先掛進 SubViewport 再一步步挪到 root」規避第 1 點。

**實作溯源**

- `managers/NpcDialoguePresenter.gd`、`scripts/HomesteadScene.gd`（`MainBg/MomNpc` 錨點、`_reparent_mom_npc_under_main_bg_if_needed` 與農田座標系分離）、`managers/PresentationDirector.gd`（layer 常數）。
- 堆疊、輸入、與底欄關係：`docs/SUBVIEWPORT_ROOT_CANVAS_CONTRACT.md`、`docs/THEATER_VS_HOMESTEAD_LINES.md`。

### F. 對 NPC 紙娃娃與技能特效的落地要求

- **NPC 紙娃娃**：至少要有可視化錨點節點（身體/頭/飾品）與可替換資源槽位，不可只在腳本內拼接座標。**與 root 對話木框同框的大立繪**顯示架構見 **§E-6**。
- **戰鬥技能特效**：至少要有可視化施放原點、命中區或落點 marker，避免純函式調參。
- **互動文案提示**：需有可視化錨點（提示泡泡或 UI 跟隨點）而非固定魔法數字。

#### F-1. AnimatedSprite2D 動畫名防雷（新增，憲法級）

> 目的：避免再次出現 `set_animation: There is no animation with name 'xxx'` 類警告，特別是 NPC 場景資源調整或刪除後的殘留問題。

**硬規範**

1. **場景檔 `.tscn` 禁止硬序列化預設 `animation = &"..."`**（除非該節點的 `sprite_frames` 也在同場景明確序列化且已驗證永遠存在該動畫名）。
2. **`AnimatedSprite2D` 的最終播放動畫由資料驅動決定**：優先用 `Resource`（如 `NpcResource` / `PetResource`）在 `_apply_*` 流程裡設定，不在場景檔綁死。
3. 程式側播放前必做防護：`sprite_frames != null` 且 `has_animation(target_anim)` 才 `play(target_anim)`。
4. 若 `default_animation` 缺值，允許 fallback（例如 `idle`），但 fallback 也要走同一個 `has_animation` 檢查。
5. **禁止**以「先進遊戲看 console 再補 if」當流程；新節點上線前先做場景與資源一致性檢查。

**標準排錯流程（發生錯誤時必走）**

1. 先全文搜尋 `.tscn` 是否有 `animation = &"..."`（尤其是近期改動或複製出的場景）。
2. 對照該節點執行期實際指派的 `SpriteFrames`，確認動畫名是否存在。
3. 若節點是「錨點＋執行時套資源」型（如 NPC 錨點），優先刪除場景內序列化的 `animation` 行，改由程式播放。
4. 再回看程式是否漏了 `has_animation(...)` 防護。

**Code Review 檢查點（必看）**

- 新增 `AnimatedSprite2D` 節點時，檢查 `.tscn` 是否被存進固定 animation 名稱。
- 有 `play("固定字串")` 的地方，確認同段有 `has_animation` 判斷或等價防護。
- 任何「可刪除／可替換角色資源」流程，都要驗證刪資源後不噴不存在動畫名警告。

### G. 驗收清單（工程交付最低標準）

每次涉及新場景/新互動時，至少滿足：

1. 場景中看得到關鍵節點（位置、範圍、層級）。  
2. Inspector 可調關鍵參數（非硬編碼）；**過渡期**至少滿足 **§C-1** 具名常數集中，避免散落魔術數字。  
3. 至少一種編輯器預覽或 debug 可視化手段（新功能優先 `@tool`／場景內可視化，見 **§D**）。  
4. 座標系歸屬清楚（world-space、SubViewport 邏輯座標、或 root screen-space；**對話 + NPC 同框**必對照 **§E-6**）。  
5. 不需要靠「一句一句請工程師改函式參數」才能完成日常調整。  

## 建議目錄結構

```text
res://
  resources/
    PetResource.gd
    MonsterResource.gd
    ItemResource.gd
    StageResource.gd
    DialogueResource.gd
  managers/
    SignalBus.gd            # 由後續對話建立並設為 Autoload
    StaminaManager.gd
    SaveManager.gd
  data/
    pets/<species>/          # 物種子資料夾（bat/ squirrel/ beetle/ …）
      pet_<species>_00N.tres
      pet_essence_<species>_001.tres
    monsters/*.tres
    farm/**/*.tres
    items/**/*.tres
    headgears/*.tres
    tops/*.tres
    recipes/**/*.tres
    stages/*.tres
    dialogue/**/*.tres
```

## 系統邊界

- **Battle Domain**
  - 讀取：`PetResource`、`MonsterResource`、`StageResource`
  - 發送：戰鬥事件到 `SignalBus`
  - 不直接寫檔，只透過 `SignalBus` 請求 `SaveManager`

- **Economy Domain**
  - 讀取：`ItemResource`、`StageResource.drop_table`
  - 消耗體力由 `StaminaManager` 提供 API
  - 結算後發送掉落事件，交給其他系統處理背包與保存
  - 與願景對齊：Boss 稀有掉落（如紅寶石）、商店配方與價格、結算時「新商品／News Bar」類提示，皆應可追溯到 Resource 或表格，**不**在單一 UI 腳本內硬編商業規則
  - **合成倍率（`ShopManager` 單一入口）**：
    - `shop_type = "dessert"`：依輸出道具 `rarity` 套倍率（`common`=`x1`、`rare`=`x2`、`special/essence`=`x3`）
    - `shop_type = "blacksmith"`：依配方複雜度套倍率（2 材=`x2`、3 材=`x3`、4 材或輸出 `special`=`x4`）
    - `shop_type = "flower"`：固定 `x1`
    - 倍率僅影響 `CraftRecipeResource.input_items[].amount`，不改 `output_items`

- **Narrative Domain**
  - 讀取：`DialogueResource`
  - 只處理觸發條件判斷與流程控制，不處理任務實作
  - **與對話同框的 NPC 大立繪**：呈現責任在 **`NpcDialoguePresenter`**（root 層）與 **`NpcDialogueUI`**，不在分頁 SubViewport 場景內獨立堆疊（見 **§E-6**）

- **Persistence Domain**
  - `SaveManager` 單點管理進度資料與設定資料
  - 其他系統呼叫介面：`request_save_*` 類方法 / SignalBus 事件
  - 進化：`pet_evolved(...)` 為憲法級結果事件；一般進化消耗精華，特殊進化需同時滿足 `ItemResource` 條件（如王冠）與 `PetResource` 分歧定義
  - **升星精華消耗**：只認 `EvolutionManager.star_essence_costs`（見下節「寵物星級、等級與經驗」），禁止在 UI 或其他管理器重複維護第二份消耗表

- **Home Domain（家園）**
  - 讀取：作物／種子相關 `ItemResource`、展示槽位與存檔中的家園狀態
  - 行為：播種、幼苗／成熟視覺、點擊展示寵物回饋；**不**承擔關卡波次或商店價格計算（後者屬 Economy／數值表）
  - **倉庫分頁單一規則**：`is_seed = true` 僅進「持有種子」；其餘物品（成熟作物、怪物精華、稀有素材、頭飾、靈藥與加工品）僅進「一般道具」
  - **金幣顯示責任**：`gold` 走貨幣欄位（頂部狀態列），不進倉庫 item 格與一般道具分頁
  - 與願景對齊：首次購種後引導回家園、三格田連續發芽節奏（「燈、燈、燈」）、芽體果凍提示「吸收陽光中」屬 UX 規格，實作以現有 `FarmGrid`／互動控制器擴充為準
  - **NPC 對話立繪**：家園「叫媽媽」等**不**在 `HomesteadScene` 內顯示大立繪；由 **`NpcDialoguePresenter`** 在 root **118** 層依錨點 `global_*` 顯示（見 **§E-6**）
  - **倉庫對話生命週期**：倉庫流程以 `WarehouseFlowState`（`IDLE/OPENING/SELECTING/PLANTING/CLOSING`）管理；若 `HomesteadScene` 離開場景（例如切主殼分頁），必須於 `_exit_tree()` 走**無 await** 的立即收尾（關閉 root 對話 UI、背包面板與媽媽演員），避免 UI 殘留至其他分頁
  - **倉庫文案來源**：格子不顯示堆疊數字；持有數量改由媽媽對話模板播報（資料來源為存檔 inventory 單一真相）

## 打擊感：設計目標 vs 實作邊界

- **願景規格**（`VISION_EXPERIENCE.md`）：對撞時 **0.05s 頓幀（Hit Stop）**、螢幕震動、約 **1.2×** Squash／Stretch。
- **架構禁令**：禁止用**全域** `Engine.time_scale` 模擬 Hit Stop（已驗證會在連續命中時造成殘留慢動作）；頓幀若需還原願景體感，應以**戰鬥場景內局部**手段實作（例如僅暫停特定 `CanvasItem` 動畫時間軸、或短幀抽幀），與震動／縮放並列為 `HitFeedbackManager`（或同級元件）的職責。
- **數值節奏參考**（願景校準用，權威細表仍見 `NUMBERS.md`）：單局含波次約 **60s**、普攻間隔約 **1.2～1.8s**、大招冷卻約 **15～25s**（每場約 2～3 次）；經濟目標如「約三场戰鬥金幣可買靈藥」「紅寶石掉落 15%～20%」「王冠長線成本（含掃蕩與體力）」由數值表與（若啟用）**數學管理員／推演流程**維護，不寫死在 UI 程式。

## 核心資料模型摘要

- **PetResource**
  - 寵物戰鬥基礎資料、技能描述、進化連結、動畫資源路徑
  - **形態與終局**：每個可玩 `form_id` 對應一份 `PetResource`；含 **`is_final_form`**（及進化選項欄位，如 `evolution_options`／標準 vs 特殊分歧）。語意與預覽規則見 `DESIGN_BIBLE.md` §9.5；`EvolutionManager.form_resource_map` 為執行期註冊表。
  - **`form_id` 路徑格式（v0.3.5 起）**：採 `"<species>/pet_<species>_00N"` 格式（例：`"bat/pet_bat_001"`）。存檔、`form_resource_map`、`evolution_id`、`evolution_branch_ids`、`SpecialEvolutionChecker` 規則皆以此格式為準。`PetSlot.gd` 路徑組合 `"res://data/pets/%s.tres" % form_id` 自然對應子資料夾。
  - **物種（`species`）與稀有度（`rarity`）**：`species` 為精華共用鍵（例 `"bat"`）；`rarity` 分四階 `"base" / "evolved_1" / "evolved_2" / "special"`，供寵物背包排序使用。
  - **升星精華道具**：每形態 **`star_essence_item_id`**（`item_id` 字串，可讓同一敘事線多形態共用同一精華，如蝙蝠線）。執行期以 `EvolutionManager.resolve_star_essence_item_id(form_id)` 解析；欄位為空時優先由 `species` 欄位推導（`"pet_essence_<species>_001"`），再 fallback 舊命名規則。存檔 `pets` 條目之 **`essence_item_id`** 與升星／進化寫回一致；舊存檔由 `SaveManager` **schema 5** 遷移對齊。
  - **掉落物表（`drop_table`）**：`Array` of `{ item_id, weight, quantity_min, quantity_max }`；金幣不在此處，由 `StageResource` 設定。高階形態（evolved_2 / special）掉落量上限可高於基礎形態。
- **MonsterResource**
  - 關卡怪物資料；以 `is_boss` 區分 BOSS 行為能力
- **ItemResource**
  - 素材/道具定義、來源關卡、是否可戰鬥中使用
  - **戰鬥掉落四類語意**：一般素材（= 種子）、怪物精華、稀有素材、金幣；其中金幣屬 currency，不作為 `inventory` 物品格顯示
  - **王冠類道具（願景硬性要求）**：同一資源可同時具備多 **tags**（例如 `evolution_material` + `equip` + `headwear`），以支援「進化材料／紙娃娃裝備／商店展示」並存，避免拆成多個 id 造成存檔與 UI 不一致
  - **多目錄索引契約**：`ItemDataHelper` 必須可解析 `res://data/farm`、`res://data/items`、`res://data/headgears`、`res://data/tops`、`res://data/pets`，禁止呼叫端硬編單一路徑
- **StageResource**
  - 波次、天氣、掉落、章節、背景
  - **結算向數值**（寵物每關經驗池、帳號經驗等）之欄位與配表，與 `NUMBERS.md` 共同為**唯一數值來源**；分配演算法（部署寵物、三等分、捨去、滿等排除分母等）見 `DESIGN_BIBLE.md` §9.8，本檔不重複演算法全文。
- **DialogueResource**
  - 對話內容與觸發條件，供 NPC/主線流程讀取

## 寵物星級、等級與經驗（與聖經 §七、§9.8 對齊）

- **升星精華（唯一真相）**：`EvolutionManager.star_essence_costs`，鍵為「當前星級」**1～4**，值為自該星升至下一星所需精華數：**10、20、30、50**（即 1→2：10；2→3：20；3→4：30；4→5：50）。敘事與經濟驗算見 `DESIGN_BIBLE.md` §七 與 `NUMBERS.md`；若調整數值，須同時改此字典與上述文件，不得只改其一。
- **升星用哪一種精華道具**：由該形態 **`PetResource.star_essence_item_id`** 決定（見上節）；UI 與 `request_star_upgrade` 皆須傳此 id，與背包 `inventory` 鍵一致。
- **寵物戰鬥等級**：1～50，經驗條語義（藍→金）見 `DESIGN_BIBLE.md` §9.8；存檔欄位與落地進度以 `SaveManager`／`PROJECT_STATUS.md` 為準。
- **關卡結算—寵物經驗**：僅已部署寵物、池量三等分、`floor`、滿等寵物不進分母等規則，見 §9.8（程式實作須與該節一致）。
- **帳號經驗／體力上限**：與寵物戰鬥經驗分離；每關配發的具體點數以 `StageResource`（或結算服務欄位）+ `NUMBERS.md` 為準，§9.8 只定義「何時仍給帳號經驗」等規則，不重複填表內數字。
- **資訊頁（`PetDetailView`）與「基底能力」**：星級、等級／經驗、**精華持有／下一星所需**與**升星**（按鈕文案「升星」；`ConfirmationDialog`「確認升星嗎？」＋**確認／取消**）屬同一語意層（**寵物底子**）。與「進化預覽」分開；**不再**使用 `PetUpgradeScene` 全螢幕強化 overlay。
- **星級／等級對戰力的加成（規劃）**：可採**全寵物共用**的階梯表（每升一等級、每一星級一段**固定百分比**加成，由低到高遞增；**4★→5★** 區段預期斜率較高）。數值表之**唯一來源**應落在單一模組（例如 `PetProgression` 或專用資料表），戰鬥與詳情 UI 只讀不算第二套。屬性重算建議經 **`ProgressionSignals`**（`pet_star_upgraded`、`pet_level_changed` 等）或等價事件廣播，讓出戰編隊、戰鬥內屬性與資訊頁不必互相直連。

## 寵物分頁與進化（UI 單一路線）

- **主場景**：`PetUpgradeScene` 統載 `PetBagView`／`PetDetailView`／`PetEvoView`；進化**預覽**與**儀式／遮罩**分工以 `DESIGN_BIBLE.md` §9.6 與本 repo 場景腳本為準，不另立第三份流程敘述。
- **`PetBagView` 排序（v0.3.5）**：標題列右側設有 `SortLabel`（顯示當前模式）與 `SortBtn`（循環切換），排序模式：**入手順序 → 種類 → 屬性 → 等級 → 星級 → 稀有度**。排序需載入 `PetResource` 讀取 `species`／`attribute`／`rarity`；`_RARITY_ORDER` 字典定義 `special > evolved_2 > evolved_1 > base`。
- **主殼分頁**：`MainShell` 每次切換內容會重新實例化子場景；選擇**寵物**分頁時，在掛載 `PetUpgradeScene` 後會 `call_deferred("_reset_nav_to_bag")`，確保從其他主分頁切回時**子導覽一律從背包**開始（見 `MainShell.gd` `_push_scene`）。
- **進化預覽（`PetEvoView`）**：雙路時左欄標題為「精華進化（標準路線）」、右欄為「特殊進化（王冠等道具）」（`scenes/ui/PetEvoView.tscn`）。條件列以**數字為主**：標準側若未達該路線之**進化星級門檻**，顯示 **`星級：目前X／需要Y`**（語意為「幾★才能走一般進化」，**不是**背包道具數）；特殊側與單路特殊進化仍為「**道具顯示名**：持有／需要」。**不在**預覽頁放長篇操作說明，也**不**另列「精華道具 id／持有數」之參考行（精華**升星**消耗與確認流程以 **`EvolutionManager`**／**`PetDetailView`** 為準；`StarUpgradeHost`／`StarUpgradeUI` 仍掛在場景內供輔助同步，非玩家主升星入口）。

## SignalBus 事件清單（憲法級）

以下只定義事件契約。實作上 **體力／關卡／掃蕩** 訊號已掛在 **`StageSignals`**（`managers/StageSignals.gd`），**道具／金幣** 在 **`EconomySignals`**（`managers/EconomySignals.gd`），**戰鬥演出** 在 **`BattleSignals`**（`managers/BattleSignals.gd`），**寵物養成／進化／家園展示刷新** 在 **`ProgressionSignals`**（`managers/ProgressionSignals.gd`）；導航、對話、任務、存檔等仍由 **`SignalBus`**（`managers/SignalBus.gd`）承載。維護時以 **五檔分域 + `SignalBus`** 為準，並見 `docs/SIGNAL_BUS_INTEGRATION.md`。

### 體力與關卡（`StageSignals`）

- `stamina_changed(current: int, max_value: int)`
- `stamina_spent(amount: int, reason: String, stage_id: String)`
- `stamina_insufficient(required: int, current: int, stage_id: String)`
- `stage_started(stage_id: String, is_sweep: bool)`
- `stage_cleared(stage_id: String, stars: int, rewards: Array)`
- `stage_failed(stage_id: String)`
- `sweep_requested(stage_id: String, count: int)`
- `sweep_resolved(stage_id: String, count: int, rewards: Array)`

### 戰鬥與技能（`BattleSignals`）

- `battle_weather_applied(stage_id: String, weather: String)`
- `battle_action_performed(actor_id: String, action_type: String, timestamp_sec: float)`
- `ultimate_triggered(caster_id: String, skill_id: String)`
- `cc_interrupt_applied(source_id: String, target_id: String, cc_type: String, duration_sec: float)`

### 經濟與背包（`EconomySignals`）

- `item_granted(item_id: String, amount: int, source: String)`
- `item_consumed(item_id: String, amount: int, source: String)`
- `currency_changed(currency_id: String, new_value: int)`

### 養成與家園展示（`ProgressionSignals`）

- `pet_star_upgraded(pet_instance_id: String, from_star: int, to_star: int)`
- `pet_level_changed(pet_instance_id: String, from_level: int, to_level: int)` — 關卡結算寫入寵物戰鬥經驗後，若該寵物等級變更則由 `PetProgression.apply_stage_progression` 發出
- `pet_evolved(pet_instance_id: String, from_form_id: String, to_form_id: String, is_special: bool)`
- `homestead_pet_refresh_requested(pet_instance_id: String)` — 升星／進化／放生等後刷新家園展示與相關 UI

### 對話與任務（`SignalBus`）

- `dialogue_triggered(dialogue_id: String, speaker: String)`
- `dialogue_completed(dialogue_id: String)` — 序章用於銜接「媽媽對話結束 → 嘟嘟入隊／再對話 → `GameFlow` 指向戰鬥分頁」等流程（細節見願景 1-1）
- `quest_state_changed(quest_id: String, state: String)`
- `npc_paper_doll_mode_requested(npc_id: String)` — NPC 裝扮／紙娃娃介面請求（骨架階段由 UI 接收顯示佔位）

### 存檔與設定（`SignalBus`）

- `save_requested(reason: String)`
- `save_completed(reason: String, success: bool)`
- `settings_changed(key: String, value: Variant)`

## 數值基準（來自 NUMBERS）

- 體力上限：`45`
- 自然回復：`1 / 300 秒`
- 普通關消耗：`3`
- Debuff 基準：束縛2s、凍結2s、沉睡3s、沈默2s、灼燒3s
- Buff 天花板：攻擊向 +60%、減傷 40%、控場延長 +50%、暴擊率 75%

## 跨場景導航（GameFlow）

- Autoload `GameFlow.gd`：以 `request_shell_tab` / `consume_shell_tab`、`request_homestead_shop` / `consume_homestead_shop` 傳遞「進入 MainShell 時的預設分頁／家園店鋪彈窗」，避免 UI 腳本互相 `class_name` 循環引用。數值與 `TabId` 需與 `MainShell.gd` 的枚舉順序一致（**0 戰鬥、1 寵物、2 家園、3 商店、4 系統**），與願景「底部五鍵」一致。
- **意圖入佇列**：`SignalBus` 提供 `game_flow_shell_tab_requested`、`game_flow_homestead_shop_requested`、`game_flow_world_map_stage_focus_requested`、`game_flow_pet_evolution_material_focus_requested`；`GameFlow._ready` 訂閱後轉呼叫內部 `request_*`。業務腳本**只 emit 訊號**入佇，不直接呼叫 `request_*`。
- **意圖出佇（消費端白名單）**：`consume_shell_tab` — **`MainShell`**；`consume_world_map_stage_focus` — **`WorldMapManager`**；`consume_pet_evolution_focus` — **`PetUpgradeScene`**。`consume_homestead_shop` **預定**由 **`HomesteadScene`**（家園進場單點讀取，用於甜點店／鐵匠等捷徑）；**目前業務腳本尚未掛勾**，新增時只增一處消費端並更新本條與 `GameFlow.gd` 註解，避免雙讀。`IntegrityTest` 可呼叫 `consume_*` 作契約探針，不計入產品白名單。
- **敗北三捷徑**（願景 1-7）：應對應「練等／靈藥／特殊進化」三路徑，以 `stage_failed` 後由 UI **emit** 上述訊號達成甜點店／寵物分頁等導流（見 `PROJECT_STATUS.md`），而非戰鬥場景硬編碼關卡 id。

## 序章 UX 與內容契約（摘要）

以下為願景要求、本 repo 應逐步對齊的**可測試條款**（實作狀態見 `PROJECT_STATUS.md`）：

- **教學**：1-1 首殺掉落精華、光球飛入背包／計數回饋；1-2 結算後**寵物分頁**需有明顯引導（願景為底部 tab「跳動」類提示）。
- **進化／升星**：序章可測的**前兩段**精華門檻為 **10**（1→2★）與 **20**（2→3★）；完整四段為 **10／20／30／50**，與 `EvolutionManager.star_essence_costs` 及 `DESIGN_BIBLE.md` §七 一致。分歧預覽 UI 左「精華進化（標準路線）」、右「特殊進化（王冠等道具）」；左欄星級門檻文案為 **`星級：目前X／需要Y`**，右欄道具為「持有／需要」（不足時紅字），與 `PetEvoView` 實作一致。
- **天氣**：關卡層 **`BattleSignals.battle_weather_applied(stage_id, weather)`**；HUD 與 debuff 字樣（如 Defense Down）為表現層，weather 字串與 `StageResource` 一致。
- **經濟導流**：結算 **News Bar** 提示鐵匠鋪／花店新商品；商店內材料（紅寶石、金色稻穗）可**點擊引導**至對應關卡或店鋪（具體 UI 可漸進落地）。
- **掃蕩與完美通關**：願景規定「無人死亡三星」解鎖掃蕩等，與 `stage_cleared` 的 stars／評星規則掛鉤，細則在數值與關卡腳本中定義。

## 美術資源鍵（與程式對接約定）

NPC／寵物／環境動畫的**語意名稱**與願景一致，實際路徑由各 `*Resource` 或 `.tres` 引用：

- **NPC**：`idle`、`with_glasses`、`with_crown`、`naked`（卸裝彩蛋）
- **寵物**：`idle`、`battle_bump`、`battle_spell`、`home_happy`
- **家園／天氣**：`home_field_sprout`（幼苗含 Squash／Stretch）、`weather_overlay`

## 跨系統呼叫規約

- 若系統 A 需要系統 B 功能：
  1. 優先發 **對應總線** 事件（`EconomySignals`／`StageSignals`／`BattleSignals`／`ProgressionSignals`／`SignalBus`，解耦）
  2. 若必須同步結果，呼叫 B 的公開介面方法
  3. 不直接操作 B 的內部資料結構

## UI 浮動視窗互斥規範（雷區紀錄）

> **動機**：`ChapterStageListUI` 同時存在多個動態建立的 `Window`（出戰編隊、掃蕩次數、掃蕩結果），曾發生「點擊新動作時舊視窗殘留」問題。以下為本專案確立的處理模式，供後續新增浮動視窗時參照。

**問題根源**

- Godot 的 `Window` 節點不會因為父節點狀態改變而自動關閉；`hide()` 必須手動呼叫。
- 多個浮動視窗並存時，玩家切換動作（如從掃蕩次數選擇改點「進入」）若只開新視窗、不關舊視窗，畫面上會同時疊著多個視窗。
- 若浮動視窗是 root 層 `CanvasLayer`（例如 `NpcDialogueUI`），生命週期更不隨場景切換自動結束，須額外在 `_exit_tree()` 或場景離開時顯式關閉（見 §E-6、§19.5）。

**硬規範（Code Review 必查）**

1. **每個「開啟新視窗」的動作，必須先關閉所有其他浮動視窗**，再 `popup_centered()` 新視窗；不可假設其他視窗已自行關閉。
2. **每個「提交動作」的函式**（如出發確認、掃蕩確認、返回關卡列表），必須在執行前明確 `hide()` 所有相關浮動視窗。
3. **`sweep_resolved` 類「非同步結果信號」**：連接後須在 handler 判斷當前場景是否仍可見（`if not visible: return`），避免場景已離開但信號延遲到達時打開孤立視窗。
4. **後端信號（如 `sweep_resolved`）若無任何訂閱者**，玩家將完全看不到結果反饋（道具已入帳但無 UI）；新增後端 emit 時，必須同步確認 UI 端已連線。

**本專案現況（`ChapterStageListUI.gd`）**

| 視窗 | 關閉時機 |
|------|----------|
| `_deploy_window`（出戰編隊） | 點掃蕩按鈕、取消、出發確認、關閉列表 |
| `_sweep_window`（掃蕩次數） | 點進入按鈕、取消、出發確認、關閉列表 |
| `_sweep_result_window`（掃蕩結果） | 點進入按鈕、點掃蕩按鈕、出發確認、確定鍵 |

**反模式（禁止）**

- 只呼叫 `popup_centered()` 新視窗，不處理其他視窗的關閉。
- 依賴 `close_requested` 信號當唯一關閉路徑（玩家不一定會按 X，可能直接點其他按鈕）。
- 動態建立的 `Window` 子節點以 `queue_free` 替代 `hide()`（會在同一幀其他事件引用到已釋放節點時崩潰）。

## 教學箭頭共用規範（MainShell）

> **動機**：序章與後續新手教學會反覆使用「指向 UI 元件」的箭頭提示；為避免每段教學各自 hardcode 圖檔、縮放與 Tween，統一由 `MainShell.gd` 的單一入口產生。

**單一資產與固定尺寸**

- 共用圖檔：`res://assets/ui/itemslot/inv_tab_change.png`（美術預設朝下）。
- 固定縮放：`TUTORIAL_ARROW_SCALE`（目前 `0.3`）；教學呼叫端不再各自調比例，避免不同環節視覺不一致。

**呼叫介面**

- 使用 `show_tutorial_arrow(at_local_position, rotation_rad, float_loops, float_distance, float_duration)`。
- `at_local_position` 必須是 `MainShell` 的**本地座標**；若來源為 global 座標，先用 `get_global_transform().affine_inverse() * global_pos` 轉換。
- `rotation_rad` 負責箭頭指向（例如上下左右）；序章戰鬥入口沿用預設朝下（`0.0`）。

**動畫規則**

- 漂浮動畫由共用函式統一處理，避免各教學段落重寫 Tween。
- 漂浮方向依 `rotation_rad` 自動判斷：
  - 指向上下：做上下漂浮。
  - 指向左右：做左右漂浮。
- 生命週期預設以 `float_loops` 控制後自動 `queue_free()`；若需常駐，需在需求文件明確標記並另開 API。

## 開發備註

- 本檔為後續 C~G 對話的共同契約；新增欄位或 signal 時必須同步更新本檔。
- 若序章玩家動線或教學順序變更，應同步檢查 `VISION_EXPERIENCE.md` 與本檔「願景羅盤／序章 UX」小節，避免羅盤與程式契約漂移。
- **新增或修改「對話 + NPC 同框」流程時**，必讀 **§E-6** 並對照 `docs/SUBVIEWPORT_ROOT_CANVAS_CONTRACT.md`；變更 `PresentationDirector` 之 **116～120** 層級常數時，依該檔與 `docs/THEATER_VS_HOMESTEAD_LINES.md` 之同步規則更新。
- 給外部 AI（Gemini 等）的腳本連動與除錯順序摘要：見 `AI_PROJECT_MAP.md`（非契約，但建議與本檔一併維護）。
- **Cursor 專案規則**：`.cursor/rules/visual-first-artist-collab.mdc`（`alwaysApply`）— 提醒 Agent 可視化優先、NPC 錨點預設用完整場景立繪；與本章「主美／Cursor 協作索引」對齊。
