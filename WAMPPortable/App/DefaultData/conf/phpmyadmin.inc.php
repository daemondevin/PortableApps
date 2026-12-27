<?php
// WAMP Portable phpMyAdmin settings. App\phpMyAdmin is replaced on update, so
// its config.inc.php only loads this file.
$data = getenv('WAMP_DATA');

$secretFile = $data . '/conf/phpmyadmin.secret';
if (!is_file($secretFile)) {
    file_put_contents($secretFile, bin2hex(random_bytes(16)));
}
$cfg['blowfish_secret'] = trim(file_get_contents($secretFile));

$i = 1;
$cfg['Servers'][$i]['auth_type'] = 'cookie';
$cfg['Servers'][$i]['host'] = '127.0.0.1';
$cfg['Servers'][$i]['port'] = getenv('WAMP_DB_PORT');
// MariaDB starts with an empty root password and only listens on 127.0.0.1.
$cfg['Servers'][$i]['AllowNoPassword'] = true;
$cfg['TempDir'] = $data . '/tmp';
$cfg['VersionCheck'] = false;
