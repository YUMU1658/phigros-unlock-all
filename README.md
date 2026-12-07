# phigros-unlock-all

A Phigros++ mod that unlocks every official song, every difficulty and every chapter card, finishes Chapter 9's story
progress, and opens **Challenge Mode** and **All Song**, from an **Unlock** tab it adds to the game's settings. One
switch opens the game up; another locks it all back, exactly as it was.

**No save is written, no score is forged, RKS is untouched.** The unlocking lives in the game's memory while it runs:
what it changes on the game's own objects is written back by `Lock everything again`, and what it answers in place of the
save is answered at read time, so quitting the game is a full undo.

## Features

- **Songs**: every official song of the song list shows up and can be picked.
- **Difficulties**: every level of every song is playable — EZ / HD / IN / AT, including the charts that normally want
  an AT unlock, a Chapter 8/9 hidden song or a key.
- **Chapters**: every card of the chapter screen opens, with no lock.
- **Chapter 9, finished**: the chapter reads as completed — its second phase passed, its last step reached, and every
  song of it unlocked, up to and including `Happy Ending`. Its card is drawn finished, without the fake second-phase
  cover.
- **Challenge Mode and All Song**: both entries are whole. `ChallengeMode` and `AllSong` aren't stored chapters — the
  game builds them from the song list — so the flags they are built from (and the per-song checks behind them) are what
  this mod answers.
- **Reversible**: `Lock everything again` writes the game's own `unlockType`, `unlockMode` and `secretType` back, field
  by field, and stops answering the save, which the game then reads for itself again.
- **The game's own content only**: custom chapters (fan charts and Phira packs of `phigrospp.charts`) are never touched.

## Installing

**From the game**: Settings → **Mods** → *Install from GitHub*, with
`https://github.com/YUMU1658/phigros-unlock-all` on the clipboard. This installs the latest release, which is the way to
get updates too.

**By hand**: copy `mod.zip`'s `init.lua` to the mods folder, or push it with adb:
```bash
adb push init.lua /sdcard/Android/data/sh.molly.phigrosplusplus/files/phigros++/mods/unlock-all/init.lua
# adb push leaves the file owned by the shell, which the app can't open
adb shell chmod -R a+rwX /sdcard/Android/data/sh.molly.phigrosplusplus/files/phigros++/mods/
```

Phigros++ loads the mods when it starts; the **Mods** tab reloads them without a restart.

## Using it

1. Open the game, then Settings → the **Unlock** tab.
2. Turn `Unlock everything` on, or tap `Unlock every chart and chapter`.
3. Go back to the chapter screen or the song list: everything is open, Chapter 9 included.
4. To undo it, tap the red `Lock everything again`, then go back to the song list (or restart the game).

The rows say how many songs, charts and chapters this mod unlocked.

## What it changes

The game doesn't look at the save to decide whether a chart is open: it reads the unlock rules **it holds in memory,
when it builds a screen**. So this mod rewrites those rules in place, and keeps what they were in memory under the
chapter code / song id / level index, which `Lock everything again` writes back.

| Object | Field | Meaning |
|---|---|---|
| `Chapter.unlockInfo` | `unlockMode` | `0` always unlocked; `1..4` a condition (a song at 880k, keys, Legacy clears…) |
| `ChapterInfo.unlockInfo` | `unlockMode` | the same, on each card of the chapter screen |
| `ChapterSongItem` | `unlockType` | `-1` always unlocked; `0` normal; `1` bought; `2..4` keys |
| `ChapterSongItem` | `secretType` | `0` always shown; `1..3` shown once unlocked |
| `SongsItem.unlockInfo[i]` | `unlockType` | one `ChartUnlock` per difficulty, `-1` always unlocked |

The story, though, isn't a field of an object in memory: the game asks its save, several times, while it builds the
chapter screen and the song lists. So the mod also answers `SaveManagement`'s reads, and drops the writes to the same
keys so an answered value can never reach the disk:

