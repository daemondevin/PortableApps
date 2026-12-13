# CodeLite Portable

A portable launcher for [CodeLite](https://codelite.org), the open source C, C++, Rust, Python, PHP and Node.js IDE, built with the [PortableApps Compiler][PACMAN] (PAC-MAN). It keeps CodeLite's settings in the package and keeps CodeLite up to date from codelite.org.

 [PACMAN]: https://github.com/daemondevin/pac-man

## License

CodeLite is distributed under the GNU General Public License version 2, with an exception for plugins (see `App\CodeLite\LICENSE`). Its source code is at [github.com/eranif/codelite](https://github.com/eranif/codelite). The package includes CodeLite 18.5.0 from the official Windows installer, with the installer's uninstaller left out, and can be shared freely.

## System Requirements

* 64-bit Windows 10 or later.
* A compiler of your own if you build code (MinGW-w64, MSYS2, LLVM or Visual C++). CodeLite finds the ones on the computer; the package doesn't include one.
* [PortableApps.com Platform](https://portableapps.com/download) (optional).

## Data

CodeLite's `--datadir` option moves everything it keeps to one folder. The launcher sets it to `Data\CodeLite`:

| In `Data\CodeLite` | Contents |
| --- | --- |
| `config` | Settings (`codelite.xml`), compilers, build settings, key bindings, themes, the recent workspaces list |
| `config` (other) | Per-workspace state and the code completion databases CodeLite builds |
| `logs` | CodeLite's logs |

Your workspaces and projects live wherever you create them. A `Projects` folder next to `App` and `Data` keeps them with the package.

Paths CodeLite stored in `codelite.xml` (recent workspaces and so on) follow the package when it moves to another folder or drive letter. Compiler paths and other computer specific settings don't; CodeLite's *Settings › Build Settings › Compilers* can scan again.

CodeLite might still create an empty `%APPDATA%\CodeLite` or `%LOCALAPPDATA%\CodeLite`. The launcher removes them again afterward, unless they were there before.

CodeLite's own update notice ("A new version of CodeLite found") can still appear; it only points to the website. The launcher does the updating.

## Updates

1. Before CodeLite starts, at most every `UpdateInterval` days (7 by default), the launcher reads `https://codelite.org/packages.json`, the file CodeLite's own update check uses. Only the stable Windows release counts.
2. If that version is newer than the CodeLite in the package, it asks whether to update now (`UpdateCheck=ask`), or just does it (`UpdateCheck=auto`). Say no and CodeLite starts as it is; you're asked again at the next check.
3. It downloads the official installer from `downloads.codelite.org` (about 70 MB) and checks it against the checksum that page lists for the Windows 64 installer. With no checksum to check against, it asks before using the download (`AllowUnverified=true` in `CodeLitePortable.ini` takes that question away). A download that doesn't match is never used.
4. The installer is an Inno Setup installer. It's run silently into a staging folder under `App`, with no start menu entries and no optional tasks, and the uninstall entry it adds for that folder is removed again, so nothing is installed on the computer. Windows may ask for permission to run it.
5. The launcher checks that `codelite.exe` is the version on offer, then swaps the new CodeLite into `App\CodeLite`. The old folder is kept until the new one is in place, and the swap is journaled: if the launcher is stopped halfway, the next launch puts the old CodeLite back.

If anything fails, it says why and starts the CodeLite you have. Everything CodeLite writes is in `Data`, so an update never touches it.

A package without `App\CodeLite\bin\codelite.exe` offers to download CodeLite the same way on its first launch.

If the downloads page's layout changes so the checksum can't be found, or its link stops serving the installer, set `InstallerURL` (and `InstallerSHA256`) in `CodeLitePortable.ini` to the file you want, or copy a new CodeLite into `App\CodeLite` yourself. After a session the launcher writes the version of `codelite.exe` to `appinfo.ini`, so the PortableApps.com Platform shows it.

## Configuration

`CodeLitePortable.ini`, next to the launcher:

| Key | Meaning |
| --- | --- |
| `AdditionalParameters` | Extra command line for CodeLite |
| `UpdateCheck` | `ask` (default), `auto` or `off` |
| `UpdateInterval` | Days between checks (default 7) |
| `InstallerURL`, `InstallerSHA256` | Use this installer, with this checksum, for updates |
| `AllowUnverified` | `true` to update without a checksum, without asking |
