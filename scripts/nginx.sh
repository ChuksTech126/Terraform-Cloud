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
retry "Nginx dependency installation" dnf install -y nginx

cat >/etc/nginx/conf.d/reverse-proxy.conf <<'NGINX'
server {
    listen 80 default_server;
    server_name _;

    location = /healthz {
        access_log off;
        default_type text/plain;
        return 200 'ok';
    }

    location /wordpress/ {
        proxy_pass http://${wordpress_upstream}/;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $http_x_forwarded_proto;
        proxy_set_header X-Forwarded-External-Proto $http_x_forwarded_proto;
    }

    location = /wordpress {
        return 301 /wordpress/;
    }

    location /tooling/ {
        proxy_pass http://${tooling_upstream}/;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $http_x_forwarded_proto;
        proxy_set_header X-Forwarded-External-Proto $http_x_forwarded_proto;
    }

    location = /tooling {
        return 301 /tooling/;
    }

    location / {
        proxy_pass http://${wordpress_upstream};
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $http_x_forwarded_proto;
        proxy_set_header X-Forwarded-External-Proto $http_x_forwarded_proto;
    }
}

server {
    listen 80;
    server_name ${wordpress_hostname};

    location / {
        proxy_pass http://${wordpress_upstream};
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $http_x_forwarded_proto;
        proxy_set_header X-Forwarded-External-Proto $http_x_forwarded_proto;
    }
}

server {
    listen 80;
    server_name ${tooling_hostname};

    location / {
        proxy_pass http://${tooling_upstream};
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $http_x_forwarded_proto;
        proxy_set_header X-Forwarded-External-Proto $http_x_forwarded_proto;
    }
}
NGINX

nginx -t
systemctl enable --now nginx
retry "Nginx local health check" curl --fail --silent --show-error \
    --output /dev/null --max-time 10 http://127.0.0.1/healthz
printf 'Nginx bootstrap completed\n'