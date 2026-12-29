#!/usr/bin/env bash
set -euo pipefail

# Prevent concurrent maintenance operations
LOCKFILE="/run/lock/WEBSITE-maintenance.lock"

exec 9>"$LOCKFILE"

if ! flock -w 300 9; then
    echo "ERROR: Another maintenance operation is running." >&2
    exit 1
fi

IMAGE="caddy:2-alpine"
CONTAINER="WEBSITE-caddy"
BACKUP="WEBSITE-caddy:rollback"
REJECTED="WEBSITE-caddy:rejected"

check_website() {
    local host code response

    for host in WEBSITE.COM www.WEBSITE.COM; do

        # Check homepage availability
        code=$(curl --silent --show-error \
            --noproxy '*' \
            --connect-timeout 3 \
            --max-time 8 \
            --resolve "${host}:443:127.0.0.1" \
            --output /dev/null \
            --write-out '%{http_code}' \
            "https://${host}/") || return 1

        if [[ "$code" != "200" ]]; then
            echo "Homepage check failed: $host ($code)" >&2
            return 1
        fi

        # Verify static file delivery and content
        response=$(curl --silent --show-error \
            --noproxy '*' \
            --connect-timeout 3 \
            --max-time 8 \
            --resolve "${host}:443:127.0.0.1" \
            --write-out '%{http_code}' \
            "https://${host}/health.txt") || return 1

        if [[ "$response" != $'archive-ok\n200' ]]; then
            echo "Health check failed: $host" >&2
            return 1
        fi

    done

    return 0
}
wait_ready() {
    for ((i=0; i<12; i++)); do
        if check_website; then
            return 0
        fi
        sleep 5
    done
    return 1
}

echo "Checking current website..."

if ! check_website; then
    echo "Current website unavailable. Aborting update."
    exit 1
fi

OLD_IMAGE=$(docker inspect \
    --format '{{.Image}}' "$CONTAINER")

echo "Current image: $OLD_IMAGE"

docker compose pull caddy

NEW_IMAGE=$(docker image inspect \
    --format '{{.Id}}' "$IMAGE")

if [[ "$OLD_IMAGE" == "$NEW_IMAGE" ]]; then
    echo "Already up to date."
    exit 0
fi

BAD_IMAGE=$(docker image inspect \
    --format '{{.Id}}' "$REJECTED" 2>/dev/null || true)

if [[ "$NEW_IMAGE" == "$BAD_IMAGE" ]]; then
    docker image tag "$OLD_IMAGE" "$IMAGE"
    echo "Skipping previously rejected image."
    exit 1
fi

echo "Backing up current image..."
docker image tag "$OLD_IMAGE" "$BACKUP"

echo "Validating new image..."

if ! docker compose run --rm --no-deps -T \
    --pull never caddy \
    caddy validate --config /etc/caddy/Caddyfile; then

    docker image tag "$OLD_IMAGE" "$IMAGE"
    docker image tag "$NEW_IMAGE" "$REJECTED"
    echo "Validation failed. Existing container retained."
    exit 1
fi

echo "Installing update..."

if docker compose up -d --pull never \
    --wait --wait-timeout 60 caddy && wait_ready; then

    echo "Update successful. Both domains operational."
    exit 0
fi

echo "Update failed. Starting rollback..."

if docker image tag "$OLD_IMAGE" "$IMAGE" &&
    docker compose up -d --pull never \
        --force-recreate --wait --wait-timeout 60 caddy &&
    wait_ready; then

    docker image tag "$NEW_IMAGE" "$REJECTED"
    echo "Rollback successful."
else
    echo "CRITICAL: Rollback failed."
fi

exit 1
