#!/bin/bash
set -e

# === Configuration ===
DB_PATH="/home/pi/spoolman/data/spoolman.db"

# ukládáme do stejného repo jako config
REPO_DIR="/home/pi/printer_data/config"
TARGET_DB="$REPO_DIR/spoolman-backup/spoolman.db"
LOCK_FILE="/tmp/klipper_git_backup.lock"

echo "=== BACKUP START ==="
echo "Time: $(date)"

# vytvoř složku pokud neexistuje
mkdir -p "$REPO_DIR/spoolman-backup"

# kontrola jestli DB existuje
if [ ! -f "$DB_PATH" ]; then
    echo "ERROR: Spoolman DB not found!"
    exit 1
fi

(
    flock -w 25 9 || { echo "ERROR: Another git backup is already running (lock timeout)."; exit 1; }

    # kopie DB
    cp -f "$DB_PATH" "$TARGET_DB"

    cd "$REPO_DIR"

    # aktualizuj vzdálené refy (bez zásahu do rozpracovaného pracovního stromu)
    /usr/bin/git fetch origin main

    # git add jen soubor
    /usr/bin/git add spoolman-backup/spoolman.db

    need_push=0
    if ! /usr/bin/git diff --cached --quiet; then
        /usr/bin/git commit -m "Auto backup Spoolman DB $(date '+%Y-%m-%d %H:%M:%S')"
        need_push=1
    else
        echo "No changes to commit."
    fi

    ahead=$(/usr/bin/git rev-list --count origin/main..HEAD 2>/dev/null || echo 0)
    if [ "$need_push" -eq 1 ] || [ "$ahead" -gt 0 ]; then
        /usr/bin/git push origin main
        if [ "$need_push" -eq 1 ]; then
            echo "Backup committed and pushed."
        else
            echo "Pending local commits pushed."
        fi
    fi
) 9>"$LOCK_FILE"

echo "=== BACKUP END ==="
