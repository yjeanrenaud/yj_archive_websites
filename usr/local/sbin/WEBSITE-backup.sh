#!/usr/bin/env bash
set -euo pipefail

# Prevent concurrent maintenance operations
LOCKFILE="/run/lock/website-maintenance.lock"

exec 9>"$LOCKFILE"

if ! flock -w 300 9; then
    echo "ERROR: Another maintenance operation is running." >&2
    exit 1
fi

umask 077

PROJECT="/opt/archived-wordpress"
BACKUP_DIR="/opt/backups"
STAMP=$(date +%Y%m%d-%H%M%S)
ARCHIVE="$BACKUP_DIR/WEBSITE-$STAMP.tar.gz"

mkdir -p "$BACKUP_DIR"
WORK=$(mktemp -d)

trap 'rm -rf "$WORK"' EXIT

cd "$PROJECT"

mkdir -p "$WORK/volumes"
mkdir -p "$WORK/images"

echo "Backing up configuration..."

shopt -s nullglob

FILES=(
    /opt/archived-wordpress
    /usr/local/sbin/WEBSITE-*.sh
    /etc/systemd/system/WEBSITE-*
    /etc/apt/apt.conf.d/99-WEBSITE
    /etc/apt/apt.conf.d/20auto-upgrades
    /etc/systemd/journald.conf.d
    /etc/apt/sources.list.d/docker.*
    /etc/apt/keyrings/docker.*
)

EXISTING=()

for FILE in "${FILES[@]}"; do
    if [[ -e "$FILE" ]]; then
        EXISTING+=("${FILE#/}")
    fi
done

tar -cpf "$WORK/files.tar" -C / "${EXISTING[@]}"

echo "Backing up Docker images..."

IMAGES=(caddy:2-alpine)

for IMAGE in WEBSITE-caddy:rollback WEBSITE-caddy:rejected; do
    if docker image inspect "$IMAGE" >/dev/null 2>&1; then
        IMAGES+=("$IMAGE")
    fi
done

docker image save \
    -o "$WORK/images/caddy.tar" "${IMAGES[@]}"

echo "Backing up Docker volumes..."

for TARGET in /data /config; do
    VOLUME=$(docker inspect WEBSITE-caddy \
        --format '{{range .Mounts}}{{println .Destination .Name}}{{end}}' |
        awk -v target="$TARGET" '$1 == target {print $2}')

    [[ -n "$VOLUME" ]]

    MOUNTPOINT=$(docker volume inspect "$VOLUME" \
        --format '{{.Mountpoint}}')

    tar -cpf "$WORK/volumes/$VOLUME.tar" \
        -C "$MOUNTPOINT" .
done

echo "Saving system information..."

cat /etc/os-release > "$WORK/os-release.txt"
docker version > "$WORK/docker-version.txt"
docker compose version > "$WORK/compose-version.txt"
dpkg-query -W > "$WORK/packages.txt"

echo "Creating final archive..."

tar -czf "$ARCHIVE" -C "$WORK" .

sha256sum "$ARCHIVE" > "$ARCHIVE.sha256"

echo "Backup completed:"
ls -lh "$ARCHIVE"
