# Seraph Duo

**VEIN** · v1.0.5-beta.1 · 0.026 Hotfix 4 • Steam 27633231

[**Download this release**](../../releases/tag/v1.0.5-beta.1) · [Latest downloads](../../releases) · [Change history](CHANGELOG.md) · [Report an issue](../../issues/new/choose)

**Experimental prerelease**

Fly with agility-based range, shield yourself and smite zombies. Pair with a private guest. Recharge a Taser phaser at switches and sweep with a crescent blade.

![Mod art or model preview](src/mod/Model-Preview.png)

*Illustration or model preview. Live gameplay has not been verified.*

## First steps in the game

G toggles flight. H activates Holy Shield. Q uses a held relic. F6 checks status. F8 near a switch charges a held phaser. Leave the Taser unloaded. See Controls.txt for movement, equipment and diagnostics.

Open the included guides locally after extracting the ZIP. [Batleth 1.0.5](assets/Batleth-1.0.5.html) · [Controls](assets/Controls.txt)

## Before installing

- **Target build** — 0.026 Hotfix 4 • Steam 27633231
- **Requirements** — Install [VEINStable UE4SS 4.x](https://www.nexusmods.com/vein/mods/236?tab=files) separately and check the loader log. Setup uses [Python 3.10 or newer](https://www.python.org/downloads/). No Python packages are needed.
- **Saves** — Start with a disposable world. Items granted in play can remain after removal. Make a separate manual save before changing mods.
- **Multiplayer** — Private host and one guest only. Match settings. Once ready the host presses F7, then the guest within 60 seconds. Guest actions can send visible local chat.
- **Conflicts** — Avoid multiple loader builds, duplicate Seraph scripts, hotkey and relic model conflicts. Automatic checks cannot detect every gameplay conflict.

## Windows

1. Close the game. Under Releases → Assets download **Seraph-Duo-v1.0.5-beta.1.zip** and choose Extract All. Keep the entire extracted folder together outside the game.
2. Double-click `Install.cmd`. If Python is missing, the launcher can offer a per-user installation through Windows Package Manager.
3. Check that setup reports success. If asked to choose an installation, select the game folder containing `Vein.exe`. Drag that folder onto the installer to specify it directly.

To check the download in PowerShell use `Get-FileHash ".\Seraph-Duo-v1.0.5-beta.1.zip" -Algorithm SHA256`. Compare the full digest with the accompanying .sha256 file.

### Linux and macOS

This build requires Windows for the game hooks or PowerShell tools. Linux, Proton and macOS are unsupported. The shell entry points report that limitation without changing the game.

## Customize

Edit `config/settings.json` before the first installation. On subsequent runs the saved copy at `~/.game-mod-settings/vein/settings.json` takes priority. The tilde means your user folder. Edit that file while the game is closed and run setup again. To apply a new configuration explicitly, run `.\Install.cmd --config ".\config\settings.json"` from PowerShell. Use JSON values and double quotes for text. Invalid values cancel setup. Switch a feature off with `false` where offered. Guides show default values.

| Setting | Default | Allowed | Effect |
|---|---|---|---|
| `flyKey` | `"G"` | A–Z, F1–F12, SpaceBar, LeftControl, LeftShift | Fly key. |
| `shieldKey` | `"H"` | A–Z, F1–F12, SpaceBar, LeftControl, LeftShift | Shield key. |
| `smiteKey` | `"Q"` | A–Z, F1–F12, SpaceBar, LeftControl, LeftShift | Smite key. |
| `statusKey` | `"F6"` | A–Z, F1–F12, SpaceBar, LeftControl, LeftShift | Status key. |
| `pairKey` | `"F7"` | A–Z, F1–F12, SpaceBar, LeftControl, LeftShift | Pair key. |
| `chatShortcuts` | `true` | true, false | Chat shortcuts. |
| `chargeKey` | `"F8"` | A–Z, F1–F12, SpaceBar, LeftControl, LeftShift | Charge key. |
| `phaserMouse` | `true` | true, false | Phaser mouse. |
| `corpseKeyEnabled` | `true` | true, false | Corpse key enabled. |
| `upKey` | `"SpaceBar"` | A–Z, F1–F12, SpaceBar, LeftControl, LeftShift | Up key. |
| `downKey` | `"LeftControl"` | A–Z, F1–F12, SpaceBar, LeftControl, LeftShift | Down key. |
| `forwardKey` | `"W"` | A–Z, F1–F12, SpaceBar, LeftControl, LeftShift | Forward key. |
| `backKey` | `"S"` | A–Z, F1–F12, SpaceBar, LeftControl, LeftShift | Back key. |
| `leftKey` | `"A"` | A–Z, F1–F12, SpaceBar, LeftControl, LeftShift | Left key. |
| `rightKey` | `"D"` | A–Z, F1–F12, SpaceBar, LeftControl, LeftShift | Right key. |
| `baseRange` | `112.5` | 0.1–562.5 | Base range in meters. |
| `metresPerLevel` | `10` | 1–100 (integer) | Metres per level. |
| `speed` | `15` | 1–100 (integer) | Speed. |
| `verticalSpeed` | `8` | 1–100 (integer) | Vertical speed. |
| `rechargeSeconds` | `8` | 1–100 (integer) | Recharge seconds in seconds. |
| `shieldDuration` | `9` | 1–100 (integer) | Shield duration in seconds. |
| `shieldCooldown` | `12.5` | 0.1–100 | Shield cooldown in seconds. |
| `smiteRadius` | `8` | 1–100 (integer) | Smite radius. |
| `smiteDamage` | `150` | 1–750 (integer) | Smite damage. |
| `smiteCooldown` | `8` | 1–100 (integer) | Smite cooldown in seconds. |
| `phaserShots` | `12` | 1–100 (integer) | Phaser shots. |
| `phaserDamage` | `180` | 1–900 (integer) | Phaser damage. |
| `phaserRange` | `35` | 1–175 (integer) | Phaser range in meters. |
| `phaserCooldown` | `0.75` | 0.1–100 | Phaser cooldown in seconds. |
| `switchRange` | `2.5` | 0.1–100 | Switch range in meters. |
| `bladeDamage` | `220` | 1–1100 (integer) | Blade damage. |
| `bladeRange` | `3` | 1–100 (integer) | Blade range in meters. |
| `bladeCooldown` | `2` | 1–100 (integer) | Blade cooldown in seconds. |
| `showNotifications` | `true` | true, false | Show notifications. |
| `weaponAxis` | `"auto"` | X, Y, Z, auto | Weapon axis. |
| `weaponFlip` | `false` | true, false | Weapon flip. |
| `weaponTwist` | `0` | -360–360 (integer) | Weapon twist. |
| `wingBack` | `22` | -360–360 (integer) | Wing back. |
| `wingHeight` | `42` | -360–360 (integer) | Wing height. |
| `startupSeconds` | `15` | 1–100 (integer) | Startup seconds in seconds. |
| `autoKit` | `true` | true, false | Auto kit. |
| `resumePair` | `true` | true, false | Resume pair. |
| `visuals` | `true` | true, false | Visuals. |
| `simpleWings` | `true` | true, false | Simple wings. |
| `animateWings` | `false` | true, false | Animate wings. |
| `labelItems` | `false` | true, false | Label items. |
| `enableHooks` | `true` | true, false | Enable hooks. |
| `traceNative` | `true` | true, false | Trace native. |

## Upgrade or remove

Extract a new release to a fresh folder. Close the game and run the new installer. Backups of replaced versions go in `.mod-backups` under the selected folder. Removal moves the verified mod there. Existing untracked copies and edited files block replacement. If migrating from a personal build with no receipt, move that mod outside the game first and transfer settings manually. Keep unknown files and other mods intact.

Close the game and double-click `Uninstall.cmd` or run `.\Uninstall.cmd`. To remove personal settings too, run `.\Uninstall.cmd --purge-config`. Any separate loaders, backups and saved progress stay in place. Use a pre-mod save for rollback.

## Known issues and testing

The 1.0.0 host crash was reported. Later mitigations need live validation. Detailed procedural meshes are experimental.

Offline checks include source and configuration validation, ZIP verification, and installation and removal in an isolated Windows test folder. No live game or multiplayer test was performed for this repack.

**Next test** — Verify host stability across travel and respawn. Check guest controls and visuals.

## Troubleshooting

- If setup cannot find the game, run it once and close it. Select the game folder containing `Vein.exe`.
- If verification fails, extract a fresh matching release. Check for duplicates, competing mods and a changed game build.
- If the feature is missing, check that the game loaded the mod and its dependencies. Use a temporary save to isolate conflicts.
- [Submit a bug report](../../issues/new/choose) with version, load order, expected behavior and steps to reproduce. Redact personal paths and account details.

## Credits and source

Created with AI assistance. Original code is MIT licensed. The code license excludes artwork, audio, game content, trademarks and third-party tools. Included original media is supplied for use with this mod. Assets referenced by game ID come from the player’s installation. Thanks to the UE4SS contributors. [Game community](https://steamcommunity.com/app/1857950/discussions/) · [License](LICENSE)

From a source checkout run `python -B -m unittest discover -s tests` and `python scripts/pack.py v1.0.5-beta.1`. The ZIP and checksum appear in `dist`. Install from the player ZIP for generated content. See [maintenance notes](MAINTAINING.md).
