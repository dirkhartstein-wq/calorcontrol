#!/bin/bash
# ==============================================================================
# CalorControl - Quellcode-Wiederherstellung aus automatischen Sicherungen
# ==============================================================================

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BACKUP_DIR="$PROJECT_DIR/SourceBackups"

cd "$PROJECT_DIR"

if [ ! -d "$BACKUP_DIR" ]; then
    echo "Fehler: Kein Backup-Verzeichnis gefunden unter $BACKUP_DIR."
    exit 1
fi

# Alle Backups chronologisch auflisten
BACKUPS=($(ls -t "$BACKUP_DIR"/CalorControl_*.tar.gz 2>/dev/null || true))

if [ ${#BACKUPS[@]} -eq 0 ]; then
    echo "Keine Sicherungen im Ordner $BACKUP_DIR gefunden."
    exit 1
fi

echo "=================================================================="
echo " CalorControl - Quellcode-Sicherungen"
echo "=================================================================="
echo ""
echo "Verfuegbare Sicherungen:"
echo ""

INDEX=1
for B in "${BACKUPS[@]}"; do
    FILENAME=$(basename "$B")
    SIZE=$(du -h "$B" | awk '{print $1}')
    # Extrahiere Datum/Zeit aus Dateiname: CalorControl_vX.X.X_bXX_YYYYMMDD_HHMMSS.tar.gz
    echo "  [$INDEX] $FILENAME ($SIZE)"
    INDEX=$((INDEX + 1))
done

echo ""

# Auswertung der Benutzereingabe
CHOSEN_ARCHIVE=""
if [ -n "$1" ]; then
    if [ -f "$1" ]; then
        CHOSEN_ARCHIVE="$1"
    elif [ -f "$BACKUP_DIR/$1" ]; then
        CHOSEN_ARCHIVE="$BACKUP_DIR/$1"
    elif [[ "$1" =~ ^[0-9]+$ ]] && [ "$1" -ge 1 ] && [ "$1" -le ${#BACKUPS[@]} ]; then
        IDX=$(($1 - 1))
        CHOSEN_ARCHIVE="${BACKUPS[$IDX]}"
    fi
fi

if [ -z "$CHOSEN_ARCHIVE" ]; then
    read -p "Welche Sicherung moechtest du wiederherstellen? [1-${#BACKUPS[@]}]: " SELECTION
    if [[ "$SELECTION" =~ ^[0-9]+$ ]] && [ "$SELECTION" -ge 1 ] && [ "$SELECTION" -le ${#BACKUPS[@]} ]; then
        IDX=$(($SELECTION - 1))
        CHOSEN_ARCHIVE="${BACKUPS[$IDX]}"
    else
        echo "Ungueltige Auswahl. Abbruch."
        exit 1
    fi
fi

echo ""
echo "Gewaehlte Sicherung: $(basename "$CHOSEN_ARCHIVE")"
echo ""

# Sicherheits-Snapshot des aktuellen Zustands vor dem Ueberschreiben erstellen!
SAFETY_TIME=$(date +"%Y%m%d_%H%M%S")
SAFETY_ARCHIVE="$BACKUP_DIR/safety_pre_restore_${SAFETY_TIME}.tar.gz"

echo "Erstelle zusaetzliche Sicherheitskopie des aktuellen Stands:"
echo " -> $(basename "$SAFETY_ARCHIVE")"

tar -czf "$SAFETY_ARCHIVE" \
    --exclude="*/build/*" \
    --exclude="*/DerivedData/*" \
    --exclude="*/.DS_Store" \
    --exclude="SourceBackups" \
    --exclude=".git" \
    CalorControl \
    CalorControl.xcodeproj \
    scripts 2>/dev/null || true

# Wiederherstellung durchfuehren
echo ""
echo "Stelle Quellcode wieder her..."
tar -xzf "$CHOSEN_ARCHIVE" -C "$PROJECT_DIR"

echo ""
echo "=================================================================="
echo " [OK] Quellcode erfolgreich wiederhergestellt aus:"
echo "      $(basename "$CHOSEN_ARCHIVE")"
echo "=================================================================="
echo "Ein Sicherheits-Snapshot des vorherigen Stands liegt bereit unter:"
echo "$(basename "$SAFETY_ARCHIVE")"
echo ""