| Key | Answered as | What the game does with it |
|---|---|---|
| `GameCompleted` (string) | `"4.0"` | calls the main story over; draws the Chapter 9 card as finished instead of under a fake cover |
| `Chapter9Phase2Passed` (bool) | `true` | keeps Chapter 9's card, and lets its hidden songs through `CheckSongUnlock` |
| `Chapter9Phase2Step` (int) | `4` | `BaselineChallenge`, the last step of the second phase |
| `chapter8Passed` (bool) | `true` | lets **All Song** keep the Chapter 8 songs in its list |
| `C9BaselineChallengeReached` (bool) | `true` | its last step, reached |
| `C9{Implexrough,AboutTheUniverse,Evanescent,ExoplanetaryMirage,EntranceToTheChaos,S6,Ametrine,Petrichor,Hate,DesultorySignals,Message,HappyEnding}Unlocked` | `true` | the songs and the ending of the ninth chapter |

Deliberately **not** answered: `Chapter9SecretPassword` (the cipher for the chapter's secret bundle — answering it would
break asset decoding), the `C9SecretChallengeLifeTier` / `SelectedLifeTier` / `PendingLifeUnlock` life-limit tiers (a
difficulty setting, not progress), `ChallengeModeRank`, and every `C8*Unlocked` and `*INSGrade` key: those are records
and ratings, and this mod doesn't forge records.

Dropping the writes matters twice as much as it looks: `GameProgressSaveModule` saves what it loaded, so a read answered
here would otherwise be written straight back to the save.

Because of that:

- **no `SaveManagement` write reaches the file**: `SaveBool` / `SaveInt` / `SaveString` are dropped for the keys above
  (and only those), so `com.PigeonGames.Phigros.v2.playerprefs.xml` is byte for byte unchanged;
- **no `LevelRecord` touched**: no score, accuracy or FC flag is invented;
- **no effect on cloud sync** (Phigros++ uploads the save, and the save didn't change);
- **RKS doesn't move**: `GameInformation.UpdateRankingScore` computes it from the records, which didn't change.

Three safety nets on top:

- `GameInformation.GetRemainingUnlockTimes` (keys left) answers `0` for `kind == 0` (songs) only, so collections,
  avatars and illustrations (kinds 1..3) keep their own keys.
- `SongSelectorItem..ctor`: only `Unlocked` is set. The level count and the bar's width are left alone, because the game
  derives them from the charts it found unlocked and counts them down from four (`4 → 3 → 2`, width `100 → 115 → 150`),
  which is how a song without an AT shows three levels.
- Around `ChapterSelector.Start`: cards the screen already drew locked get `locked:SetActive(false)` and their
  `play` / `open` buttons made interactable.

### Songs without an AT

A song's `levels`, `difficulty` and `charter` arrays are four entries long whether or not it has four charts. The slots
it doesn't fill are **placeholders**: `difficulty = 0`, an empty `charter`. The game keeps them off the song list by
leaving their chart locked, and `SongSelectorItem..ctor` counts one level less for each.

So the mod leaves a placeholder's `ChartUnlock.unlockType` alone instead of setting it to `-1`. Unlocking one would make
the game count four levels and show the placeholder as an **"AT 0"**. `realLevel()` decides: a slot is real when its
`difficulty` is above 0 (no chart in the game is difficulty 0), and an empty `charter` says the same when the difficulty
array can't be read.

## Compatibility

- Every read and write of the game's fields goes through `pcall` and nil checks: **if a game update moves something,
  the mod skips it silently instead of breaking a screen**.
- It hooks twelve methods — `SongSelector.Start`, `ChapterSelector.Start`, `ChapterSelector.LoadSongSelector`,
  `SongSelectorItem..ctor`, `GameInformation.GetRemainingUnlockTimes`, `GameInformation.Awake`, and
  `SaveManagement`'s `LoadBool` / `LoadInt` / `LoadString` and `SaveBool` / `SaveInt` / `SaveString` — and all of them
  do nothing while the switch is off.
- A method a game update moved doesn't keep the mod from loading: the hooks that still exist work, unlocking what it
  can, and an `N hooks of this mod are missing on this game` row appears saying so.
- It coexists with `charts.lua`'s own hooks on `SaveManagement`: those touch `LastChapter*` and
  `LastChapterSelectorIndex`, none of which this mod answers or drops.
- Before the game has built its catalog (`GameInformation.main` is nil) it retries every 0.5 s, at most 20 times.
- Tested against the structure of **Phigros 4.1.0.1** (the version the fields above were read from, see
  `notes/il2cpp-findings.md`).

## Verification

Static, no device needed:

```bash
luac5.4 -p init.lua                                  # syntax
luacheck --config tests/.luacheckrc init.lua         # 0 warnings / 0 errors
lua5.4 tests/run.lua                                 # 63 checks, all passing
```

`tests/harness.lua` re-creates Phigros++'s `CS` / `hook` / `setting` / `button` / `link` / `row` surface, a
`SaveManagement` over a key/value store, and the parts of the game's logic the result depends on (`CheckSongUnlock`'s
`-1`/`0` branches, `SongSelectorItem.ctor`'s `Unlocked = unlockType == -1`, a chapter card locked while
`unlockMode ~= 0`). `tests/run.lua` asserts that:

