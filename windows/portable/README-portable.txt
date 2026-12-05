Viking for Windows - portable build with two changes
=====================================================

This is Viking 1.11 (https://github.com/viking-gps/viking) with two
changes, as a folder that needs no installation.

Changes compared with the official Viking 1.11:

  1. Default waypoint names continue after "999" with "1000", "1001",
     and so on. In the official version the name field stays empty
     after "999".

  2. Large waypoint symbols look as they did in Viking 1.10 (2021):
     the small drawings, stretched. Viking 1.11 uses separate, more
     detailed large drawings.

Start
  Double-click viking.exe. The folder can be anywhere, for example
  on a second drive or a USB stick.

Settings and map tiles
  This build uses the same places as an installed Viking, so both
  share settings and downloaded map tiles:
    settings:  %USERPROFILE%\.viking if that folder exists,
               otherwise %LOCALAPPDATA%\viking
    map tiles: C:\VIKING-MAPS or %USERPROFILE%\VIKING-MAPS if one
               exists, otherwise a viking folder in your cache folder
  To keep settings separate, start it as:  viking.exe -c <folder>

Remove
  Delete this folder. Settings and map tiles stay where they are
  (as with the official uninstaller).

Test files (in test-files)
  test-999.vik         One waypoint named "999". Add a waypoint: the
                       suggested name should be "1000".
  WaypointSymbols.vik  Viking's sample with 121 waypoint symbols.

How it was built
  Cross-compiled on Linux with openSUSE's MinGW packages, the same
  method as the official Windows build, by GitHub Actions in the fork
  https://github.com/elivian/viking (branch windows-build).
  Left out, as in the official build: Mapnik and GeoClue.
  Also left out for now: geotagging photos, because it needs a newer
  library (gexiv2 0.16) than openSUSE's Windows repository has.

Licence
  Viking is free software under the GNU General Public License,
  version 2 or later (COPYING_GPL.txt). The source code of this build
  is in the fork named above.
