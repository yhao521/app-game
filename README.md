# 众神擂台：英雄牌局

Q 版合家欢卡通神话卡牌 Roguelike（三路排队自动战斗 + 主神觉醒），纯单机离线，Godot 4（GDScript），竖屏 1080×1920，面向 Android。

> 开发计划与数值基准见 [`docs/PLAN.md`](docs/PLAN.md)。

## 当前内容（首版 MVP）

- **2 位主神**：宙斯（雷霆之主，爆发/连击）与女娲（创世之母，治疗/召唤），各自 12 张专属卡牌。
- **24 张卡牌**：单位与法术，覆盖远程、连击、护盾、治疗、迅捷、溅射、亡语、登场等机制。
- **10 件遗物**：战斗开局、经济、觉醒、减伤、保命等钩子。
- **8 层试炼地图**：战斗 / 精英 / 奇遇 / 商店 / 休整 / Boss，每层 1–2 个可选节点。
- **1 个 Boss**：混沌魔像·卡俄斯（三阶段，带召唤、范围重击与裂隙斩杀）。
- **完整流程**：主神选择 → 地图 → 战斗 → 奖励（卡牌三选一 / 精英遗物三选一）→ 商店 / 事件 / 休整 → 结算；自动存档、断线续玩、新手引导。

## 玩法速览

| 项目 | 规则 |
| --- | --- |
| 战场 | 上/中/下三路，每路双方各 5 个站位，前排先接战 |
| 时间 | 每拍 0.5 秒，自动战斗；可切换 ×2 速度 |
| 能量 | 上限 10，开场 4，每 2 拍 +1 |
| 手牌 | 开场 4 张，上限 8，每 4 拍抽 1 张；拖拽到战线出牌 |
| 胜负 | 击破敌方核心/Boss 获胜；主神生命归零失败；第 600 拍后每 2 拍双方各受 2 点神罚 |
| 核心结界 | 普通/精英战中需清完所有波次（场上无敌人且无待入场波次）才可攻击敌方核心；Boss 战无结界 |
| 觉醒 | 我方造成伤害 +1/点、击杀 +8、主神受伤 +2/点，满 100 可释放主神技 |
| 流程 | 失败即结束试炼；通关第一章后可在主神选择界面再次挑战 |
| 系统 | 返回键/ Esc 分级回退：战斗弹暂停或恢复，奖励与商店等选择中不跳过；切后台或失焦自动暂停战斗与 BGM；设置可调音量、屏幕震动与触感反馈 |

## 目录结构

```
data/                   数值与内容配置（JSON，启动时由 GameData 校验）
  balance.json          全局数值（能量/抽牌/觉醒/超时/商店/休整）
  gods.json             主神定义、初始牌组与卡池
  cards.json            24 张卡牌
  relics.json           10 件遗物
  enemies.json          敌人与衍生物模板
  chapter1.json         第一章地图、遭遇战、Boss、事件、商店
src/
  autoload/             全局单例：GameData / EventBus / SaveManager / AudioManager / RunManager / SceneRouter
  core/battle/          纯逻辑战斗核心（BattleSim、UnitState），不依赖场景树
  core/run/             单局状态 RunState 与地图生成 MapGenerator
  ui/ui_kit.gd          统一配色、按钮/面板/进度条/卡牌占位控件等 UI 工具
  ui/screens/           各界面脚本（boot/main_menu/god_select/map/battle/reward/shop/event/rest/result/settings）
scenes/                 各界面 .tscn（仅挂载脚本，界面由 GDScript 程序化构建）
tests/                  无头自动化测试（test_runner.tscn / run_tests.gd）
assets/fonts/           霞鹜文楷字体（SIL OFL 1.1）
docs/PLAN.md            开发计划
docs/CREDITS.md         第三方资源与授权说明
```

## 运行与测试

环境：Godot 4.4+（开发验证使用 4.8-stable）。本仓库不包含引擎二进制。

