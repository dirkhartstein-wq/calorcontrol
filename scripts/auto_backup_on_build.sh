#!/bin/bash
# ==============================================================================
# CalorControl - Automatische Quellcode-Sicherung bei jedem Build
# ==============================================================================

set -e

# Projekt-Wurzelverzeichnis ermitteln
if [ -n "$SRCROOT" ]; then
    PROJECT_DIR="$SRCROOT"
else
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
fi

cd "$PROJECT_DIR"

BACKUP_DIR="$PROJECT_DIR/SourceBackups"
mkdir -p "$BACKUP_DIR"

INFO_PLIST="$PROJECT_DIR/CalorControl/Info.plist"

# Version und Build-Nummer aus Info.plist auslesen
if [ -f "$INFO_PLIST" ]; then
    VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$INFO_PLIST" 2>/dev/null || echo "1.1.8")
    BUILD=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$INFO_PLIST" 2>/dev/null || echo "0")
else
    VERSION="1.1.8"
    BUILD="0"
fi

TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
HUMAN_DATE=$(date +"%Y-%m-%d %H:%M:%S")

# Prüfsumme über alle Quellcode-Dateien ermitteln (Change-Detection)
CURRENT_HASH=$(find CalorControl CalorControl.xcodeproj scripts \
    -type f \
    ! -name ".DS_Store" \
    ! -name "*.xcuserstate" \
    ! -name "*.xcuserdatad" \
    ! -path "*/xcuserdata/*" \
    ! -path "*/build/*" \
    ! -path "*/DerivedData/*" \
    -exec stat -f "%m %N" {} + 2>/dev/null | sort | shasum -a 256 | awk '{print $1}')

HASH_FILE="$BACKUP_DIR/.last_backup_hash"
FORCE_BACKUP=0

if [ "$1" == "--force" ]; then
    FORCE_BACKUP=1
fi

if [ -f "$HASH_FILE" ] && [ "$FORCE_BACKUP" -eq 0 ]; then
    LAST_HASH=$(cat "$HASH_FILE")
    if [ "$CURRENT_HASH" == "$LAST_HASH" ]; then
        echo "[AutoBackup] Keine Quellcode-Aenderungen seit dem letzten Backup (v$VERSION Build $BUILD). Ueberspringe Duplikat."
        exit 0
    fi
fi

# Dateiname des neuen Backups
ARCHIVE_NAME="CalorControl_v${VERSION}_b${BUILD}_${TIMESTAMP}.tar.gz"
ARCHIVE_PATH="$BACKUP_DIR/$ARCHIVE_NAME"

echo "[AutoBackup] Erstelle Quellcode-Sicherung: $ARCHIVE_NAME..."

# Komprimiertes Archiv erstellen (exklusive temporaerer Dateien)
tar -czf "$ARCHIVE_PATH" \
    --exclude="*/build/*" \
    --exclude="*/DerivedData/*" \
    --exclude="*/.DS_Store" \
    --exclude="*/xcuserdata" \
    --exclude="*.xcuserstate" \
    --exclude="SourceBackups" \
    --exclude=".git" \
    CalorControl \
    CalorControl.xcodeproj \
    scripts \
    docs \
    README.md \
    index.html \
    .gitignore 2>/dev/null || true

# Groesse ermitteln
FILE_SIZE=$(du -h "$ARCHIVE_PATH" | awk '{print $1}')

# Git Commit-Hash ermitteln (falls Git verfuegbar)
GIT_COMMIT="no-git"
if command -v git >/dev/null 2>&1 && [ -d "$PROJECT_DIR/.git" ]; then
    GIT_COMMIT=$(git rev-parse --short HEAD 2>/dev/null || echo "uncommitted")
fi

# Hash aktualisieren
echo "$CURRENT_HASH" > "$HASH_FILE"

# Logeintrag schreiben
LOG_FILE="$BACKUP_DIR/backup_history.log"
echo "[$HUMAN_DATE] v$VERSION (Build $BUILD) | Archiv: $ARCHIVE_NAME | Groesse: $FILE_SIZE | Git: $GIT_COMMIT" >> "$LOG_FILE"

# JSON Manifest aktualisieren (fuer programmatischen Zugriff / Wiederherstellung)
MANIFEST_FILE="$BACKUP_DIR/manifest.json"
TEMP_ENTRY=$(cat << JSON
{
  "timestamp": "$TIMESTAMP",
  "date": "$HUMAN_DATE",
  "version": "$VERSION",
  "build": "$BUILD",
  "archive": "$ARCHIVE_NAME",
  "size": "$FILE_SIZE",
  "gitCommit": "$GIT_COMMIT"
}
JSON
)

if [ ! -f "$MANIFEST_FILE" ]; then
    echo "[$TEMP_ENTRY]" > "$MANIFEST_FILE"
else
    # Neuen Eintrag am Anfang oder Ende der JSON-Liste anfuegen
    python3 -c "
import json
try:
    with open('$MANIFEST_FILE', 'r') as f:
        data = json.load(f)
except Exception:
    data = []
data.append(json.loads('''$TEMP_ENTRY'''))
with open('$MANIFEST_FILE', 'w') as f:
    json.dump(data, f, indent=2)
" 2>/dev/null || true
fi

echo "[AutoBackup] Erfolgreich gesichert: $ARCHIVE_PATH ($FILE_SIZE)"
