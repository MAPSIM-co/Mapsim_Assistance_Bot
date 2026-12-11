# Expert builds, one per CPU target

MetaEditor compiles an Expert for **one instruction set at a time**. A file built
for `AVX2 + FMA3` will not load on a machine whose CPU does not have those
instructions - MetaTrader refuses it and writes one line to its own log:

```
your CPU architecture does not allow to run the file 'Mapsim_Assistance_Bot.ex5': AVX2 required, you have X64 only
```

That is why this folder exists. One compiled binary cannot answer every customer
machine. Here the repository carries a build per target, and both menus pick the
one that belongs on the machine they are running on.

## Layout

```
Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot/
    index.json                                  <- generated, do not edit by hand
    targets.env                                 <- generated, what both menus read
    x64-regular/Mapsim_Assistance_Bot.ex5         <- portable fallback
    avx/Mapsim_Assistance_Bot.ex5                 <- AVX
    avx2/Mapsim_Assistance_Bot.ex5                <- AVX2 + FMA
    avx512/Mapsim_Assistance_Bot.ex5              <- AVX512F + FMA
```

One folder per target, one file per folder, always named
`Mapsim_Assistance_Bot.ex5`. A product tag identifies the delivery snapshot, not
its EA code version. The current catalogue records actual EA **24.0.48**, confirmed
from the owner's MQL source. Hashes and byte counts do not decode compiler metadata;
the version itself was read back out of the compiled property table, where each of the
four files carries `24.48` once and no other version string. The published delivery tag
`v24.0.48` belongs to an older change set and is not this code version.

| Folder id | Compiler target supplied by the owner | Required detected capabilities |
|---|---|---|
| `x64-regular` | X64 Regular | no accelerated instructions; mandatory fallback |
| `avx` | AVX | `avx` |
| `avx2` | AVX2 + FMA3 | `avx2` and independently verified `fma` |
| `avx512` | AVX512 + FMA3 | `avx512f` and independently verified `fma` |

All four targets are included in this release. CPU model names and generation dates
are not capability evidence. The catalogue records the owner's target labels;
it verifies file integrity, not the compiler settings embedded in an `.ex5`.

## How to add a build

1. Open the Expert project in MetaEditor.
2. **Compile** menu (or project properties) -> **CPU target** -> pick one of the
   four names above. `X64 Regular` is the MetaQuotes target for public
   distribution; MQL5 Market accepts nothing else.
3. Copy the resulting `.ex5` into the matching folder here, replacing what is in
   it, keeping the file name `Mapsim_Assistance_Bot.ex5`.
4. From the repository root:

   ```powershell
   pwsh -File Tools\ea-builds.ps1 -Mode Sync -ExpertVersion 24.0.48
   ```

   `Sync` regenerates `index.json` and `targets.env` from the target files. Supply
   the actual EA version when importing a newly compiled version; otherwise the
   existing catalogue version is retained. The portable source is the file inside
   `x64-regular/`, not a flat duplicate. Menu 1.9.0 understands this layout; update
   and reopen older menus before installing it.
5. `pwsh -File Tools\ea-builds.ps1 -Mode Verify` says what is wrong, and CI runs
   it on every push that touches `Expert/`.

To import the owner's complete four-folder compilation directory in one operation:

```powershell
powershell -NoProfile -File Tools\ea-builds.ps1 -Mode Sync -ImportFrom 'D:\path\to\Mapsim_Assistance_Bot'
powershell -NoProfile -File Tools\ea-builds.ps1 -Mode Verify
```

All four source folders must each contain exactly one nonempty canonical `.ex5`.
The import validates all source folders before copying and preserves the originals.
`Verify` checks canonical paths, required flags, ranks, hashes, sizes and the
portable target. It cannot establish the source revision or benchmark performance.

## What the menus do with it

`mapsim-menu.ps1` and `mapsim-menu.sh` (menu item *Expert Advisor*) read
`Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot/targets.env` from the resolved commit:

- Menu 1.9.0 defaults to the highest published target whose requirements are verified.
  Windows reads OS-enabled AVX/AVX2/AVX512F with documented
  `IsProcessorFeaturePresent` values 39/40/41 (Windows 10 2004+), and checks CPUID FMA
  separately. Linux intersects logical-CPU flags; macOS reads each capability with
  `sysctl`. Unknown capabilities and ARM/emulation paths use the portable target.
- `best` follows that same safe policy; `portable` requests X64 Regular. An accelerated
  pin is refused unless all its requirements are verified. Missing portable is an
  error, not permission to guess a more demanding target.
- Selected and fallback files must match the catalogue's SHA-256, byte count and
  canonical path. Each destination is staged, replaced and read back.
- The active file is always
  `MQL5/Experts/Mapsim_Assistance_Bot/Mapsim_Assistance_Bot.ex5`. Old nested variants
  and flat Mapsim copies are backed up under the menu configuration directory's
  `ea-backups`, outside the active Experts tree. Unrelated Experts are not moved.
- Target, digest and size are recorded in `ea-state.env`. Automatic updates revisit
  saved terminal selections only; older POSIX installs need one interactive selection
  to create `ea-terminals.txt`.
- A fresh Mapsim-specific CPU refusal triggers a verified portable fallback during
  installation or the next menu check. Old log lines and unrelated Experts do not.
  An installation success is not proof that MT5 has loaded the EA.

The shop serves `x64-regular` and only `x64-regular`: a web page is not allowed to
look at the visitor's CPU, so it can do no better than hand out the build that
runs everywhere.

## Checking it

Offline checks, runnable from a checkout without touching a live terminal:

```powershell
pwsh -File Tools\ea-builds.ps1 -Mode Verify   # the catalogue matches the files on disk
powershell -NoProfile -File Tools\test_menu_170.ps1  # Windows selection, installation and Persian
powershell -NoProfile -File Tools\test_menu_agent.ps1 # isolated Windows Agent/task upgrade
```

```sh
sh Tools/test_menu_170.sh                     # the same promises out of the shell menu
```

The two harnesses lift the functions out of the menu files instead of running an
install, so they can answer what the menu would decide for a CPU that reports AVX2,
one that reports nothing, a digest that disagrees and a MetaTrader log that refused
the file yesterday - without touching a terminal.

## Release boundaries

Maintain all four owner-supplied targets in separate folders. Keep X64 Regular as
the browser choice and fallback. Never install all four alternatives into MT5:
select one and use the canonical installed filename above. Do not claim a speed
improvement or compiler/source identity from a checksum. Menu 1.9.0 resolves `main`
to a commit and downloads that archive, using the catalogue's actual EA version and
digest to detect changes. Explicit legacy tag installs remain supported separately.
Product tags record delivery snapshots; website plans bind to their configured
immutable repository snapshot. Agent and dashboard tags remain separate channels.