```bash
# 首次导入资源（字体/图标）
godot --headless --path . --import

# 运行自动化测试（数据校验、战斗核心、存读档、整局流程冒烟）
godot --headless --path . res://tests/test_runner.tscn

# UI 冒烟测试（逐界面实例化、出牌/暂停/返回键/设置开关交互）
godot --headless --path . res://tests/ui_smoke.tscn

# 打开编辑器 / 直接运行游戏
godot --path . -e
godot --path .
```

### 测试覆盖

- `GameData` 数据加载与完整性校验（2 主神 / 24 卡牌 / 10 遗物 / 8 层地图 / 6 遭遇战）。
- 存档原子写入、`.bak` 备份恢复、设置（音量/屏幕震动/触感反馈）与 meta 持久化、损坏 JSON 回退。
- 返回键路由、失焦与切后台暂停 BGM、设置界面开关交互（`tests/ui_smoke.tscn`）。
- 出牌规则（费用、站位上限、法术不占位、弃牌堆洗回）。
- 关键词与效果（远程、连击、护盾、治疗、溅射、迅捷、亡语、召唤、AOE）。
- 觉醒充能与两位主神的觉醒技。
- 遗物钩子（含凤凰羽、泰坦枷锁、战争号角、金苹果、丰饶之角、旅者草鞋）。
- Boss 三阶段/裂隙/召唤、第 600 拍神罚、胜负判定、同种子确定性。
- 两位主神从开局到 Boss 的整局流程冒烟（固定种子机器人自动游玩）。

## 存档

- 位置：`user://save.json`（先写临时文件，再将旧档备份为 `save.bak.json`，最后原子替换；主档损坏时自动回退备份）。
- 内容：`version` / `settings` / `meta` / `run`。所有随机均以种子驱动，读档后可复现同一场战斗。

## 导出 Android APK

1. 在 Godot 编辑器中安装与编辑器版本一致的 **Android 导出模板**（`Editor → Manage Export Templates`），并配置 Android SDK / JDK 17+ 路径（`Editor Settings → Export → Android`）。
2. 本仓库已提供 `export_presets.cfg`（包名 `com.example.godsarena`，arm64-v8a，immersive 模式，依赖 `data/*.json`）。
3. 发布前请在 `export_presets.cfg` 中配置正式 keystore（`keystore/release` 等字段），不要把签名文件提交到仓库。
4. 使用打包脚本（自动定位 `.tools/Godot.app`、检查模板 / SDK / JDK、导入资源、运行两套测试后导出）：

```bash
tools/package.sh              # 导出 debug APK → build/android/gods_arena-debug.apk
tools/package.sh --release    # 导出 release APK → build/android/gods_arena-release.apk
tools/package.sh --skip-tests # 跳过自动化测试
tools/package.sh --help       # 查看全部选项（--preset / --output 等）
```

   可用 `GODOT_BIN`、`ANDROID_HOME`、`JAVA_HOME` 环境变量覆盖自动探测结果；导出日志位于 `build/logs/`。脚本会校验上面提到的导出模板目录，未安装时会给出明确提示。
5. 也可手动调用 Godot 导出：

```bash
godot --headless --path . --export-debug "Android" build/android/gods_arena-debug.apk
```

## 美术与音频说明

首版使用程序化占位视觉：主神配色 + 中文单字徽章 + 卡牌面板，无外部美术素材依赖。

音频为脚本合成的占位素材（`python3 tools/gen_audio.py` 生成，无版权问题）：

- BGM 4 首：`menu` / `map` / `battle` / `shop`（`.wav`，运行时开启循环）。
- 音效 13 个：`click` / `play` / `hit` / `awaken` / `ready` / `win` / `lose` / `boss` / `coin` / `draw` / `heal` / `shield` / `death`。

若后续替换为正式音频，直接覆盖同名文件即可；资源缺失时 `AudioManager` 会静默跳过，不影响流程。

## 开发脚本

```bash
python3 tools/gen_audio.py   # 重新生成全部占位音频（仅依赖 Python 标准库）
```

## 第三方资源

- 字体：[霞鹜文楷 LXGW WenKai](https://github.com/lxgw/LxgwWenKai)，SIL Open Font License 1.1，详见 `docs/CREDITS.md`。
