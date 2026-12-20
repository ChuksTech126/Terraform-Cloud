#!/bin/bash
set -euo pipefail

retry() {
    local label="$1"
    shift
    local attempt=1
    local delay=5
    local max_attempts=12

    while true; do
        if "$@"; then
            return 0
        fi

        if [ "$attempt" -ge "$max_attempts" ]; then
            printf 'ERROR: %s failed after %s attempts\n' "$label" "$attempt" >&2
            return 1
        fi

        printf 'WARN: %s failed; retry %s/%s in %ss\n' "$label" "$attempt" "$max_attempts" "$delay" >&2
        sleep "$delay"
        if [ "$delay" -lt 60 ]; then
            delay=$((delay * 2))
            if [ "$delay" -gt 60 ]; then
                delay=60
            fi
        fi
        attempt=$((attempt + 1))
    done
}

retry "Amazon Linux package update" dnf upgrade -y
retry "WordPress dependency installation" dnf install -y \
    httpd php php-fpm php-mysqli php-json mariadb105 amazon-efs-utils \
    tar awscli-2 jq python3 util-linux curl-minimal openssl

app_dir="/var/www/html/wordpress"
mkdir -p "$app_dir"

if ! grep -Fq "${efs_id}:/ $app_dir efs " /etc/fstab; then
    printf '%s\n' "${efs_id}:/ $app_dir efs _netdev,nofail,tls,accesspoint=${access_point} 0 0" >>/etc/fstab
fi

mount_efs() {
    timeout 120 mount -t efs -o tls,accesspoint="${access_point}" "${efs_id}":/ "$app_dir"
}

if ! mountpoint -q "$app_dir"; then
    retry "WordPress EFS mount" mount_efs
fi
mountpoint -q "$app_dir" || { echo "ERROR: WordPress EFS is not mounted" >&2; exit 1; }
command -v flock >/dev/null || { echo "ERROR: flock is required for shared initialization locking" >&2; exit 1; }
storage_probe="$(mktemp "$app_dir/.bootstrap-storage-check.XXXXXX")"
printf 'WordPress EFS write check\n' >"$storage_probe"
rm -f "$storage_probe"
printf 'WordPress EFS mount and write access verified\n'

secret_file="$(mktemp)"
archive_file=""
work_dir=""
config_tmp=""
cleanup() {
    rm -f "$secret_file"
    if [ -n "$config_tmp" ]; then
        rm -f "$config_tmp"
    fi
    if [ -n "$archive_file" ]; then
        rm -f "$archive_file"
    fi
    if [ -n "$work_dir" ]; then
        rm -rf "$work_dir"
    fi
}
chmod 600 "$secret_file"
trap cleanup EXIT

fetch_database_secret() {
    aws --region '${aws_region}' --cli-connect-timeout 10 --cli-read-timeout 20 \
        secretsmanager get-secret-value \
        --secret-id '${db_secret_arn}' \
        --query SecretString --output text
}

retry "WordPress database secret retrieval" fetch_database_secret >"$secret_file"
db_secret="$(cat "$secret_file")"
db_username="$(printf '%s' "$db_secret" | jq -er '.username')"
db_password="$(printf '%s' "$db_secret" | jq -er '.password')"
db_name="$(printf '%s' "$db_secret" | jq -er '.database')"
unset db_secret

check_database() {
    MYSQL_PWD="$db_password" mysql --connect-timeout=10 --batch \
        --skip-column-names --execute='SELECT 1' \
        -h "${db_address}" -P "${db_port}" -u "$db_username" "$db_name" >/dev/null
}
retry "WordPress database authentication and query" check_database
printf 'WordPress database authentication and SELECT check passed\n'

exec 9>"$app_dir/.bootstrap.lock"
if ! flock -w 900 9; then
    echo "ERROR: timed out waiting for the shared WordPress EFS initialization lock" >&2
    exit 1
fi
printf 'WordPress shared initialization lock acquired\n'

read_wordpress_version() {
    awk -F"'" '/^\$wp_version[[:space:]]*=/ { print $2; exit }' "$1"
}

if [ -s "$app_dir/wp-load.php" ]; then
    if [ ! -s "$app_dir/wp-includes/version.php" ]; then
        echo "ERROR: WordPress EFS content has no version.php; refusing to guess its release" >&2
        exit 1
    fi
    installed_version="$(read_wordpress_version "$app_dir/wp-includes/version.php")"
    if [ "$installed_version" != '${wordpress_version}' ]; then
        printf 'ERROR: EFS contains WordPress %s, but this launch template pins %s; perform a planned upgrade before replacing instances\n' \
            "$installed_version" '${wordpress_version}' >&2
        exit 1
    fi
else
    existing_content="$(find "$app_dir" -mindepth 1 -maxdepth 1 ! -name '.bootstrap.lock' -print -quit)"
    if [ -n "$existing_content" ]; then
        printf 'ERROR: WordPress EFS is partially initialized at %s; refusing to overwrite persistent files\n' \
            "$existing_content" >&2
        exit 1
    fi

    archive_file="$(mktemp /var/tmp/wordpress.XXXXXX.tar.gz)"
    work_dir="$(mktemp -d /var/tmp/wordpress.XXXXXX)"
    retry "WordPress ${wordpress_version} archive download" curl --fail --silent --show-error --location \
        --retry 3 --retry-all-errors --retry-delay 5 --connect-timeout 10 --max-time 300 \
        "https://downloads.wordpress.org/release/wordpress-${wordpress_version}.tar.gz" \
        --output "$archive_file"
    printf '%s  %s\n' '${wordpress_sha256}' "$archive_file" | sha256sum --check -
    tar -xzf "$archive_file" --no-same-owner --strip-components=1 -C "$work_dir"

    downloaded_version="$(read_wordpress_version "$work_dir/wp-includes/version.php")"
    if [ "$downloaded_version" != '${wordpress_version}' ]; then
        printf 'ERROR: downloaded WordPress version %s does not match configured release %s\n' \
            "$downloaded_version" '${wordpress_version}' >&2
        exit 1
    fi
    cp -a "$work_dir"/. "$app_dir"/
