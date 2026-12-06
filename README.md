# Phigros++ 全关卡解锁 mod

一个 Phigros++ 的 Lua mod：在设置里新增 **Unlock** 标签页，一个开关解锁游戏本体全部歌曲、全部难度（EZ / HD / IN / AT、含 SP）以及章节选择界面的全部章节卡；再点一下全部锁回去。

**不写存档、不伪造成绩、不动 RKS。** 解锁只在游戏运行内存里生效，退出游戏即完全复原。

## 功能

- **歌曲**：歌单里每一首官方歌曲都出现且可选。
- **难度**：每首歌的每个难度都能点，包括原本要 AT 解锁、章节 8/9 隐藏曲、以及需要钥匙的曲目。
- **章节卡**：章节选择界面所有卡片可进入，不再显示锁。
- **可逆**：`Lock everything again` 把游戏原有的 `unlockType` / `unlockMode` / `secretType` 逐字段写回。
- **只碰官方内容**：自定义章节（`phigrospp.charts` 的 fan chart / Phira 曲包）完全不动。

## 安装

mod 是单个文件 `unlock-all.lua`，把它放进 Phigros++ 的 mods 目录即可：

```bash
adb push unlock-all.lua /sdcard/Android/data/sh.molly.phigrosplusplus/files/phigros++/mods/
# adb push 的文件属主是 shell，App 读不了，要放开权限
adb shell chmod -R a+rwX /sdcard/Android/data/sh.molly.phigrosplusplus/files/phigros++/mods/
```

没有 root、没有 adb 也可以：用文件管理器把 `unlock-all.lua` 复制到
`Android/data/sh.molly.phigrosplusplus/files/phigros++/mods/`。

然后**完全退出并重开** Phigros++（mod 只在启动时加载，热重载用 Mods 页面也行）。

## 使用

1. 打开游戏 → 设置 → 顶部的 **Unlock** 标签页。
2. 打开 `Unlock everything` 开关，或点 `Unlock every chart and chapter` 按钮。
3. 返回章节选择 / 歌单，所有内容已解锁。
4. 想恢复：点红色的 `Lock everything again`，然后回到歌单（或重启游戏）。

设置页里会显示当前解锁了几首歌、几个谱面、几个章节。

## 它到底改了什么

游戏判断“这首能不能打”并不是查存档，而是在**构造界面的那一刻**读内存里的解锁规则：

| 对象 | 字段 | 含义 |
|---|---|---|
| `Chapter.unlockInfo` | `unlockMode` | `0` 恒解锁；`1..4` 是条件（某曲 880k、钥匙、Legacy 通关数…） |
| `ChapterInfo.unlockInfo` | `unlockMode` | 章节选择界面每张卡自己的副本 |
| `ChapterSongItem` | `unlockType` | `-1` 恒解锁；`0` 正常；`1` 购买；`2..4` 钥匙 |
| `ChapterSongItem` | `secretType` | `0` 恒显示；`1..3` 解锁后才出现 |
| `SongsItem.unlockInfo[i]` | `unlockType` | 每个难度一个 `ChartUnlock`，`-1` 恒解锁 |

mod 把这些字段就地改成“恒解锁”，并把原值按 `章节码 / 歌曲 id / 难度序号` 记在内存里，`Lock everything again` 时写回。因此：

- **不写 `SaveManagement`**，不调用 `SaveInt` / `SaveString`，游戏存档文件（`com.PigeonGames.Phigros.v2.playerprefs.xml`）一个字节都不变；
- **不碰 `LevelRecord`**，不产生任何成绩、Accuracy、FC 标记；
- **不影响云同步**（Phigros++ 的 `sync.lua` 上传的是存档，存档没变）；
- `RKS` 由 `GameInformation.UpdateRankingScore` 从成绩算，成绩没变，RKS 就不变。

另外三类兜底：

- `GameInformation.GetRemainingUnlockTimes`（钥匙剩余次数）：只对 `kind == 0`（歌曲）返回 `0`，收藏品 / 头像 / 插画（kind 1..3）保持原样，避免污染收集系统。
- `SongSelectorItem..ctor`：如果某首歌的 `unlockInfo` 数组比它的难度数组短（游戏会补齐），按难度数重设 `PlayableLevelCount` 和 `SelectorTargetWidth`，并直接置 `Unlocked = true`。
- `ChapterSelector.Start` 前后：把界面里已经画成“锁定”的卡片 `locked:SetActive(false)`、`play`/`open` 按钮设为可交互。

