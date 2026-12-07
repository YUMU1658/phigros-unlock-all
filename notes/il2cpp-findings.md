# 逆向依据（Phigros 4.1.0.1，arm64）

记录 mod 依赖的游戏内部结构，以及这些结构是怎么确认的。游戏更新后若解锁失效，从这里重新核对。

## 怎么得到这些信息

```bash
# APK 是一个单 apk（248 MB），il2cpp 与 metadata 都在里面
python - <<'PY'
import zipfile
z = zipfile.ZipFile(r"E:\Backup\Downloads\phigros 4.1.0.1.apk")
z.extract("lib/arm64-v8a/libil2cpp.so", out)
z.extract("assets/bin/Data/Managed/Metadata/global-metadata.dat", out)
PY

# Il2CppDumper v6.7.46（net7-win）
Il2CppDumper.exe libil2cpp.so global-metadata.dat dump/
```

产物：`dump/dump.cs`（27 MB，全部类型与方法）、`dumper/script.json`（方法名 ↔ 地址）、
`dumper/stringliteral.json`（字符串常量 ↔ 地址）、`dumper/il2cpp.h`。

APK 内含 `lib/arm64-v8a/libil2cpp.so`（71.7 MB）与 `lib/armeabi-v7a/libil2cpp.so`（60.5 MB），
**没有** `split_config.*.apk`——与 Phigros++ 的 `scripts/dump.sh` 预期不同，直接读 `base.apk` 里的这两个条目即可。

反汇编用 NDK 自带的 `llvm-objdump`：

```powershell
& "D:\dev\android-ndk-r28c\toolchains\llvm\prebuilt\windows-x86_64\bin\llvm-objdump.exe" `
  -d --start-address=0x1CBCCDC --stop-address=0x1CBDE28 libil2cpp.so
```

## 关键类型（`dump.cs` 行号为 4.1.0.1 的那一份）

### 章节

```csharp
public class Chapter {                       // TypeDefIndex 3589
  public string chapterCode;                 // 0x10
  public ChapterSongInfo songInfo;           // 0x18
  public ChapterSelectorUnlockInfo unlockInfo; // 0x20
}

public class ChapterSelectorUnlockInfo {     // 3592
  public int unlockMode;                     // 0x10  Tooltip: 0 恒解锁 / 1 某曲 88w / 2 Legacy 曲数 / 3 某曲 92w / 4 SideStory4
  public string unlockFlag;                  // 0x18
  public string unlockTip;                   // 0x20
  ...
}
```

### 歌曲与难度

```csharp
public class ChapterSongInfo { public List<ChapterSongItem> songs; /* 0x28 */ ... }

public class ChapterSongItem {               // 3591
  public string songsId;                     // 0x10
  public int unlockType;                     // 0x18  -1 恒解锁 / 0 正常 / 1 购买 / 2 钥匙(and) / 3 钥匙(or) / 4 每难度钥匙
  public List<string> unlockInfo;            // 0x20
  public int secretType;                     // 0x28  0 恒显示 / 1 解锁后出现 / 2 钥匙(and) / 3 钥匙(or)
  public List<string> secretInfo;            // 0x30
}

public class SongsItem {                     // 3604
  public string songsId;                     // 0x10
  public string[] levels;                    // 0x50
  public ChartUnlock[] unlockInfo;           // 0x60  每个难度一个
  ...
}

