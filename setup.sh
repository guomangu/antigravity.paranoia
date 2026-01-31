#!/bin/bash
set -e

BASE_DIR=$(cd "$(dirname "$0")" && pwd)
BIN_DIR="$BASE_DIR/bin"
DATA_DIR="$BASE_DIR/data"
IMG_FILE="$BASE_DIR/antigravity.sif"

echo "🔧 Configuration Antigravity (Auto-Open + Fix Crash + Auto-Retry)..."

if ! command -v apptainer &> /dev/null; then
    echo "❌ Erreur : Apptainer n'est pas installé."
    exit 1
fi

mkdir -p "$BIN_DIR"
mkdir -p "$DATA_DIR/home" "$DATA_DIR/config" "$DATA_DIR/projects"
chmod 700 "$DATA_DIR/config"

# ---------------------------------------------------------
# SHIM (Identique)
# ---------------------------------------------------------
cat > "$BIN_DIR/browser-shim.sh" << 'FIN_DU_SHIM'
#!/bin/bash
URL="$1"
LOG="$HOME/projects/browser_shim.log"

if command -v gio >/dev/null 2>&1; then
    if gio open "$URL" >> "$LOG" 2>&1; then exit 0; fi
fi

if command -v zenity >/dev/null 2>&1; then
    export LD_LIBRARY_PATH=""
    export LIBGL_ALWAYS_SOFTWARE=1
    zenity --entry --title="Connexion Requise" --text="Copiez ce lien :" --entry-text="$URL" --width=500 2>> "$LOG"
    exit 0
fi

echo "$URL" > "$HOME/projects/LIEN_URGENT.txt"
FIN_DU_SHIM

chmod +x "$BIN_DIR/browser-shim.sh"

# ---------------------------------------------------------
# LANCEUR (run.sh) - AVEC BOUCLE DE RELANCE (4x)
# ---------------------------------------------------------
cat > "$BASE_DIR/run.sh" << 'FIN_DU_RUN'
#!/bin/bash
BASE_DIR=$(cd "$(dirname "$0")" && pwd)
IMAGE="$BASE_DIR/antigravity.sif"
USER_ID=$(id -u)
RUNTIME_DIR="/run/user/$USER_ID"
SHM_DIR="/tmp/antigravity_shm_$USER_ID"

# Gestion X11
xhost +local: > /dev/null 2>&1

# Configuration
MAX_RETRIES=4
WORK_DIR="/home/$(whoami)/projects"

# --- BOUCLE DE RELANCE ---
for ((i=1; i<=MAX_RETRIES+1; i++)); do
    
    # Nettoyage avant chaque lancement
    mkdir -p "$SHM_DIR"
    chmod 1777 "$SHM_DIR"
    rm -f "$BASE_DIR/data/config/Singleton"*
    
    echo "---------------------------------------------------"
    if [ $i -eq 1 ]; then
        echo "🚀 Lancement d'Antigravity..."
    else
        echo "🔄 Redémarrage automatique (Tentative $i/$((MAX_RETRIES+1)))..."
    fi
    echo "---------------------------------------------------"

    apptainer exec --nv --contain --cleanenv \
        --env DISPLAY="$DISPLAY" \
        --env XDG_RUNTIME_DIR="$RUNTIME_DIR" \
        --env DBUS_SESSION_BUS_ADDRESS="$DBUS_SESSION_BUS_ADDRESS" \
        --env LIBGL_ALWAYS_SOFTWARE=1 \
        --env GTK_USE_PORTAL=0 \
        --home "$BASE_DIR/data/home:/home/$(whoami)" \
        --bind /tmp/.X11-unix \
        --bind "$SHM_DIR":/dev/shm \
        --bind /run/dbus/system_bus_socket:/run/dbus/system_bus_socket \
        --bind /etc/machine-id \
        --bind "$RUNTIME_DIR":"$RUNTIME_DIR" \
        --bind "$BASE_DIR/data/config":"/home/$(whoami)/.config/Antigravity" \
        --bind "$BASE_DIR/data/projects":"$WORK_DIR" \
        --bind "$BASE_DIR/bin/browser-shim.sh":/usr/bin/xdg-open \
        --bind /usr/share/icons:/usr/share/icons:ro \
        --bind /usr/share/fonts:/usr/share/fonts:ro \
        "$IMAGE" \
        /usr/bin/antigravity \
        --wait \
        --no-sandbox \
        --disable-gpu \
        --in-process-gpu \
        --disable-gpu-sandbox \
        "$@" "$WORK_DIR"

    EXIT_CODE=$?
    
    # Nettoyage mémoire partagée
    rm -rf "$SHM_DIR"

    # Si le code de sortie est 0, c'est que l'utilisateur a fermé l'appli volontairement.
    # On arrête la boucle.
    if [ $EXIT_CODE -eq 0 ]; then
        echo "✅ Fermeture normale de l'application."
        break
    fi

    # Si on arrive à la dernière tentative, on abandonne
    if [ $i -ge $((MAX_RETRIES+1)) ]; then
        echo "❌ Échec critique : L'application a crashé $i fois de suite."
        exit $EXIT_CODE
    fi

    echo "⚠️  Crash détecté (Code sortie: $EXIT_CODE). Pause de 2s avant relance..."
    sleep 2
done
FIN_DU_RUN

chmod +x "$BASE_DIR/run.sh"

echo "✅ Setup terminé."
echo "👉 Le lanceur inclut maintenant une sécurité anti-crash (4 relances)."
