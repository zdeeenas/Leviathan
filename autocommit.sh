#!/bin/bash

# --- Paths ---
config_folder=~/printer_data/config
klipper_folder=~/klipper
moonraker_folder=~/moonraker
mainsail_folder=~/mainsail
branch=main
db_file=~/printer_data/database/moonraker-sql.db
lock_file=/tmp/klipper_git_backup.lock

# --- Grab versions ---
grab_version(){
  if [ -d "$klipper_folder" ]; then
    klipper_commit=$(git -C "$klipper_folder" describe --always --tags --long)
    m1="Klipper version: $klipper_commit"
  fi
  if [ -d "$moonraker_folder" ]; then
    moonraker_commit=$(git -C "$moonraker_folder" describe --always --tags --long)
    m2="Moonraker version: $moonraker_commit"
  fi
  if [ -d "$mainsail_folder" ]; then
    mainsail_ver=$(head -n 1 "$mainsail_folder/.version")
    m3="Mainsail version: $mainsail_ver"
  fi
}

# --- Git backup (serialized with flock so BACKUP_CFG & BACKUP_SPOOLMAN never race) ---
(
  flock -w 25 9 || { echo "ERROR: Another git backup is already running (lock timeout)."; exit 1; }

  cd "$config_folder" || exit 1
  git pull origin "$branch" --no-rebase

  # --- Copy SQLite DB ---
  if [ -f "$db_file" ]; then
    echo "sqlite based history database found! Copying..."
    cp "$db_file" "$config_folder/"
  fi

  git add .

  need_push=0
  if ! git diff --cached --quiet; then
    current_date=$(date '+%Y-%m-%d %H:%M:%S')
    grab_version
    git commit -m "Autocommit from $current_date" -m "$m1" -m "$m2" -m "$m3"
    need_push=1
  else
    echo "No changes to commit."
  fi

  # --- Cleanup ---
  if [ -f "$config_folder/moonraker-sql.db" ]; then
    rm "$config_folder/moonraker-sql.db"
  fi

  ahead=$(git rev-list --count "origin/$branch..HEAD" 2>/dev/null || echo 0)
  if [ "$need_push" -eq 1 ] || [ "$ahead" -gt 0 ]; then
    git push origin "$branch"
  fi
) 9>"$lock_file"
git_rc=$?

# --- Push to Synology (background so BACKUP_CFG never times out) ---
if [ -x /home/pi/backup_to_synology.sh ]; then
  echo "Starting Synology backup in background..."
  nice -n 19 ionice -c 3 /home/pi/backup_to_synology.sh >> /home/pi/printer_data/logs/synology_backup.log 2>&1 &
fi

echo "Backup finished."
exit "$git_rc"