public class ChartUnlock {                   // 3594
  public int unlockType;                     // 0x10  -1 恒解锁 / 0 正常 / 1 钥匙(any) / 2 钥匙(all)
  public List<string> unlockInfo;            // 0x18
}
```

### 歌单条目

```csharp
public class SongSelectorItem {              // 4035
  private bool <Unlocked>k__BackingField;             // 0x18
  private int  <PlayableLevelCount>k__BackingField;   // 0x1C
  private int  <SelectorTargetWidth>k__BackingField;  // 0x20
  public int unlockType;                              // 0x40
  public string unlockInfo;                           // 0x48
  public void .ctor(SongsItem, int unlockType, string unlockInfo, bool[] chartUnlockInfo);
  public void Unlock();                               // 0x1DB1680
}
```

### 存档模块

```csharp
public class GameProgressSaveModule : ISaveModule {  // 3849
  private byte unlockFlagOfSpasmodic;  // 0x30
  private byte unlockFlagOfIgallta;    // 0x31
  private byte unlockFlagOfRrharil;    // 0x32
  private bool chapter8UnlockBegin;    // 0x40
  private readonly bool[] chapter8SongUnlocked;  // 0x48
  ...
}
```

存档键格式：`SaveManagement.Encrypt(key)` / `EncryptDES(key)`，成绩是 `"<songsId>.Record.<level>"`（字符串常量
`".Record."`，地址 `0x42AB950`）。mod 不写这条路，但**读**它——v1.1.0 起用它回答第九章的完成度，见下节。

`SaveManagement`（TypeDefIndex 3622）是静态类，键就是明文字符串，值分 bool / int / float / DateTime / string 五种：

```
HasKey 0x1CC4714   SaveBool 0x1CC509C   SaveInt 0x1CC5150   SaveString 0x1CC535C
LoadBool 0x1CC53D8  LoadInt 0x1CC5DE8    LoadString 0x1CC6248
```

## 第九章、课题模式与全部歌曲

### 两张合成卡不是章节资源

`ChapterSelector` 的卡来自 `GameInformation.chapters`，但 `"AllSong"` 和 `"ChallengeMode"` 不在这张表里：
`GameInformation.GetChapterWithCode`（RVA `0x1CBC4B8`）接到这两个 code 时**现造**一个 `Chapter`：

- `0x1CBC694` 起遍历 `chapters` 找 code 相等的项，找不到就到 `0x1CBC6AC` 比较 `"AllSong"`、`0x1CBC6C4` 比较
  `"ChallengeMode"`，两个都不等才走 `"Can not find chapter with code : \""` 的错误出口。
- `"AllSong"` 分支：`0x1CBC754` 取 `song.AllSongsBypassLimitedAndOthers`，`0x1CBC7B0` 调
  `SaveManagement.LoadBool("chapter8Passed", false)` —— **为 false 时把第八章的歌从列表里剔掉**，然后对每首歌调
  `CheckSongUnlock`（`0x1CBCA00`），`unlockType != -1` 的才 `Add`。
- `"ChallengeMode"` 分支：从 `challengeSongItems` 取 id（`0x1CBC8F4` 起），同样过 `CheckSongUnlock`。

所以这两个入口没有独立开关：**把章节/歌曲解锁规则改掉、并让 `chapter8Passed` 与第九章旗标为真，它们自然就完整了。**
场景侧两个入口本来就在 `assets/bin/Data/level6`：`AllSong` GameObject（path id 656）与其下的 `ClassMode`
（path id 17），按钮回调串是 `LoadSongSelector` + `"ChallengeMode"`；`"ClassMode"` 只是物件名，代码里没有这个字符串。

### `ChapterSelector.Start` 读的存档键

`RVA 0x1D56090`，把 `adrp`+`ldr` 的槽经 `.rela.dyn` 反查 `ScriptString` 得到（`literals.py` 的做法）：

```
GameCompleted 0x1D56374 / 0x1D56244   chapter8Passed 0x1D563D8 / 0x1D568AC
Chapter9Phase2Passed 0x1D56D90        chapter8UnlockSecondPhase 0x1D5693C
finishLegacyChapter 0x1D56268         ReadSideStory4Begin 0x1D562EC
IsSimulateMode 0x1D56A44              LastChapterSelectorIndex 0x1D56214
LastChapterSelectorPos 0x1D56FE4      NowLevel 0x1D571E8
```

第九章卡的封面走 `MainStory9` 分支（`0x1D56D60` 比较、`0x1D56DA0` 读 `Chapter9Phase2Passed`）：为 true 时用
`MainStory9_2` 的封面，否则把 `fakeCoverCode` / `fakeCoverBlurCode`（`ChapterSelectorUnlockInfo` 0x30 / 0x38）
设成第二阶段的假封面。

### 第九章的键（`GameProgressSaveModule..ctor` 的局部函数）

| 局部函数 | 键 | 类型 |
|---|---|---|
| `<Serialize>g__SerializeChapter9Keys\|39_7` | `Chapter9UnlockBegin` / `Chapter9UnlockSecondPhaseBegin` / `Chapter9Phase2Passed` / `Chapter9Phase2Step` / `C9BaselineChallengeReached` | bool ×4, int |
| 同上 | `C9SecretChallengeLifeTier` / `C9SecretChallengeSelectedLifeTier` / `C9SecretChallengePendingLifeUnlock` | int / int / bool |
| 同上 | `Chapter9SecretPassword` | string（默认 `"0"`） |
| `<Apply>g__SaveChapter9Keys` | 与上表同键 | — |

`Chapter9Phase2State.Step`（TypeDefIndex 4404）是常量而不是枚举：

```
Phase2Entry = 0  AwaitTrueHomeTrueWorld = 1  AwaitAmetrine = 2  AwaitPetrichor = 3  BaselineChallenge = 4
```

所以“第二阶段走完”= `Chapter9Phase2Step == 4` 且 `Chapter9Phase2Passed == true`。

### 为什么要连写侧一起守

`GameProgressSaveModule.Apply()` 内部经 `<Apply>g__Save*` 局部函数调用 `SaveManagement.SaveBool/SaveInt/SaveString`
把**它加载到的值**回写。只伪造读侧的话，下一次 `Apply()` 就会把这些值落盘，`playerprefs.xml` 立刻被污染。
因此 mod 对同一张键表成对处理：开时读侧答“已完成”，写侧直接跳过。

### 反例：不改的键

- `Chapter9SecretPassword`：`C9SecretAssetBundleProvider.SetPassword` 用它解密第九章的秘密 bundle，改它会让资源加载失败。
- `C9SecretChallengeLifeTier` / `SelectedLifeTier` / `PendingLifeUnlock`：生命限制档位，属难度不属完成度。
- `ChallengeModeRank`、`C8*Unlocked`、`*INSGrade`：评级与成绩位，属“记录”，mod 一贯不伪造。

`RemoveAllSongControl.Awake`（`0x1D5A144`）也读 `GameCompleted` / `chapter8Passed` 决定是否 `Destroy` 旧的全部歌曲入口
物件——这也是 `GameCompleted` 必须为 `"4.0"` 而不能只改第九章旗标的原因之一。

## 判定逻辑（反汇编确认）

枚举含义的直接依据是游戏自己写在字段上的 `[Tooltip]`，它们在 `stringliteral.json` 里是独立字符串：

```
"-1 : Always unlocked\n0 : Normal unlock\n1 : Money unlock\n2 : Key unlock (and)\n3 : Key unlock (or)\n4 : Key unlock for each chart"
"0 : Always appear\n1 : Appear with unlock\n2 : Appear with Key (and)\n3 : Appear with Key (or)"
"-1 : Always unlocked\n0 : Normal unlock\n1 : Key unlock (any)\n2 : Key unlock (all)"
"0: Always unlock\n1: Lock, required specified song reaching 88w\n2: Lock, required specified number of songs completing in Chapter Legacy\n3: Lock, required specified song reaching 92w\n4: For SideStory4..."
```

（分别属于 `ChapterSongItem.unlockType`、`.secretType`、`ChartUnlock.unlockType`、`ChapterSelectorUnlockInfo.unlockMode`。）

### `GameInformation.CheckSongUnlock`

```
RVA 0x1CBCCDC  void CheckSongUnlock(string, out int unlockType, out bool[] chartUnlocked, out bool appeared, out string)
```

- `0x1CBCF14` `mov w27, #-1`；`0x1CBCFCC` `cmn w27, #-1` / `b.eq 0x1CBDCFC`：找不到章节条目直接走“未解锁”出口。
- `0x1CBCFEC` `sub w9, w9, #1` + `0x1CBCFF0 cmp w9, #3` + `0x1CBFFF8..0x1CBD00C` 的 `adr`/`ldrb`/`br` 风格跳转表（表在 `0xC3534A`，实测 `[96, 73, 82, 184]`）：按 `ChartUnlock.unlockType - 1` 分派，即 `unlockType` 为 1..4（钥匙类）时才有条件判断。
- `0x1CBD0A4` `cbnz w27`：`unlockType == 0`（正常解锁）时去读 `GetSongAllRecord` 判断打没打过。
- 逐难度的循环在 `0x1CBD440..0x1CBD784`，按 `SongsItem.levels` 长度遍历，把每个难度的结果写进 `chartUnlocked[]`。
- `0x1CBD83C..0x1CBD85C` 写 `w19 = 1`，最后 `strb` 进 `appeared`。

