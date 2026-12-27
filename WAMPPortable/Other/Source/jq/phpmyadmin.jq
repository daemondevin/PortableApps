.version | select(test("^[0-9]+(\\.[0-9]+)+$")) | "https://files.phpmyadmin.net/phpMyAdmin/\(.)/phpMyAdmin-\(.)-all-languages.zip" as $u | "\(.)|\($u)|\($u).sha256"
