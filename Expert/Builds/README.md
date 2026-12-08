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
Expert/Builds/
    index.json                                  <- generated, do not edit by hand
    targets.env                                 <- generated, what both menus read
    x64-regular/Mapsim_Assistance_Bot.ex5       <- mandatory
    avx/Mapsim_Assistance_Bot.ex5               <- optional
    avx2/Mapsim_Assistance_Bot.ex5              <- optional
    avx512/Mapsim_Assistance_Bot.ex5            <- optional
```

One folder per target, one file per folder, always named
`Mapsim_Assistance_Bot.ex5`. The version is not part of the path: a tag is the
version, and the tag archive carries this folder as it stood at that tag.

| folder id | MetaEditor CPU target | runs on | needed? |
|---|---|---|---|
| `x64-regular` | **X64 Regular** | every 64-bit CPU MetaTrader 5 runs on | **yes - the product cannot ship without it** |
| `avx` | AVX | Intel 2011+ (Sandy Bridge), AMD 2011+ (Bulldozer) | no |
| `avx2` | AVX2 + FMA3 | Intel 2013+ (Haswell), AMD 2015+ (Excavator); hidden by most VMs and by Wine | no |
| `avx512` | AVX512 + FMA3 | a small minority: Intel server/HEDT 2017-2020, AMD Zen 4+; dropped on Intel Core since 2021 | no |

## How to add a build

1. Open the Expert project in MetaEditor.
2. **Compile** menu (or project properties) -> **CPU target** -> pick one of the
   four names above. `X64 Regular` is the MetaQuotes target for public
   distribution; MQL5 Market accepts nothing else.
3. Copy the resulting `.ex5` into the matching folder here, replacing what is in
   it, keeping the file name `Mapsim_Assistance_Bot.ex5`.
4. From the repository root:

   ```powershell
   pwsh -File Tools\ea-builds.ps1 -Mode Sync
   ```

   `Sync` rewrites `index.json` with the real size and SHA-256 of every build, and
   copies the `x64-regular` file over
   `Expert/Meta_trader_5/Experts/Mapsim_Assistance_Bot/Mapsim_Assistance_Bot.ex5` -
   the path the shipped package and every already-installed menu download, which
   must always be the build that runs everywhere.
5. `pwsh -File Tools\ea-builds.ps1 -Mode Verify` says what is wrong, and CI runs
   it on every push that touches `Expert/`.

## What the menus do with it

`mapsim-menu.ps1` and `mapsim-menu.sh` (menu item *Expert Advisor*) read
`Expert/Builds/targets.env` from the tag they are about to install, then:

- verify the downloaded file against the recorded SHA-256, and refuse it if the
  digest does not match;
- pick a target according to the customer's CPU and the builds that actually
  exist. On Linux and macOS the CPU's own flags are readable, so the most capable
  supported build is chosen. On Windows a script cannot read SIMD flags through
  any documented API, so **the portable build is the default**; `best` is opt-in
  and an accelerated build that the terminal then refuses is replaced by the
  portable one automatically, because the terminal's log is the only honest
  answer on that platform;
- install it under the one name MetaTrader expects, and record the target, the
  digest and the size in `ea-state.env` so the state screen and a support ticket
  can say what is actually on the disk.

The shop serves `x64-regular` and only `x64-regular`: a web page is not allowed to
look at the visitor's CPU, so it can do no better than hand out the build that
runs everywhere.

## Checking it

Three commands, all offline, all runnable from a checkout:

```powershell
pwsh -File Tools\ea-builds.ps1 -Mode Verify   # the catalogue matches the files on disk
pwsh -File Tools\test_menu_170.ps1            # the Windows menu: selection, digest, fallback, Persian
```

```sh
sh Tools/test_menu_170.sh                     # the same promises out of the shell menu
```

The two harnesses lift the functions out of the menu files instead of running an
install, so they can answer what the menu would decide for a CPU that reports AVX2,
one that reports nothing, a digest that disagrees and a MetaTrader log that refused
the file yesterday - without touching a terminal.

## What is worth compiling

`x64-regular` always. `avx2` is the only optional build with any real case for it,
and it is a small one: the speed difference between CPU targets shows up in
tight numeric loops - strategy-tester optimisation, heavy indicator maths, machine
learning - while this Expert spends its time on order logic, files, alerts and
web requests. `avx` sits between two eras nobody is buying any more, and
`avx512` is a build that will not load on most machines sold this year, including
the one this product is developed on. Every extra target is one more file that can
be published in the wrong slot, so the folders are here for them and the
recommendation is not to fill them.
