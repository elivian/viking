#!/usr/bin/env python3
# License: CC0
"""
Gather viking.exe and everything it needs into one portable folder.

The layout follows the official installer (windows/installer-mingw.sh):
everything flat next to viking.exe, plus data/ and share/. GLib then
finds share/ relative to the program, so the folder can live anywhere.

Unlike installer-mingw.sh, DLLs are not listed by hand: the script
follows the import tables of the programs and copies exactly the DLLs
they need, recursively. It then checks that every function a bundled
file imports from another bundled DLL is really exported by it, so a
mismatched DLL is caught here and not on a Windows PC.

Needs: python3 with pefile, glib-compile-schemas, and optionally
gtk-update-icon-cache.
"""
import argparse
import glob
import os
import shutil
import subprocess
import sys

import pefile

# DLLs that come with Windows itself. Anything not found in the MinGW
# folder must be on this list, otherwise the script stops, so that a
# missing library is noticed during the build.
WINDOWS_DLLS = {
    'advapi32', 'avrt', 'bcrypt', 'cfgmgr32', 'comctl32', 'comdlg32',
    'crypt32', 'cryptbase', 'd2d1', 'd3d11', 'd3d9', 'd3dcompiler_47',
    'dbghelp', 'dnsapi', 'dsound', 'dwmapi', 'dwrite', 'dxgi', 'gdi32',
    'gdiplus', 'hid', 'imagehlp', 'imm32', 'iphlpapi', 'kernel32',
    'mpr', 'msimg32', 'msvcrt', 'mswsock', 'ncrypt', 'netapi32',
    'normaliz', 'ntdll', 'ole32', 'oleaut32', 'opengl32', 'powrprof',
    'propsys', 'psapi', 'rpcrt4', 'secur32', 'setupapi', 'shcore',
    'shell32', 'shlwapi', 'ucrtbase', 'urlmon', 'user32', 'userenv',
    'usp10', 'uxtheme', 'version', 'winhttp', 'wininet', 'winmm',
    'winspool', 'wintrust', 'wldap32', 'ws2_32', 'wsock32', 'wtsapi32',
}


def is_windows_dll(name):
    n = name.lower()
    if n.startswith(('api-ms-win-', 'ext-ms-')):
        return True
    base = n.rsplit('.', 1)[0]
    return base in WINDOWS_DLLS


def imports_of(path):
    """Return {dll name: set of imported function names} for one PE file."""
    pe = pefile.PE(path, fast_load=True)
    pe.parse_data_directories(directories=[
        pefile.DIRECTORY_ENTRY['IMAGE_DIRECTORY_ENTRY_IMPORT']])
    result = {}
    for entry in getattr(pe, 'DIRECTORY_ENTRY_IMPORT', []):
        dll = entry.dll.decode()
        names = result.setdefault(dll, set())
        for imp in entry.imports:
            names.add(imp.name.decode() if imp.name else '#%d' % imp.ordinal)
    pe.close()
    return result


def exports_of(path):
    pe = pefile.PE(path, fast_load=True)
    pe.parse_data_directories(directories=[
        pefile.DIRECTORY_ENTRY['IMAGE_DIRECTORY_ENTRY_EXPORT']])
    names = set()
    if hasattr(pe, 'DIRECTORY_ENTRY_EXPORT'):
        for sym in pe.DIRECTORY_ENTRY_EXPORT.symbols:
            if sym.name:
                names.add(sym.name.decode())
            names.add('#%d' % sym.ordinal)
    pe.close()
    return names


EXTRA_DLL_DIR = None  # DLLs here are used instead of those in the MinGW folder


def find_in(folder, name):
    """Case-insensitive lookup, as on Windows."""
    lower = name.lower()
    for d in ([EXTRA_DLL_DIR] if EXTRA_DLL_DIR else []) + [folder]:
        for f in os.listdir(d):
            if f.lower() == lower:
                if d == EXTRA_DLL_DIR:
                    print('note: using %s from %s' % (f, d))
                return os.path.join(d, f)
    return None


INSTALL_CMD = None  # e.g. ['zyp', 'install'], to fetch a missing DLL's package


def install_dll(dll):
    """Ask the package manager for the package that contains this DLL.
    openSUSE's MinGW packages advertise each DLL as mingw64(<name>)."""
    if not INSTALL_CMD:
        return False
    cap = 'mingw64(%s)' % dll.lower()
    print('note: %s missing; installing %s' % (dll, cap))
    return subprocess.run(INSTALL_CMD + [cap]).returncode == 0


