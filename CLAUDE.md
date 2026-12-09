# Notes for Claude: the `windows-build` branch of this fork

This fork of [viking-gps/viking](https://github.com/viking-gps/viking) builds
Viking 1.11 for Windows as a **portable folder** (no installer), with two
changes. GitHub Actions builds it and tests it on a Windows machine on every
push to `windows-build`, except pushes that only change `.md` files (it can
also be started by hand: "Run workflow" on the Actions page). The branch starts from upstream master at `c7a0af6a`
(25 Nov 2026).

## Current state

Last successful run: <https://github.com/elivian/viking/actions/runs/47560736249>.
Result: a zip of 24 MB (61 MB unzipped, `viking.exe` + 55 DLLs), offered as
the run's artifact `Viking-1.11-portable-win64`.

Shown on GitHub's Windows machine (Windows Server 2025), with screenshots:

- `viking.exe --version` works, so every DLL loads.
- With one waypoint named "999" in a layer, the new-waypoint dialog suggests "1000".
- Large waypoint symbols have the 1.10 look (small images, stretched).
- After answering "Yes" to the first-run question, OpenStreetMap tiles download
  over HTTPS with certificate checks on.
- Toolbar icons and checkboxes display correctly.

Not shown yet: a run on Windows 10, which is what the user has. Geotagging is
not in this build (see below).

## Branch `windows-build-clipboard-fix` (Dec 2026)

Test branch on top of `windows-build`, for crashes on right-clicking the Tracks /
Waypoints folder and "random" crashes. Two causes found:

1. **GTK bug (the main cause).** openSUSE's `mingw64-gtk3` is 3.24.34. In
   `queue_open_clipboard()` (`gdk/win32/gdkselection-win32.c`) a new queue entry
   is not zeroed and `g_set_object()` then releases a garbage pointer. It runs
   whenever Viking asks for clipboard contents (right-click on a folder menu,
   which checks whether Paste is possible) or another program asks Viking.
   It only crashes with something on the clipboard; the user confirmed that
   emptying the clipboard stops the crash. Later GTK 3.24 has the fix
   (`g_slice_new0` + `g_object_ref`). The workflow rebuilds openSUSE's GTK
   source package with `windows/portable/gtk3-win32-clipboard-queue.patch`
   (about 4 minutes; needs `HOME=/root` for Wine and relaxed GCC 14+ errors).
2. **Viking bug.** `a_clipboard_type()` (`src/clipboard.c`) passed a freed
   value to the asynchronous `gtk_clipboard_request_targets()`. Now synchronous.

Test (`smoke-test.ps1` step 5): `test-tracks.vik`, text on the clipboard, mouse
right-click on Tracks 3x + Shift+F10, then Ctrl+C on the layer and again, under
gdb. Run 47570406167: original GTK crashed on the first right-click
(`g_object_unref(0xbaadf00dbaadf00d)`); patched GTK, with or without the Viking
fix, did not crash. The build also uploads `viking-debug-exe` (unstripped exes,
GTK/GLib `.debug` files, the original `libgdk-3-0.dll`) for these tests.

**Still open:** the user's PC still crashed on right-clicking Tracks with both
fixes and an empty clipboard, but **never under the debug kit** (Dr. Mingw's
`catchsegv`, artifact `Viking-debug-kit`, started by `RUN-DEBUG.bat`). A crash
that disappears under a debugger points to memory corruption or timing; the
cause is not known yet.

**Installer** (Dec 2026): the workflow runs the official, unchanged
`windows/installer/viking-installer.nsi` on the portable folder (plus `README`,
`CHANGES-custom.txt`, `viking_icon.ico`, and `viking.pdf` taken from the official
installer). `makensis` comes from `mingw32-cross-nsis` in openSUSE's
`windows:mingw:win32` repository. It **replaces** an installed official Viking
1.11 (same name, folder, registry keys; the user chose this). The Windows job
installs it silently, runs the installed `viking.exe --version` and uninstalls
it. NSIS installers are 32-bit, so registry keys are under `WOW6432Node`.
Artifact: `Viking-installer` (`viking-win64-1.11.0.0-custom.exe`, about 21 MB).
Run 48317946403 passed.

## The changes and files

| Commit / file | What it is |
|---|---|
| `38fd0f93` | **999 fix**, `src/viktrwlayer.c`. Default waypoint names continue after "999" with "1000". Any all-digit name of 3–9 characters counts; names over 3 digits must not start with "0"; buffers 4 → 16 bytes. Behaviour change: "01a" no longer counts as 1. |
| `f4338dfa` | **1.10 symbol look**: reverts upstream `20dbc6bf` ("SF Bugs#171: Fix loading large waypoint symbols") in `src/garminsymbols.c`. 71 symbols have both an 18 px and a 30 px image; 1.10 stretched the small one, 1.11 uses the large one. This revert is for the fork only: it undoes the maintainer's fix. |
| `.github/workflows/build-windows-portable.yml` | Job 1 builds in an `opensuse/tumbleweed` container. Job 2 runs the test on `windows-latest`. |
| `windows/portable/make-portable.py` | Gathers `viking.exe` and everything it needs into the folder (see below). |
| `windows/portable/smoke-test.ps1` | The Windows test (see below). |
| `windows/portable/README-portable.txt` | README inside the zip, for the user. |
| `windows/portable/test-999.vik` | One layer, "Test 999", with one waypoint named "999" (symbol "bell", which has both sizes). |

Commits are authored as `elivian <15046363+elivian@users.noreply.github.com>`,
with Claude as committer.

## How the build works, and why each workaround exists

It uses the **official method**: cross-compile on openSUSE with openSUSE's MinGW
packages (repository `windows:mingw:win64`, see `mingw64-viking.spec.in` and
`windows/installer-mingw.sh`). Configure goes through openSUSE's rpm macro
`%{_mingw64_configure}`, with the official options. Only `src/` and `po/` are
built.

Workarounds, each explained in the workflow as well:

- **zypper retries.** Tumbleweed's mirrors are sometimes briefly out of step
  (404s, or `appdata-icons.tar.gz` "not found on medium"). The `zyp` wrapper
  retries and switches the main repository to another mirror between tries. It
  also removes the appdata plugin and disables the `repo-non-oss` and
  `repo-openh264` repositories. `--force-resolution` lets zypper replace the
  container's busybox tools (e.g. `busybox-gawk`).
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
  `--extra-dlls`. This override can go once openSUSE rebuilds GTK: the symbol
  check will then pass without it.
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

`make-portable.py` follows import tables with `pefile`, copies exactly the DLLs
needed, and then runs the **symbol check**: every function a bundled file
imports from another bundled DLL must be exported by it. This check found the
libjpeg and libintl problems before Windows did, and Windows confirmed both. The
folder layout is flat like the official installer's: `viking.exe` and DLLs, plus
`data/`, `share/` (schemas, icons, translations), `magic.mgc` and `test-files/`.

An earlier build route (Zig and conda-forge, Dec 2026) existed only because the
claude.ai workspace could not reach openSUSE. GitHub can, so it was replaced by
the official method.

## The Windows test (`smoke-test.ps1`)

1. `viking.exe --version` must exit with 0.
2. First start with a fresh settings folder (`-c`): press Enter ("Yes" to the
   internet-features question), wait 30 s, and count map tiles in
   `%VIKING_MAPS%`.
3. Open `WaypointSymbols.vik` (from `test/`), take a screenshot.
4. Open `test-999.vik`, click "Top Layer", press Down, `Ctrl+Shift+W` (Create
   Waypoint tool), click the map, and screenshot the dialog.

Points to know:

- After step 2, `%HOME%\.viking` is created, so Viking does not treat later
  starts as a first run. Viking apparently creates its settings folder only on
  a normal exit (the question came back when the test killed it), so the test
  makes the folder itself.
- Files are opened **without options** because of the upstream bug described below.
- Screenshots go to the artifact `windows-screenshots` and are also printed into
  the job log as base64 JPEG between `===BEGIN name.jpg===` and `===END===`.

## Working on this from a Claude session

- **Network.** Claude's workspace reaches Ubuntu's package servers, but not
  `download.opensuse.org`, Docker Hub or MSYS2. So openSUSE steps can only be
  tried on GitHub.
- **GitHub API.** Works for repository endpoints: runs, jobs, job logs and
  cancelling. It does **not** work for `/users/...`, and **not for downloading
  artifacts**: they redirect to `*.blob.core.windows.net`, which is blocked.
  Read results from job logs instead:
  ```sh
  RUN=$(gh api 'repos/elivian/viking/actions/runs?branch=windows-build&per_page=5' \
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
- **Pushing** to the fork works, including workflow files.
- **Busy queue.** Each push also starts upstream's own CI: "CI Primary Build and
  Tests" (1 job) and "CI Build Variants" (15 jobs). They fill GitHub's queue, so
  cancel older Build Variants runs with
  `gh api -X POST repos/elivian/viking/actions/runs/<id>/cancel`. One run of the
  Windows workflow takes about 5 minutes.
- **Local Linux compile check.** Install the apt packages listed in
  `.github/workflows/build.yml`, then run `NOCONFIGURE=1 ./autogen.sh`,
  `xvfb-run ./configure --disable-geotag --disable-mapnik --disable-geoclue`,
  `make` and `xvfb-run make check`. `check_remote.sh` fails if the `ss` tool is
  missing; that is unrelated to this branch.
- **Python.** Don't run `py_compile` inside the repository: it leaves
  `__pycache__` folders behind.

## Viking bugs found (candidates for upstream)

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
  Viking, so a custom installer would need its own name, folder and registry key.
- **Where Viking keeps its files on Windows:**
  - Settings: `%USERPROFILE%\.viking` (or `%HOME%\.viking` if `HOME` is set)
    if that folder exists, otherwise `%LOCALAPPDATA%\viking` (`src/dir.c`).
  - Map tiles: `C:\VIKING-MAPS` if it exists and is writable, otherwise
    `%USERPROFILE%\VIKING-MAPS` if it exists, otherwise a `viking` folder in the
    user's cache folder. The `VIKING_MAPS` environment variable overrides all of
    these (`src/vikmapslayer.c`).
