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
retry "Tooling dependency installation" dnf install -y \
    amazon-efs-utils git httpd mariadb105 php php-fpm php-json php-mysqli \
    awscli-2 jq tar util-linux

app_dir="/var/www/html/tooling"
tooling_git_ref='${tooling_git_ref}'
mkdir -p "$app_dir"

if ! grep -Fq "${efs_id}:/ $app_dir efs " /etc/fstab; then
    printf '%s\n' "${efs_id}:/ $app_dir efs _netdev,nofail,tls,accesspoint=${access_point} 0 0" >>/etc/fstab
fi

mount_efs() {
    timeout 120 mount -t efs -o tls,accesspoint="${access_point}" "${efs_id}":/ "$app_dir"
}

if ! mountpoint -q "$app_dir"; then
    retry "Tooling EFS mount" mount_efs
fi
mountpoint -q "$app_dir" || { echo "ERROR: Tooling EFS is not mounted" >&2; exit 1; }
command -v flock >/dev/null || { echo "ERROR: flock is required for shared initialization locking" >&2; exit 1; }
storage_probe="$(mktemp "$app_dir/.bootstrap-storage-check.XXXXXX")"
printf 'Tooling EFS write check\n' >"$storage_probe"
rm -f "$storage_probe"
printf 'Tooling EFS mount and write access verified\n'