def copy_with_dlls(programs, mingw_bin, dest):
    """Copy the programs and every DLL they need (recursively) to dest."""
    todo = list(programs)
    done = set()
    windows_used = set()
    while todo:
        src = todo.pop()
        key = os.path.basename(src).lower()
        if key in done:
            continue
        done.add(key)
        shutil.copy2(src, os.path.join(dest, os.path.basename(src)))
        for dll in imports_of(src):
            found = find_in(mingw_bin, dll)
            if not found and not is_windows_dll(dll) and install_dll(dll):
                found = find_in(mingw_bin, dll)
            if found:
                todo.append(found)
            elif is_windows_dll(dll):
                windows_used.add(dll.lower())
            else:
                sys.exit('ERROR: %s needs %s, which is neither in %s nor a '
                         'known Windows DLL' % (os.path.basename(src), dll, mingw_bin))
    return windows_used


def check_symbols(dest):
    """Every function imported from a bundled DLL must be exported by it."""
    files = [f for f in os.listdir(dest) if f.lower().endswith(('.exe', '.dll'))]
    files += [os.path.relpath(p, dest) for p in
              glob.glob(os.path.join(dest, 'lib', '**', '*.dll'), recursive=True)]
    bundled = {os.path.basename(f).lower(): os.path.join(dest, f) for f in files}
    export_cache = {}
    problems = []
    for f in files:
        for dll, names in imports_of(os.path.join(dest, f)).items():
            target = bundled.get(dll.lower())
            if not target:
                continue
            if target not in export_cache:
                export_cache[target] = exports_of(target)
            missing = sorted(names - export_cache[target])
            if missing:
                problems.append('%s imports from %s, which lacks: %s' % (
                    f, dll, ', '.join(missing[:10]) + (' ...' if len(missing) > 10 else '')))
    return problems


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--mingw', required=True,
                    help='MinGW root, e.g. /usr/x86_64-w64-mingw32/sys-root/mingw')
    ap.add_argument('--source', required=True, help='Viking source folder (already built)')
    ap.add_argument('--icons', default='/usr/share/icons', help='Folder with the Adwaita theme')
    ap.add_argument('--dest', required=True, help='Portable folder to create')
    ap.add_argument('--install-cmd', help='Command to install a missing DLL package, '
                    'e.g. "zypper -n install"; the capability mingw64(<dll>) is appended')
    ap.add_argument('--extra-dlls', help='Folder with DLLs to use instead of the MinGW ones')
    ap.add_argument('--warn-only', action='store_true',
                    help='Report missing functions as a warning instead of an error')
    args = ap.parse_args()
    global INSTALL_CMD, EXTRA_DLL_DIR
    EXTRA_DLL_DIR = args.extra_dlls
    if args.install_cmd:
        INSTALL_CMD = args.install_cmd.split()

    mingw_bin = os.path.join(args.mingw, 'bin')
    src = args.source
    dest = args.dest
    if os.path.exists(dest):
        shutil.rmtree(dest)
    os.makedirs(dest)

    # 1. Programs and DLLs
    programs = [os.path.join(src, 'src', 'viking.exe')]
    for helper in ('gspawn-win64-helper.exe', 'gspawn-win64-helper-console.exe'):
        p = find_in(mingw_bin, helper)
        if p:  # GLib needs these to start other programs, e.g. GPSBabel
            programs.append(p)
        else:
            print('note: %s not found' % helper)
    windows_used = copy_with_dlls(programs, mingw_bin, dest)

    # 2. Image loaders for GdkPixbuf, if this GTK has them as separate files
    loaders = glob.glob(os.path.join(args.mingw, 'lib', 'gdk-pixbuf-2.0', '*', 'loaders'))
    for ldir in loaders:
        rel = os.path.relpath(ldir, args.mingw)
        shutil.copytree(ldir, os.path.join(dest, rel))
        dlls = glob.glob(os.path.join(dest, rel, '*.dll'))
        windows_used |= copy_with_dlls(
            [find_in(mingw_bin, d) for p in dlls for d in imports_of(p)
             if find_in(mingw_bin, d)], mingw_bin, dest)
        cache = os.path.join(os.path.dirname(ldir), 'loaders.cache')
        if os.path.exists(cache):
            shutil.copy2(cache, os.path.join(dest, os.path.dirname(rel), 'loaders.cache'))
        print('note: copied image loaders from %s (%d files)' % (rel, len(dlls)))

    # 3. Viking's own data files and the file-type database
    os.makedirs(os.path.join(dest, 'data'))
    for f in glob.glob(os.path.join(src, 'data', '*.xml')) + [os.path.join(src, 'data', 'latlontz.txt')]:
        shutil.copy2(f, os.path.join(dest, 'data'))
    mgc = os.path.join(args.mingw, 'share', 'misc', 'magic.mgc')
    if os.path.exists(mgc):
        shutil.copy2(mgc, dest)
    else:
        print('note: magic.mgc not found; file-type detection falls back to extensions')

    # 4. Translations: Viking's own, plus GTK's and GLib's for the same languages
    for gmo in glob.glob(os.path.join(src, 'po', '*.gmo')):
        lang = os.path.basename(gmo)[:-4]
        lc = os.path.join(dest, 'share', 'locale', lang, 'LC_MESSAGES')
        os.makedirs(lc, exist_ok=True)
        shutil.copy2(gmo, os.path.join(lc, 'viking.mo'))
        for domain in ('gtk30', 'gtk30-properties', 'glib20'):
            mo = os.path.join(args.mingw, 'share', 'locale', lang, 'LC_MESSAGES', domain + '.mo')
            if os.path.exists(mo):
                shutil.copy2(mo, lc)

    # 5. GSettings schemas (the file chooser crashes without them)
    schemas = os.path.join(dest, 'share', 'glib-2.0', 'schemas')
    os.makedirs(schemas)
    for f in glob.glob(os.path.join(args.mingw, 'share', 'glib-2.0', 'schemas', '*.xml')):
        shutil.copy2(f, schemas)
    subprocess.run(['glib-compile-schemas', schemas], check=True)

    # 6. Icon themes: Adwaita (and AdwaitaLegacy, which holds the full-colour
    #    icons GTK 3 toolbars use), hicolor with Viking's own icon.
    icons = os.path.join(dest, 'share', 'icons')
    os.makedirs(icons)
    for theme in ('Adwaita', 'AdwaitaLegacy'):
        tsrc = os.path.join(args.icons, theme)
        if os.path.isdir(tsrc):
            shutil.copytree(tsrc, os.path.join(icons, theme), symlinks=False,
                            ignore=shutil.ignore_patterns('cursors'))
        else:
            print('note: icon theme %s not found' % theme)
    hicolor = os.path.join(icons, 'hicolor', '48x48', 'apps')
    os.makedirs(hicolor)
    shutil.copy2(os.path.join(src, 'src', 'icons', 'viking.png'), hicolor)
    hicolor_index = os.path.join(args.icons, 'hicolor', 'index.theme')
    if os.path.exists(hicolor_index):
        shutil.copy2(hicolor_index, os.path.join(icons, 'hicolor'))
    if shutil.which('gtk-update-icon-cache'):
        for theme in os.listdir(icons):
            if os.path.exists(os.path.join(icons, theme, 'index.theme')):
                subprocess.run(['gtk-update-icon-cache', '-q', '-f', '-t',
                                os.path.join(icons, theme)], check=True)

    # 7. Licence and notes
    shutil.copy2(os.path.join(src, 'COPYING'), os.path.join(dest, 'COPYING_GPL.txt'))
    shutil.copy2(os.path.join(src, 'AUTHORS'), os.path.join(dest, 'AUTHORS.txt'))
    shutil.copy2(os.path.join(src, 'NEWS'), os.path.join(dest, 'NEWS.txt'))
    readme = os.path.join(src, 'windows', 'portable', 'README-portable.txt')
    shutil.copy2(readme, os.path.join(dest, 'README.txt'))
    tests = os.path.join(dest, 'test-files')
    os.makedirs(tests)
    shutil.copy2(os.path.join(src, 'windows', 'portable', 'test-999.vik'), tests)
    shutil.copy2(os.path.join(src, 'windows', 'portable', 'test-tracks.vik'), tests)
    shutil.copy2(os.path.join(src, 'test', 'WaypointSymbols.vik'), tests)

    # 8. Checks
    problems = check_symbols(dest)
    dlls = sorted(f for f in os.listdir(dest) if f.lower().endswith('.dll'))
    print('Bundled %d DLLs:' % len(dlls))
    for d in dlls:
        print('  %-40s %8.1f KB' % (d, os.path.getsize(os.path.join(dest, d)) / 1024))
    print('Windows DLLs used: ' + ', '.join(sorted(windows_used)))
    total = sum(os.path.getsize(os.path.join(r, f)) for r, _, fs in os.walk(dest) for f in fs)
    print('Total size: %.1f MB' % (total / 1e6))
    if problems:
        print('%s: functions missing between bundled files:' % ('WARNING' if args.warn_only else 'ERROR'))
        for p in problems:
            print('  ' + p)
        if not args.warn_only:
            sys.exit(1)
    else:
        print('Symbol check: every import between bundled files resolves.')


if __name__ == '__main__':
    main()
