# WAMP Portable

Apache, MariaDB, PHP and phpMyAdmin in one portable package, built with
[PortableApps Compiler](https://github.com/daemondevin/pac-man).

## Building
1. Open `PortableAppsCompiler.exe` and compile the `WAMPPortable` folder.
2. `App\WAMP\WampControl.exe` is already built. To rebuild it after a change,
   run `makensis WampControl.nsi` in this folder.

## First run
The package ships without the servers. The first launch offers to download
them, which needs an Internet connection.

## Self update
With `UpdateCheck=true`, every launch looks for newer versions and asks before
installing them. A download is only used when it matches the publisher's
SHA-256. The old version is kept until the new one is in place.

| Component  | Source |
|------------|--------|
| Apache     | apachelounge.com |
| PHP        | downloads.php.net, thread safe x64, branch set by `PHPBranch` |
| MariaDB    | downloads.mariadb.org REST API, series set by `MariaDBSeries` |
| phpMyAdmin | phpmyadmin.net |

Before a MariaDB update the databases are copied to `Data\mysql-backup`
(one copy, replaced by the next update).

## Settings
See the comments in `WAMPPortable.ini`. The server configuration files are in
`Data\conf`, sites go in `Data\www`, logs are in `Data\logs`.

## Security
Both servers listen on 127.0.0.1 only. MariaDB starts with an empty root
password; set one in phpMyAdmin if other people use the computer.

## Requirements
Windows 10 or later, 64-bit, with the Visual C++ 2015-2022 x64 runtime.