secret_file="$(mktemp)"
archive_file=""
work_dir=""
cleanup() {
    rm -f "$secret_file"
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

retry "Tooling database secret retrieval" fetch_database_secret >"$secret_file"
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
retry "Tooling database authentication and query" check_database
printf 'Tooling database authentication and SELECT check passed\n'

exec 9>"$app_dir/.bootstrap.lock"
if ! flock -w 900 9; then
    echo "ERROR: timed out waiting for the shared Tooling EFS initialization lock" >&2
    exit 1
fi
printf 'Tooling shared initialization lock acquired\n'

source_ref_file="$app_dir/.tooling-source-ref"
if [ -f "$source_ref_file" ]; then
    installed_ref="$(cat "$source_ref_file")"
    if [ "$installed_ref" != "$tooling_git_ref" ]; then
        printf 'ERROR: Tooling EFS is pinned to %s, but this launch template requires %s; perform a planned code rollout before replacing instances\n' \
            "$installed_ref" "$tooling_git_ref" >&2
        exit 1
    fi
elif [ -d "$app_dir/.git" ]; then
    if ! installed_ref="$(git -C "$app_dir" rev-parse HEAD)"; then
        echo "ERROR: unable to identify the existing Tooling Git revision" >&2
        exit 1
    fi
    if [ "$installed_ref" != "$tooling_git_ref" ]; then
        printf 'ERROR: Tooling EFS is at commit %s, but this launch template pins %s; perform a planned code rollout before replacing instances\n' \
            "$installed_ref" "$tooling_git_ref" >&2
        exit 1
    fi
    printf '%s\n' "$tooling_git_ref" >"$source_ref_file"
elif [ -f "$app_dir/html/functions.php" ]; then
    printf 'Tooling EFS contains an existing application deployment; adopting pinned revision %s\n' "$tooling_git_ref"
    printf '%s\n' "$tooling_git_ref" >"$source_ref_file"
elif [ -z "$(find "$app_dir" -mindepth 1 -maxdepth 1 ! -name '.bootstrap.lock' -print -quit)" ]; then
    work_dir="$(mktemp -d /var/tmp/tooling.XXXXXX)"
    archive_file="$work_dir/source.tar.gz"
    source_dir="$work_dir/source"
    mkdir -p "$source_dir"

    retry "Tooling ${tooling_git_ref} archive download" curl --fail --silent --show-error --location \
        --retry 3 --retry-all-errors --retry-delay 5 --connect-timeout 10 --max-time 300 \
        "https://codeload.github.com/ChuksTech126/tooling/tar.gz/${tooling_git_ref}" \
        --output "$archive_file"
    tar -xzf "$archive_file" --no-same-owner --strip-components=1 -C "$source_dir"
    if [ ! -s "$source_dir/html/functions.php" ]; then
        echo "ERROR: pinned Tooling archive does not contain html/functions.php" >&2
        exit 1
    fi

    cp -a "$source_dir"/. "$app_dir"/
    printf '%s\n' "$tooling_git_ref" >"$source_ref_file"
else
    echo "ERROR: Tooling EFS is non-empty but has no known source revision; refusing to overwrite persistent files" >&2
    exit 1
fi

if [ ! -s "$app_dir/html/functions.php" ]; then
    echo "ERROR: expected Tooling database configuration file is missing" >&2
    exit 1
fi

php <<'PHP'
<?php
$path = '/var/www/html/tooling/html/functions.php';
$source = file_get_contents($path);
$old = "\$db = mysqli_connect('127.0.0.1', 'admin', 'admin', 'tooling');";
$previous = "\$db = mysqli_connect(getenv('TOOLING_DB_HOST'), getenv('TOOLING_DB_USER'), base64_decode(getenv('TOOLING_DB_PASSWORD_B64')), 'tooling');";
$new = "\$db = mysqli_connect(getenv('TOOLING_DB_HOST'), getenv('TOOLING_DB_USER'), getenv('TOOLING_DB_PASSWORD'), 'tooling');";
$sessionStart = "session_start();";
$secureSessionStart = "if (isset(\$_SERVER['HTTP_X_FORWARDED_EXTERNAL_PROTO']) && strtolower(\$_SERVER['HTTP_X_FORWARDED_EXTERNAL_PROTO']) === 'https') {\n    \$_SERVER['HTTPS'] = 'on';\n    \$_SERVER['SERVER_PORT'] = '443';\n    ini_set('session.cookie_secure', '1');\n}\nsession_start();";

if ($source === false) {
    fwrite(STDERR, "Unable to read tooling database configuration\n");
    exit(1);
}

$changed = false;
if (strpos($source, $new) === false) {
    $replace = strpos($source, $previous) !== false ? $previous : $old;
    if (strpos($source, $replace) === false) {
        fwrite(STDERR, "Unexpected tooling database configuration; refusing to deploy defaults\n");
        exit(1);
    }

    $source = str_replace($replace, $new, $source);
    $changed = true;
}

if (strpos($source, $secureSessionStart) === false) {
    $sessionStartPosition = strpos($source, $sessionStart);
    if ($sessionStartPosition === false) {
        fwrite(STDERR, "Unable to find the tooling session initialization\n");
        exit(1);
    }

    $source = substr($source, 0, $sessionStartPosition) .
        $secureSessionStart .
        substr($source, $sessionStartPosition + strlen($sessionStart));
    $changed = true;
}

if ($changed) {
    $temporary = $path . '.tmp.' . getmypid();
    $permissions = fileperms($path) & 0777;
    if (file_put_contents($temporary, $source) === false ||
        !chmod($temporary, $permissions) ||
        !rename($temporary, $path)) {
        @unlink($temporary);
        fwrite(STDERR, "Unable to configure the tooling application\n");
        exit(1);
    }
}
?>
PHP

create_users_table() {
    MYSQL_PWD="$db_password" mysql --connect-timeout=10 \
        -h "${db_address}" -P "${db_port}" -u "$db_username" "$db_name" <<'SQL'
CREATE TABLE IF NOT EXISTS users (
    id INT NOT NULL AUTO_INCREMENT,
    username VARCHAR(255) NOT NULL,
    password VARCHAR(255) NOT NULL,
    email VARCHAR(255) NOT NULL,
    user_type VARCHAR(255) NOT NULL,
    status VARCHAR(10) NOT NULL DEFAULT '0',
    PRIMARY KEY (id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
SQL
}
retry "Tooling users table initialization" create_users_table
printf 'Tooling users table initialization passed\n'

cat >/etc/httpd/conf.d/tooling-db.conf <<EOF
SetEnv TOOLING_DB_HOST "${db_address}"
SetEnv TOOLING_DB_USER "$db_username"
SetEnv TOOLING_DB_PASSWORD $db_password
EOF
chmod 600 /etc/httpd/conf.d/tooling-db.conf
unset db_password

cat >/etc/httpd/conf.d/tooling.conf <<'EOF'
SetEnvIf X-Forwarded-External-Proto "^https$" HTTPS=on
SetEnvIf X-Forwarded-External-Proto "^https$" SERVER_PORT=443
DocumentRoot "/var/www/html/tooling/html"
DirectoryIndex index.php index.html
<Directory "/var/www/html/tooling/html">
    AllowOverride All
    Require all granted
</Directory>
EOF

php -l "$app_dir/html/functions.php"
httpd -t
systemctl enable --now php-fpm httpd
retry "Tooling local HTTP readiness" curl --fail --silent --show-error \
    --output /dev/null --max-time 10 http://127.0.0.1/login.php
printf 'Tooling bootstrap completed at commit %s\n' "$tooling_git_ref"
