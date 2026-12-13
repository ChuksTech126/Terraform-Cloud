#!/bin/bash
set -euo pipefail

retry() {
    local label="$1"
    shift
    local attempt=1
    local delay=5
    local max_attempts=24

    while true; do
        if "$@"; then
            return 0
        fi
        if [ "$attempt" -ge "$max_attempts" ]; then
            echo "ERROR: $label failed after $attempt attempts" >&2
            return 1
        fi
        sleep "$delay"
        attempt=$((attempt + 1))
    done
}

dnf upgrade -y
retry "Bastion database tool installation" dnf install -y git ansible-core mariadb105 awscli-2 jq

fetch_secret() {
    aws --region '${aws_region}' --cli-connect-timeout 10 --cli-read-timeout 20 \
        secretsmanager get-secret-value --secret-id "$1" --query SecretString --output text
}

retry "RDS master secret retrieval" fetch_secret '${master_user_secret_arn}' >/tmp/rds-master.json
admin_username="$(jq -er '.username' /tmp/rds-master.json)"
admin_password="$(jq -er '.password' /tmp/rds-master.json)"
host='${db_address}'
port='${db_port}'

for secret_arn in '${wordpress_db_secret_arn}' '${tooling_db_secret_arn}'; do
    retry "Application database secret retrieval" fetch_secret "$secret_arn" >/tmp/app-db.json
    app_username="$(jq -er '.username' /tmp/app-db.json)"
    app_password="$(jq -er '.password' /tmp/app-db.json)"
    database="$(jq -er '.database' /tmp/app-db.json)"

    cat >/tmp/provision.sql <<SQL
CREATE DATABASE IF NOT EXISTS \`$database\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS '$app_username'@'%' IDENTIFIED BY '$app_password';
ALTER USER '$app_username'@'%' IDENTIFIED BY '$app_password';
GRANT ALL PRIVILEGES ON \`$database\`.* TO '$app_username'@'%';
SQL

    retry "Database and account provisioning for $database" env MYSQL_PWD="$admin_password" \
        mysql --connect-timeout=10 -h "$host" -P "$port" -u "$admin_username" </tmp/provision.sql
done

rm -f /tmp/rds-master.json /tmp/app-db.json