## 兼容性与失败行为

- 所有对游戏字段的读写都包在 `pcall` 里，且逐字段判空：**游戏版本变了、字段没了，mod 静默跳过，不会让任何界面报错**。
- 只 hook 了 `SongSelector.Start`、`ChapterSelector.Start`、`ChapterSelector.LoadSongSelector`、`SongSelectorItem..ctor`、`GameInformation.GetRemainingUnlockTimes`、`GameInformation.Awake` 六个点，全部只在开关打开时才有动作。
- 与 `charts.lua`（自定义章节）对 `SongSelectorItem..ctor` 的 hook 共存：mod 后加载、后执行，只处理非自定义歌曲。
- 首次进入游戏前（`GameInformation.main` 还没建好）会每 0.5 秒重试，最多 20 次。

## 验证

静态验证（不依赖设备）：

```bash
luac5.4 -p unlock-all.lua                     # 语法
luacheck --config tests/.luacheckrc unlock-all.lua   # 0 warnings / 0 errors
lua5.4 tests/run.lua                          # 29 项，全部通过
```

`tests/harness.lua` 用 Lua 5.4 复刻了 Phigros++ 的 `CS` / `hook` / `setting` / `button` / `row` 接口，以及游戏侧的关键判定（`CheckSongUnlock` 的 `-1/0` 分支、`SongSelectorItem.ctor` 的 `Unlocked = unlockType == -1`、章节卡 `unlockMode ~= 0` 即锁定），`tests/run.lua` 断言：

- 开关关闭时游戏数据完全不变；
- 打开后每首歌每个难度、每首歌单条目、每个章节和章节曲都返回“已解锁”；
- 章节卡被画成解锁且可见；
- `Lock everything again` 后数据与原始快照逐字段一致；
- 重复解锁幂等；
- 无 catalog、缺字段时不抛错；
- 全程零文件写入；
- 钥匙只对歌曲生效；
- 自定义歌曲不受影响。

真机验证步骤见下面的「真机验收」。

## 真机验收

前提：设备是 arm64，已装 Phigros++（对应 `phigros 4.1.0.1`，见 Phigros++ 的 `phigrospp/GAMES`）。

```bash
adb push unlock-all.lua /sdcard/Android/data/sh.molly.phigrosplusplus/files/phigros++/mods/
adb shell chmod -R a+rwX /sdcard/Android/data/sh.molly.phigrosplusplus/files/phigros++/mods/
adb shell am force-stop sh.molly.phigrosplusplus
adb shell monkey -p sh.molly.phigrosplusplus -c android.intent.category.LAUNCHER 1
adb logcat -c && adb logcat -s phigros++
```

1. 设置 → **Unlock** 页出现 `Unlock everything` 开关和两个按钮。
2. 打开开关 → 回到章节选择：所有章节卡可点、无锁图标。
3. 进入任意章节 → 歌单：任意歌曲的 EZ / HD / IN / AT 都可以选。
4. 打一首原本锁定的曲子（例如需要钥匙的隐藏曲）：能正常开始、正常结算。
5. 结算后确认 RKS 未变、该曲成绩未被伪造（`records()` 里不该多出记录）。
6. 点 `Lock everything again` → 回歌单，锁定恢复；重启游戏后彻底复原。
7. `adb logcat -s phigros++` 无本 mod 的报错。

## 已知限制

- **只在运行时生效**：游戏重启后若开关仍开着，mod 会在加载时自动重新解锁；若开关关着，就是完全原版行为。
- **不修改存档**：因此如果用别的设备/原版 Phigros 打开同一账号的云存档，看不到“已解锁”——这正是不污染存档的代价。
- **章节 8/9 的特殊演出**：那些章节有自己的解锁动画与事件（`Chapter8SelectMusicControl`、`Chapter9*Control`）。mod 让卡片可进入、歌单可点，但不会伪造这些章节的剧情进度标志；极端情况下某些隐藏曲的“入场演出”可能仍按原逻辑播放一次。
- **不覆盖收藏品/头像/插画**，按你的选择不做。

## 文件

| 文件 | 作用 |
|---|---|
| `unlock-all.lua` | mod 本体（唯一需要安装的文件） |
| `tests/harness.lua` | Phigros++ / 游戏侧的测试桩 |
| `tests/run.lua` | 29 项断言 |
| `tests/.luacheckrc` | 与 Phigros++ 仓库一致的全局白名单 |
| `notes/il2cpp-findings.md` | 逆向依据：类、方法、字段偏移、跳转表 |
