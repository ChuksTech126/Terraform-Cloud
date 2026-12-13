#!/bin/bash
set -euo pipefail

if [ "$#" -ne 3 ]; then
    echo "Usage: $0 <rds-master-secret-arn> <wordpress-secret-arn> <tooling-secret-arn>" >&2
    exit 2
fi

command -v aws >/dev/null
command -v jq >/dev/null
command -v mysql >/dev/null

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

secret_file="$(mktemp)"
chmod 600 "$secret_file"
trap 'rm -f "$secret_file"' EXIT

fetch_secret() {
    aws --cli-connect-timeout 10 --cli-read-timeout 20 secretsmanager get-secret-value \
        --secret-id "$secret_arn" --query SecretString --output text
}

secret_arn="$1"
retry "RDS master secret retrieval" fetch_secret >"$secret_file"
admin_secret="$(cat "$secret_file")"
host="$(printf '%s' "$admin_secret" | jq -er '.host')"
port="$(printf '%s' "$admin_secret" | jq -er '.port')"
admin_username="$(printf '%s' "$admin_secret" | jq -er '.username')"
admin_password="$(printf '%s' "$admin_secret" | jq -er '.password')"
unset admin_secret

check_database() {
    MYSQL_PWD="$admin_password" mysql --connect-timeout=10 \
        -h "$host" -P "$port" -u "$admin_username" \
        --batch --skip-column-names --execute='SELECT 1' >/dev/null
}
retry "RDS master database connection" check_database

for secret_arn in "$2" "$3"; do
    retry "application database secret retrieval" fetch_secret >"$secret_file"
    app_secret="$(cat "$secret_file")"
    app_username="$(printf '%s' "$app_secret" | jq -er '.username')"
    app_password="$(printf '%s' "$app_secret" | jq -er '.password')"
    database="$(printf '%s' "$app_secret" | jq -er '.database')"
    unset app_secret

    if [[ ! "$app_username" =~ ^[A-Za-z0-9_]+$ ||
          ! "$database" =~ ^[A-Za-z0-9_]+$ ||
          ! "$app_password" =~ ^[A-Za-z0-9_-]+$ ]]; then
        echo "Application secret contains unsupported SQL characters" >&2
        exit 1
    fi

    sql=$(cat <<SQL
CREATE DATABASE IF NOT EXISTS \`$database\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS '$app_username'@'%' IDENTIFIED BY '$app_password';
ALTER USER '$app_username'@'%' IDENTIFIED BY '$app_password';
GRANT ALL PRIVILEGES ON \`$database\`.* TO '$app_username'@'%';
SQL
)

    apply_sql() {
        printf '%s\n' "$sql" | MYSQL_PWD="$admin_password" mysql --connect-timeout=10 \
            -h "$host" -P "$port" -u "$admin_username"
    }
    retry "database and account provisioning for $database" apply_sql
    unset app_username app_password database sql
done

unset admin_password