- with the switch off, the game's data doesn't change at all;
- with it on, every **real** chart of every song answers unlocked, and no placeholder does;
- a song without an AT keeps its three levels (width 115) and a song with one keeps four (width 100) — the regression
  that used to show an "AT 0";
- every song list item and every chapter / chapter song answers "unlocked";
- the chapter screen's cards are unlocked and shown, including after a redraw;
- the ninth chapter's flags answer completed, Chapter 9's card is drawn without a fake cover, and keys outside the list
  (`Chapter9SecretPassword`, `ChallengeModeRank`, anything unknown) still answer the save's own value;
- a save of any answered key doesn't reach the store, and a save of any other key still writes;
- `Lock everything again` restores the snapshot field by field and the save's own answers;
- unlocking twice changes nothing more;
- a missing catalog, a missing field, a moved method or a game without `SaveManagement` doesn't throw;
- nothing is ever written to a file;
- keys are answered for songs only;
- custom songs are left alone.

## Testing on a device

Assumes an arm64 device with Phigros++ built for `phigros 4.1.0.1` (see Phigros++'s `phigrospp/GAMES`).

```bash
adb shell am force-stop sh.molly.phigrosplusplus
adb logcat -c && adb logcat -s phigros++
```

1. Settings → **Unlock** shows `Unlock everything` and the two buttons.
2. Turn the switch on → the chapter screen: every card opens, no lock, and Chapter 9's card wears its normal cover.
3. Open any chapter → the song list: any song's EZ / HD / IN / AT can be picked.
4. Play a chart that was locked before (a keyed hidden song, say): it starts and finishes normally.
5. Open **All Song**: the Chapter 8 songs are in the list. Open **Challenge Mode**: it starts.
6. After the result screen, RKS is unchanged and no record appeared (`records()` shouldn't gain one).
7. `Lock everything again` → back to the song list: the locks are back and Chapter 9 shows its real progress again; a
   restart makes it certain.
8. `adb logcat -s phigros++` shows no error from this mod.

## Known limitations

- **Runtime only**: when the switch is on, a freshly started game unlocks again on load; when it's off, the game behaves
  exactly as shipped.
- **The save is deliberately untouched**, so opening the same account's cloud save on another device (or stock Phigros)
  won't show the unlock — that's the price of not polluting it.
- **Chapter 9's story is answered, not played**: the chapter reads as finished, so its set pieces and entrance
  animations may still be routed by the game's own rules. Nothing about the *records* of those songs is invented.
- **Collections, avatars and illustrations are not covered**, by choice.

## Files

| File | Role |
|---|---|
| `init.lua` | the mod itself (the file a release's `mod.zip` carries at its root) |
| `tests/harness.lua` | the Phigros++ / game test doubles |
| `tests/run.lua` | the 63 checks |
| `tests/.luacheckrc` | the same globals whitelist Phigros++ uses |
| `notes/il2cpp-findings.md` | what the mod relies on, and how it was found (classes, offsets, RVAs, jump tables) |