结论：`unlockType == -1` 时该难度无条件解锁，把 `ChapterSongItem.unlockType` 设为 `-1` 则整首歌的 `unlockType`
返回值就是 `-1`——这正是 `SongSelectorItem..ctor` 需要的输入。

### `SongSelectorItem..ctor`

```
RVA 0x1DB0C28
0x1DB0FD4  bl  0x1DB125C              ; <DetectCoverAndBlurCode>40_0
0x1DB0FD8  cmn w23, #-1               ; unlockType == -1 ?
0x1DB0FDC  cset w8, eq
0x1DB0FE4  strb w8, [x20,#0x18]       ; <Unlocked>k__BackingField = (unlockType == -1)
```

即歌单条目是否显示锁定，**完全**由传入的 `unlockType` 决定，没有另设隐藏判定。
`PlayableLevelCount`（0x1C）与 `SelectorTargetWidth`（0x20）在同一函数里按难度数组长度写入，
宽度表为 `{200, 150, 115, 100}`（1~4 个难度）；难度数不足 4 时它还会补 `difficulty = -1` 的空难度。

### `ChapterSelector.Start`

```
RVA 0x1D56090
0x1D56518  bl GameInformation.GetChapterWithCode
0x1D57200  str w0, [x19,#0x2c]        ; _nowLevelIndex
0x1D570E0  GetComponent<...>(0x48)    ; ChapterInfo.openAnimation
0x1D57158  AnimationState.normalizedTime = 1
0x1D5717C  ldr x0, [x8,#0x58]         ; ChapterInfo.coverBlur，随后 Alpha = 0
0x1D571C0  ldr x1, [x8,#0x38]         ; coverAssetCode
```

