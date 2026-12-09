# Notes for Claude: the `windows-build-clipboard-fix` branch of this fork

This fork of [viking-gps/viking](https://github.com/viking-gps/viking) builds
Viking 1.11 for Windows with a few changes the user wants. GitHub Actions builds
it, tests it on a Windows machine and offers a **portable zip** and an
**installer** for download. This file is the hand-over for later sessions:
read it fully before changing anything.

## Start here

- **You are on `windows-build-clipboard-fix`.** It is the most complete branch:
  everything from `windows-build` plus the clipboard fixes, a patched GTK, an
  installer and a debug kit.
- **The user wants it kept separate** (Dec 2026): do **not** merge it into
  `windows-build` or `master`, and do not open pull requests, unless the user
  asks. Docs-only commits on `windows-build` (its `CLAUDE.md`) are allowed.
- **Sessions only read the `CLAUDE.md` of the branch they start on.** `master`
  has none. If a session starts on `master` or `windows-build`, check out this
  branch first (`git fetch origin windows-build-clipboard-fix`).
- **Push only with the user's OK** to branches other than the one the session
  was given. This branch builds on every push that changes more than `.md` files.
- **Open problem:** a right-click crash on the user's PC is still unexplained;
  see [Open problem](#open-problem-right-click-crash-on-the-users-pc).

## Branches

| Branch | What it is | Status |
|---|---|---|
| `master` | Upstream Viking at `c7a0af6a` (25 Nov 2026), unchanged. | No `CLAUDE.md`. |
| `windows-build` | Portable Windows build: 999 fix + 1.10 waypoint symbols. | Last run 47560736249. Unchanged by the clipboard work except docs. |
| `windows-build-clipboard-fix` | **This branch.** `windows-build` + clipboard fixes + patched GTK + installer + debug kit. | **Current.** Last full run 48317946403 passed. |
| `claude/vigilant-goldberg-g328k4` | `master` + only the Viking clipboard fix (`e805064`). Made for a possible upstream pull request. | Not used further. |

## Current state (9 Dec 2026)

Last full run: <https://github.com/elivian/viking/actions/runs/48317946403>
(all jobs passed). Its artifacts (download on the run page, logged in to GitHub):

| Artifact | What it is | For whom |
|---|---|---|
| `Viking-installer` | `viking-win64-1.11.0.0-custom.exe`, about 21 MB. **Replaces** an installed official Viking 1.11. | The user, for daily use. |
| `Viking-1.11-portable-win64-clipboard-fix` | Portable folder (zip), no install needed. | Testing. |
| `Viking-debug-kit` | Portable folder + `viking-debug.exe` + GTK/GLib debug symbols + Dr. Mingw; `RUN-DEBUG.bat` writes `crash-report.txt`. | Getting a backtrace from the user's PC. |
| `viking-debug-exe` | Unstripped `viking-debug.exe`, `viking-nofix.exe`, `viking-origgtk.exe`, `.debug` files, original `libgdk-3-0.dll`. | Internal, used by the Windows job. |
| `windows-screenshots` | Screenshots of the Windows test. | Checking the test. |

What the build contains (also listed for the user in `windows/portable/CHANGES-custom.txt`,
which the installer puts into `C:\Program Files\Viking`):

1. **999 fix**: new waypoints continue after "999" with "1000".
2. **1.10 waypoint symbols**: large symbols look as in Viking 1.10.
3. **Viking clipboard fix** in `src/clipboard.c`.
4. **Patched GTK 3.24.34** (Windows clipboard queue fix).
5. HTTPS certificate checks on; no geotagging (see the build section).

Shown on GitHub's Windows machine (Windows Server 2025): every DLL loads; the
999 dialog suggests "1000"; symbols have the 1.10 look; map tiles download over
HTTPS; the folder menu does not crash with text on the clipboard; the installer
installs silently, the installed `viking.exe --version` works, and it uninstalls.
**Not shown on GitHub:** Windows 10 (the user's system). The user installs and
tests on their own PC.

## The user's decisions

- Installer **replaces** the official Viking 1.11 (same name "Viking", folder
  `C:\Program Files\Viking`, registry key `viking`, Start-menu entry). Chosen over
  a side-by-side install. In "Apps & features" it shows as "Viking 1.11.0.0 (x64)",
  like the official one; `CHANGES-custom.txt` in the program folder tells them apart.
- "My preferred image/icon file" means the **1.10 waypoint symbols** (revert of
  upstream `20dbc6bf`), not a program icon.
- Keep this branch **separate** from `windows-build`; document it on GitHub.
- The user's style: concise, simple words, cautious, explain the *why*.

## The clipboard crash: what was found (proven)

Symptom reported by the user: in a TrackWaypoint layer, right-clicking the
**Tracks** folder freezes Viking for about 4 seconds, then Viking exits without
a message. Also "random" crashes, especially with large files with many
waypoints. Also in upstream master.

Two real bugs were found and fixed:

1. **Viking bug** (`src/clipboard.c`, `a_clipboard_type()`, commit `019139a`;
   same change as `e805064` on `claude/vigilant-goldberg-g328k4`). It passed a
   freshly allocated value to the *asynchronous* `gtk_clipboard_request_targets()`
   and freed it right away; the callbacks later wrote into freed memory, and the
   answer was read before it was set. Now synchronous
   (`gtk_clipboard_wait_for_targets()` / `gtk_clipboard_wait_for_contents()`).
   Only the folder menus (Tracks / Waypoints / Routes) call it, to decide whether
   "Paste" is clickable. Paste stays greyed out after copying a whole *layer*:
   only tracks/waypoints can be pasted into a folder (correct).
2. **GTK bug** in openSUSE's `mingw64-gtk3` **3.24.34**, function
   `queue_open_clipboard()` in `gdk/win32/gdkselection-win32.c`:
   `g_slice_new` (not zeroed) followed by `g_set_object (&info->requestor, ...)`,
   which unrefs a garbage pointer. Later GTK 3.24 has `g_slice_new0` +
   `g_object_ref` (seen on GitHub's GNOME/gtk mirror, branch `gtk-3-24`). It runs
   whenever Viking asks for clipboard contents or another program asks Viking.
   The workflow rebuilds openSUSE's GTK with the two-line patch
   `windows/portable/gtk3-win32-clipboard-queue.patch`.

Evidence (run 47570406167, text on the clipboard, mouse right-click on Tracks
under gdb): original GTK + Viking fix crashed on the first right-click with
`g_object_unref (0xbaadf00dbaadf00d)` ← `g_set_object` ← `queue_open_clipboard`
(`gdkselection-win32.c:1960`, `action=TARGETS`); patched GTK, with or without
the Viking fix, opened the menu 8 times without crashing. `0xbaadf00d` is the
fill value of Windows' debug heap (under a debugger); without a debugger the
garbage is random, so the crash is random.

The user confirmed once that emptying the clipboard stopped the crash, but
later said that was probably incidental (see the open problem).

## Open problem: right-click crash on the user's PC

- With **both fixes** (portable zip of run 47570406167, artifact digest
  `sha256:f3b2969a…`), the user's PC **still crashed** on right-clicking Tracks,
  also with an **empty clipboard**. So the user's crash is something else, or
  more than the two bugs above.
- With the **debug kit** (run 47682101739) the user could **not** make it crash
  at all. A crash that disappears under a debugger usually means memory
  corruption (the debugger changes heap layout and fills new memory) or timing.
- GitHub's Windows machine never reproduced the user's crash. Differences:
  Windows 10 vs Server 2025, real user data (large files, many waypoints),
  other running programs, display scaling, a real mouse.
- The user decided to move on (installer) and see whether the crash comes back
  with the installed build. **Ask the user** whether it still happens before
  working on it.

Ideas if it comes back (not tried yet):

- **Windows Error Reporting dump**: set
  `HKLM\SOFTWARE\Microsoft\Windows\Windows Error Reporting\LocalDumps\viking.exe`
  (`DumpType`=2, `DumpFolder`) so a crash *without* a debugger leaves a `.dmp`
  file. Read it with the `viking-debug-exe` symbols (e.g. WinDbg on the user's
  PC, or `minidump`-reading tools). Explain privacy first: a full dump contains
  memory, including loaded GPS data.
- **Exit code**: ask the user to start Viking from `cmd` and run
  `echo %ERRORLEVEL%` after the crash: `-1073741819` (0xC0000005) is an access
  violation, `-1073740940` (0xC0000374) heap corruption, `-1073740791`
  (0xC0000409) a fast-fail/abort.
- **Event Viewer**: Windows Logs → Application, "Application Error" for
  `viking.exe` shows the faulting module and offset even without any tool.
- **Dr. Mingw `exchndl.dll`** loaded into the normal `viking.exe` (no debugger)
  to write `viking.RPT` on a crash.
- The debug kit output starts with many `Invalid parameter passed to C runtime
  function.` lines (msvcrt's invalid-parameter handler); not investigated.
- `src/viklayerspanel.c` `layers_button_press_cb()`: the right-click opens the
  menu first, *then* selects the row, which emits selection signals
  (`vik_window_set_selected_tracks`, graphs, statusbar) while the menu is up.

## The changes and files

On top of upstream `master` (`c7a0af6a`):

| Commit / file | What it is |
|---|---|
| `38fd0f93` | **999 fix**, `src/viktrwlayer.c`. Default waypoint names continue after "999" with "1000". Any all-digit name of 3–9 characters counts; names over 3 digits must not start with "0"; buffers 4 → 16 bytes. Behaviour change: "01a" no longer counts as 1. |
| `f4338dfa` | **1.10 symbol look**: reverts upstream `20dbc6bf` ("SF Bugs#171: Fix loading large waypoint symbols") in `src/garminsymbols.c`. 71 symbols have both an 18 px and a 30 px image; 1.10 stretched the small one, 1.11 uses the large one. This revert is for the fork only: it undoes the maintainer's fix. |
| `019139a` | **Viking clipboard fix**, `src/clipboard.c` (see above). |
| `.github/workflows/build-windows-portable.yml` | Job 1 "Cross-compile on openSUSE" (container `opensuse/tumbleweed`): GTK rebuild, Viking build, portable folder, installer, debug files. Job 2 "Start it on Windows" (`windows-latest`): smoke test, installer test, debug kit. Runs on pushes to `windows-build` and `windows-build-clipboard-fix` (not `.md`-only pushes), or by hand. About 15–20 minutes. |
| `windows/portable/make-portable.py` | Gathers `viking.exe` and everything it needs into the portable folder. |
| `windows/portable/smoke-test.ps1` | The Windows test (see below). |
| `windows/portable/debug-kit.ps1` | Builds and checks the debug kit. |
| `windows/portable/gtk3-win32-clipboard-queue.patch` | The two-line GTK fix. |
| `windows/portable/undo-clipboard-fix.patch` | Reverses the Viking clipboard fix, to build `viking-nofix.exe` for comparison. If `src/clipboard.c` changes, regenerate it or the build fails. |
| `windows/portable/CHANGES-custom.txt` | List of differences, for the user; goes into the installer. |
| `windows/portable/README-portable.txt` | README inside the portable zip. |
| `windows/portable/test-999.vik` | One layer, "Test 999", one waypoint "999" (symbol "bell"). |
| `windows/portable/test-tracks.vik` | Layer "Test tracks": waypoint "999" + track "T1". Rows in the layers panel: Top Layer, Test tracks, **Tracks** (y = 208 in a 1000×720 window at 0,0), … |
| `windows/installer/viking-installer.nsi` | The **official** installer script, **unchanged**. |

Commits on `windows-build` are authored as
`elivian <15046363+elivian@users.noreply.github.com>` with Claude as committer.
The commits of the clipboard work (from `019139a` on) are authored and committed
as `Claude <noreply@anthropic.com>`.

## How the build works, and why each workaround exists

It uses the **official method**: cross-compile on openSUSE with openSUSE's MinGW
packages (repository `windows:mingw:win64`, see `mingw64-viking.spec.in` and
`windows/installer-mingw.sh`). Configure goes through openSUSE's rpm macro
`%{_mingw64_configure}`, with the official options. Only `src/` and `po/` are
built.

Order of the build job: install tools → fix library mix-ups → **rebuild GTK**
→ build Viking (also `viking-debug.exe` and `viking-nofix.exe`) → GTK/GLib debug
symbols → portable folder → **installer**.

Workarounds, each explained in the workflow as well:

- **zypper retries.** Tumbleweed's mirrors are sometimes briefly out of step
  (404s, or `appdata-icons.tar.gz` "not found on medium"). The `zyp` wrapper
  retries and switches the main repository to another mirror between tries. It
  also removes the appdata plugin and disables the `repo-non-oss` and
  `repo-openh264` repositories. `--force-resolution` lets zypper replace the
  container's busybox tools (e.g. `busybox-gawk`). The "Preloading … 404" lines
  in the logs are normal.
- **Runtime DLL packages.** The `-devel` packages only *recommend* the packages
  that hold the DLLs. `make-portable.py --install-cmd` installs a missing DLL by
  the capability `mingw64(<name>.dll)`, which openSUSE's packages advertise.
- **libjpeg.** Two packages are called `mingw64-libjpeg8`. zypper prefers 8.0.4,
  which lacks the `jpeg12_*` functions libtiff 4.7 needs. The libjpeg-turbo build
  (8.0.2, from libjpeg-turbo 3.2.1) has them. The workflow pins
  `'mingw64-libjpeg8<8.0.3'` with `--oldpackage`. Upstream mentions this as
  openSUSE bug 1255828 in `installer-mingw.sh`.
- **libintl.** openSUSE's `mingw64-libintl8` 1.0 (gettext 1.0) no longer exports
  `DllMain`, but its GTK 3, GDK and cairo-gobject DLLs still import it. Without a
  fix, Windows stops the program with `0xC0000139` (entry point not found). The
  workflow takes `libintl-8.dll` from the official installer
  `viking-win64-1.11.0.0.exe` (SourceForge; sha256
  `af255a8fb4f13f547dd249d84575600109dc3fa8a88b385ad1db39181b928285`) via
  `--extra-dlls`. The same download also provides `viking.pdf` (user manual) for
  the installer.
- **GTK rebuild** (step "Rebuild GTK 3 with the clipboard queue fix", about 4
  minutes): `zypper source-install mingw64-gtk3`, then a `patch -p1 --fuzz=0`
  line is inserted after `%setup` in the spec, `Release` gets `.vikfix`, and
  `rpmbuild -bb --nocheck` builds it; the RPMs are installed with
  `rpm -Uvh --force --nodeps`. Two fixes were needed: `HOME=/root` and
  `WINEPREFIX` (meson's sanity check runs Wine, which refuses `/github/home`
  owned by another user), and relaxed GCC 14+ errors plus `-std=gnu17` via
  `--define "_mingw64_cflags …"` (GTK 3.24.34 is from 2022). The original
  `libgdk-3-0.dll` is kept in `debug/orig-gtk/` for the before/after test.
  Check in the log: `patching file gdk/win32/gdkselection-win32.c` and
  `…3.24.34-3.223.vikfix…rpm`.
- **Debug symbols**: `mingw64-gtk3-debug` comes from the rebuild,
  `mingw64-glib2-debug` from the repository. The `.dll.debug` files work with
  gdb and Dr. Mingw when they lie next to the DLLs.
- **No geotagging** (`--disable-geotag`). Viking 1.11 needs the pkg-config module
  `gexiv2-0.16`; openSUSE's repository has `mingw64-libgexiv2-devel` 0.14.2. How
  the official build got 0.16 is not known.
- **HTTPS checks on.** The official build sets `-DCURL_NO_SSL_VERIFYPEER`; this one
  does not. openSUSE's libcurl has Schannel and OpenSSL, and tile downloads were
  shown to work with checks on. Also `-O2`, which the official build lacks.
- **Icons.** Adwaita from Tumbleweed plus **AdwaitaLegacy**, which holds the
  full-colour icons GTK 3 toolbars use. GdkPixbuf's loaders are built in, and
  there is no SVG loader (as in the official build). The resulting GTK warning
  about `check-symbolic.svg` is harmless: GTK falls back to a PNG.
- **Installer** (step "Make the installer"): `makensis` 3.08 from
  `mingw32-cross-nsis` in openSUSE's `windows:mingw:win32` repository (the main
  repositories have no NSIS). The portable folder (minus `test-files/`) plus
  `README` → `README.txt`, `CHANGES-custom.txt`, `viking_icon.ico` and
  `viking.pdf` go into `installer-bin/`; the unchanged official script runs with
  `-DBINARIES=…` and `SetCompressor lzma`. The warning "`lib` -> no files found"
  is expected (GTK 3 has no `lib/`). Output renamed to
  `viking-win64-<version>-custom.exe`. The installer is a 32-bit program, so its
  registry keys are under `HKLM\SOFTWARE\WOW6432Node\…` (same as the official).

`make-portable.py` follows import tables with `pefile`, copies exactly the DLLs
needed, and then runs the **symbol check**: every function a bundled file
imports from another bundled DLL must be exported by it. This check found the
libjpeg and libintl problems before Windows did, and Windows confirmed both. The
folder layout is flat like the official installer's: `viking.exe` and DLLs, plus
`data/`, `share/` (schemas, icons, translations), `magic.mgc` and `test-files/`.

An earlier build route (Zig and conda-forge, Dec 2026) existed only because the
claude.ai workspace could not reach openSUSE. GitHub can, so it was replaced by
the official method.

## The Windows job

`smoke-test.ps1`:

1. `viking.exe --version` must exit with 0.
2. First start with a fresh settings folder (`-c`): press Enter ("Yes" to the
   internet-features question), wait 30 s, and count map tiles in
   `%VIKING_MAPS%`.
3. Open `WaypointSymbols.vik` (from `test/`), take a screenshot.
4. Open `test-999.vik`, click "Top Layer", press Down, `Ctrl+Shift+W` (Create
   Waypoint tool), click the map, and screenshot the dialog.
5. **Folder menu test**, under MSYS2's gdb (installed by the job), three times:
   `viking-origgtk` (fixed Viking with the *original* `libgdk-3-0.dll`, in a copy
   of the folder), `viking-nofix` (unfixed Viking, patched GTK) and
   `viking-debug` (both fixes). Each: open `test-tracks.vik`, select Tracks, put
   text on the clipboard (`Set-Clipboard`), right-click Tracks 3× with the mouse
   + Shift+F10 once, then Ctrl+C on the layer and the same again. Logs timings
   (`[ 16.6s] … exited=…`) and gdb's `bt full`. **Expected:** `viking-origgtk`
   crashes (shows the GTK bug is still reproduced, so the test is meaningful);
   only a crash of `viking-debug` fails the job.

Then "Install, start and uninstall with the installer" (silent `/S`, checks
`C:\Program Files\Viking\viking.exe --version`, registry, silent uninstall with
`_?=`), and "Make and check the debug kit" (`debug-kit.ps1`: builds the kit,
then runs `RUN-DEBUG.bat` with the original GTK DLL and checks that
`crash-report.txt` contains `g_object_unref`).

Points to know:

- After step 2, `%HOME%\.viking` is created, so Viking does not treat later
  starts as a first run. Viking apparently creates its settings folder only on
  a normal exit (the question came back when the test killed it), so the test
  makes the folder itself.
- Files are opened **without options** because of the upstream bug described below.
- Screenshots go to the artifact `windows-screenshots` and are also printed into
  the job log as base64 JPEG between `===BEGIN name.jpg===` and `===END===`.
- gdb output is filtered: the library list (`info sharedlibrary`) is dropped,
  the first 150 lines are kept. Starting a `.bat` with `cmd /c "a.bat" "arg"`
  breaks on quoting; start the `.bat` directly with `Start-Process`.
- Dr. Mingw release assets include `win64-arm`; the kit picks the x64 one
  (`-win64.7z`).

## Working on this from a Claude session

- **Network.** Claude's workspace reaches Ubuntu's package servers and
  `raw.githubusercontent.com`, but not `download.opensuse.org`,
  `gitlab.gnome.org`, Docker Hub or MSYS2. So openSUSE steps can only be tried
  on GitHub. GTK source for comparison:
  `https://raw.githubusercontent.com/GNOME/gtk/<tag-or-branch>/<path>`.
- **Local compile check of one file**: `apt-get install libgtk-3-dev`, then
  `gcc -fsyntax-only -Wall -DHAVE_CONFIG_H -I<dir with a stub config.h> -Isrc $(pkg-config --cflags gtk+-3.0) src/<file>.c`.
- **GitHub API.** Works for repository endpoints: runs, jobs, job logs,
  artifacts *lists* (name, size, `digest`) and cancelling. It does **not** work
  for `/users/...`, for other repositories (e.g. GNOME/gtk), and **not for
  downloading artifacts**: they redirect to `*.blob.core.windows.net`, which is
  blocked. Read results from job logs instead:
  ```sh
  BR=windows-build-clipboard-fix
  RUN=$(gh api "repos/elivian/viking/actions/runs?branch=$BR&per_page=5" \
        --jq '[.workflow_runs[] | select(.name=="Windows portable build")][0].id')
  J=$(gh api repos/elivian/viking/actions/runs/$RUN/jobs --jq '.jobs[] | select(.name=="Start it on Windows") | .id')
  gh api repos/elivian/viking/actions/jobs/$J/logs > win.log
  python3 - <<'EOF'
  import re, base64
  cur = None; buf = []
  for line in open('win.log', encoding='utf-8', errors='replace'):
      t = re.sub(r'^\S+Z ', '', line.rstrip('\n')).strip()
      m = re.match(r'===BEGIN (.+)===$', t)
      if m: cur, buf = m.group(1), []; continue
      if t == '===END===' and cur:
          open(cur, 'wb').write(base64.b64decode(''.join(buf))); cur = None; continue
      if cur: buf.append(t)
  EOF
  ```
  Useful greps on `win.log`: `=== Folder menu`, `exited=`, `SIGSEGV`, `^#[0-9]`,
  `Installer`, `Debug kit check`, `##[error]`.
- **Which zip did the user test?** The user can give the digest shown on the
  run page; match it with
  `gh api repos/elivian/viking/actions/runs/<id>/artifacts --jq '.artifacts[]|"\(.name) \(.digest)"'`.
- **Pushing** to the fork works, including workflow files.
- **Busy queue.** Each push also starts upstream's own CI: "CI Primary Build and
  Tests" (1 job) and "CI Build Variants" (15 jobs). They fill GitHub's queue, so
  cancel them with `gh api -X POST repos/elivian/viking/actions/runs/<id>/cancel`.
  One run of the Windows workflow takes about 15–20 minutes (GTK rebuild).
- **Waiting for a run**: a background `until` loop polling
  `gh api repos/elivian/viking/actions/runs/<id> --jq .status` every 30 s.
- **Local Linux compile check.** Install the apt packages listed in
  `.github/workflows/build.yml`, then run `NOCONFIGURE=1 ./autogen.sh`,
  `xvfb-run ./configure --disable-geotag --disable-mapnik --disable-geoclue`,
  `make` and `xvfb-run make check`. `check_remote.sh` fails if the `ss` tool is
  missing; that is unrelated to this branch.
- **Python.** Don't run `py_compile` inside the repository: it leaves
  `__pycache__` folders behind.

## Viking bugs found (candidates for upstream)

- **Clipboard** (`src/clipboard.c`, `a_clipboard_type()`): use after free, see
  above. A clean upstream commit is `e805064` on `claude/vigilant-goldberg-g328k4`.
- **GTK 3.24.34** in openSUSE's Windows repository: the clipboard queue bug is
  fixed in later GTK 3.24; openSUSE's `mingw64-gtk3` could be updated (not
  Viking's code).
- **Options plus files on Windows.** `src/main.c` parses options with
  `gtk_init_with_args()` (which updates `argc`), then replaces `argv` with
  `g_win32_get_command_line()`, which still contains the options. So
  `viking.exe -c dir file.vik` tries to open "-c" ("The file you requested could
  not be opened."). Without options it works.
- **X11 check in `src/logging.c`.** `myXErrorHandler` is defined under
  `#if HAVE_LIBX11`, but called under `#if HAVE_X11_XLIB_H`. Compiling fails when
  the X11 headers exist without the library.
- **OpenStreetMap login.** `src/osm-traces.c` only has OAuth 1.0a and passwords.
  OpenStreetMap has required OAuth 2.0 since 1 July 2024.
- **For a pull request with the 999 fix:** mention the "01a" behaviour change.

## Background: the Viking project

- Written in C with GTK 3, licence GPL-2.0-or-later. The latest release is 1.11
  (11 Jan 2026); the one before was 1.10 (27 Nov 2021).
- Rob Norris writes almost all changes. Outside pull requests are merged in
  batches, sometimes months later.
- `HACKING` asks for small, self-contained commits, as few compiler warnings as
  possible, and a clean cppcheck run.
- Upstream CI only builds and tests on Ubuntu, so Windows-only breakage goes
  unnoticed until someone builds for Windows.
- The official Windows installer is made with NSIS
  (`windows/installer/viking-installer.nsi`). It first uninstalls any existing
  Viking (registry key `viking`). This fork's installer uses the same script on
  purpose, so it replaces the official Viking.
- **Where Viking keeps its files on Windows** (not touched by installing or
  uninstalling):
  - Settings: `%USERPROFILE%\.viking` (or `%HOME%\.viking` if `HOME` is set)
    if that folder exists, otherwise `%LOCALAPPDATA%\viking` (`src/dir.c`).
  - Map tiles: `C:\VIKING-MAPS` if it exists and is writable, otherwise
    `%USERPROFILE%\VIKING-MAPS` if it exists, otherwise a `viking` folder in the
    user's cache folder. The `VIKING_MAPS` environment variable overrides all of
    these (`src/vikmapslayer.c`).