fi

cat >/etc/httpd/conf.d/wordpress-db.conf <<EOF
SetEnv WORDPRESS_DB_PASSWORD $db_password
EOF
chmod 600 /etc/httpd/conf.d/wordpress-db.conf
unset db_password

if [ ! -s "$app_dir/wp-config.php" ]; then
    config_tmp="$(mktemp "$app_dir/.wp-config.php.XXXXXX")"
    cat >"$config_tmp" <<EOF
<?php
define( 'DB_NAME', '$db_name' );
define( 'DB_USER', '$db_username' );
define( 'DB_PASSWORD', getenv('WORDPRESS_DB_PASSWORD') );
define( 'DB_HOST', '${db_address}:${db_port}' );
define( 'WP_HOME', 'https://${wordpress_hostname}' );
define( 'WP_SITEURL', 'https://${wordpress_hostname}' );
define( 'DB_CHARSET', 'utf8mb4' );
define( 'DB_COLLATE', '' );
define( 'AUTH_KEY', '$(openssl rand -hex 32)' );
define( 'SECURE_AUTH_KEY', '$(openssl rand -hex 32)' );
define( 'LOGGED_IN_KEY', '$(openssl rand -hex 32)' );
define( 'NONCE_KEY', '$(openssl rand -hex 32)' );
define( 'AUTH_SALT', '$(openssl rand -hex 32)' );
define( 'SECURE_AUTH_SALT', '$(openssl rand -hex 32)' );
define( 'LOGGED_IN_SALT', '$(openssl rand -hex 32)' );
define( 'NONCE_SALT', '$(openssl rand -hex 32)' );
\$table_prefix = 'wp_';
if ( ! defined( 'ABSPATH' ) ) {
    define( 'ABSPATH', __DIR__ . '/' );
}
require_once ABSPATH . 'wp-settings.php';
EOF
    chmod 600 "$config_tmp"
    mv -f "$config_tmp" "$app_dir/wp-config.php"
    config_tmp=""
fi

WP_DB_NAME="$db_name" WP_DB_USER="$db_username" python3 <<'PY'
import os
import re
from pathlib import Path

config = Path("/var/www/html/wordpress/wp-config.php")
source = config.read_text()
values = {
    "DB_NAME": os.environ["WP_DB_NAME"],
    "DB_USER": os.environ["WP_DB_USER"],
    "DB_PASSWORD": "getenv('WORDPRESS_DB_PASSWORD')",
    "WP_HOME": "https://${wordpress_hostname}",
    "WP_SITEURL": "https://${wordpress_hostname}",
}

for name, value in values.items():
    replacement = f"define( '{name}', {value if name == 'DB_PASSWORD' else repr(value)} );"
    pattern = rf"^\s*define\(\s*'{name}'\s*,.*?\);\s*$"
    source, count = re.subn(pattern, replacement, source, count=1, flags=re.MULTILINE)
    if count == 0 and name in {"WP_HOME", "WP_SITEURL"}:
        db_name_definition = "define( 'DB_NAME',"
        if db_name_definition not in source:
            raise SystemExit(f"Unable to add {name} to WordPress configuration")
        source = source.replace(db_name_definition, replacement + "\n" + db_name_definition, 1)
    elif count != 1:
        raise SystemExit(f"Unable to update {name} in WordPress configuration")

forwarded_proto = """if (isset($_SERVER['HTTP_X_FORWARDED_EXTERNAL_PROTO']) && strtolower($_SERVER['HTTP_X_FORWARDED_EXTERNAL_PROTO']) === 'https') {
    $_SERVER['HTTPS'] = 'on';
    $_SERVER['SERVER_PORT'] = '443';
}"""
if "HTTP_X_FORWARDED_EXTERNAL_PROTO" not in source:
    php_open_tag = "<?php"
    if php_open_tag not in source:
        raise SystemExit("Unable to find the PHP opening tag in WordPress configuration")
    source = source.replace(php_open_tag, php_open_tag + "\n" + forwarded_proto, 1)

temporary = config.with_name(f".{config.name}.tmp-{os.getpid()}")
try:
    temporary.write_text(source)
    temporary.chmod(config.stat().st_mode & 0o777)
    temporary.replace(config)
finally:
    if temporary.exists():
        temporary.unlink()
PY

cat >/etc/httpd/conf.d/wordpress.conf <<'APACHE'
SetEnvIf X-Forwarded-External-Proto "^https$" HTTPS=on
SetEnvIf X-Forwarded-External-Proto "^https$" SERVER_PORT=443
DocumentRoot "/var/www/html/wordpress"
<Directory "/var/www/html/wordpress">
    AllowOverride All
    Require all granted
</Directory>
APACHE

php -l "$app_dir/wp-config.php"
httpd -t
systemctl enable --now php-fpm httpd
retry "WordPress local HTTP readiness" curl --fail --silent --show-error \
    --output /dev/null --max-time 10 http://127.0.0.1/
printf 'WordPress bootstrap completed with release %s\n' '${wordpress_version}'