`ChapterInfo` 布局：`chapterCode` 0x20、`songInfo` 0x28、`unlockInfo` 0x30、`coverAssetCode` 0x38、
`openAnimation` 0x48、`cover` 0x50、`coverBlur` 0x58、`play` 0x60、`locked` 0x68、`unlockTip` 0x70、
`open` 0xB8。章节卡的锁定即 `unlockMode != 0` 时显示 `locked`。mod 因此两层都做：改数据 + `locked:SetActive(false)`。


### 钥匙

```csharp
public class GameInformation : MonoBehaviour {
  public List<Key> keyStore;                                     // 0xF0
  public int GetRemainingUnlockTimes(string keyName, int kindOfKey);
  public Key FindKey(string keyName, int kindOfKey);
}

public class Key {                                             // 3597
  public string keyName;    // 0x10
  public int unlockedTimes; // 0x18
  public int kindOfKey;     // 0x1C  0 歌曲 / 1 收藏 / 2 插画 / 3 头像
  public int unlockTimes;   // 0x20
}
```

`GetRemainingUnlockTimes` 的调用点（`callers.py` 扫全部 `bl` 指令得到）：`CheckSongUnlock`、
`CollectionsControl.Start`、`Loading.<LoadImage>`、`SaturnOSControl.Start`、`StatsFrameController.InitAvatarList`、
`StatsFrameController.<InitBackgroundList>`。→ 只有 `kindOfKey == 0` 属于歌曲，mod 只对这个 kind 返回 `0`。

## 工具脚本

放在 `D:\Temp\TEMP\phigros-dump\`：

| 脚本 | 作用 |
|---|---|
| `callgraph.py <addr>...` | 列出方法体内所有 `bl`/`b` 目标及其方法名 |
| `callers.py <addr>...` | 扫描整个 `.text`，找出所有调用某地址的方法 |
| `literals.py <addr>...` | 把 `adrp`+`ldr` 解析成 `stringliteral.json` 里的字符串 |
| `extract.py` | 按需抽出 `dump.cs` 里的类定义 |
| `peek.py` | 读 ELF 段与指定虚拟地址 |

`literals.py` 的关键一步容易被忽略：`script.json` 的 `ScriptString.Address` 是 **metadata usage 槽**的地址，
不是代码里 `ldr` 的那个槽。要先用 ELF 的 `.rela.dyn` 把类型 `1027`（`R_AARCH64_RELATIVE`）的重定位读出来，
建一张“数据槽 → usage 槽”的反表，再把代码里的 `adrp`+`ldr` 算出的地址拿去查。直接拿 `ScriptString` 地址
去 grep 代码会一无所获。

另外：全 `.text` 用 capstone 逐条反汇编会跑不完（`libil2cpp.so` 一百多 MB，超过两分钟）。改成裸 `u32` 扫描
`adrp`（`(w & 0x9F000000) == 0x90000000`）和 `ldr`（`(w & 0xFFC00000) == 0xF9400000`）两个掩码即可，
秒级完成，本文所有 `0x1D56D90` 这类地址都是这么找出来的。

## 复现步骤（游戏更新后）

1. 重新 dump，`grep -n "class GameInformation"`、`"class ChapterInfo"`、`"class SongSelectorItem"`。
2. 确认上表字段偏移未变（`dump.cs` 里带 `// 0xNN`）。
3. 若 `CheckSongUnlock` / `SongSelectorItem..ctor` 的 RVA 变了，用 `callers.py` 重新定位。
4. 若 `ChartUnlock.unlockType` 的枚举含义变了，看 `ChapterSongItem` 上的 `[Tooltip]`——游戏把取值含义写在那里。
5. mod 本身不需要改：它按字段名读写，字段名是 IL2CPP 元数据里的字符串，不受偏移影响。
