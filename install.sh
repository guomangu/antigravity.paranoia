#!/bin/bash
set -e

# --- 1. DÉTECTION ROBUSTE DE L'UTILISATEUR ---
if [ -n "$SUDO_USER" ]; then
    REAL_USER="$SUDO_USER"
elif [ -n "$PKEXEC_UID" ]; then
    REAL_USER=$(id -nu "$PKEXEC_UID")
else
    # Fallback : propriétaire du dossier actuel ou du terminal
    REAL_USER=$(stat -c '%U' $(tty) 2>/dev/null || stat -c '%U' .)
fi

# Définition des chemins absolus (CRUCIAL pour éviter les erreurs "Fichier non trouvé")
BASE_DIR=$(cd "$(dirname "$0")" && pwd)
SETUP_SCRIPT="$BASE_DIR/setup.sh"
RUN_SCRIPT="$BASE_DIR/run.sh"

# Vérification root
if [ "$EUID" -ne 0 ]; then 
  echo "❌ Erreur : Lancez ce script avec sudo."
  exit 1
fi

echo "🔧 Installation pour l'utilisateur : $REAL_USER"
echo "📂 Dossier d'installation : $BASE_DIR"

# --- 2. INSTALLATION DES DÉPENDANCES (Apptainer) ---
if ! command -v apptainer &> /dev/null; then
    echo "📦 Installation d'Apptainer..."
    apt update && apt install -y apptainer
else
    echo "✅ Apptainer est déjà installé."
fi

# --- 3. CONSTRUCTION DE L'IMAGE ---
# On ne reconstruit que si nécessaire ou forcé
if [ ! -f "$BASE_DIR/antigravity.sif" ]; then
    echo "🏗️  Construction de l'image (patience)..."
    apptainer build "$BASE_DIR/antigravity.sif" "$BASE_DIR/antigravity.def"
fi

# --- 4. CORRECTION DES PERMISSIONS ET SETUP ---
echo "🔑 Correction des permissions..."
chown -R "$REAL_USER:$REAL_USER" "$BASE_DIR"
chmod +x "$SETUP_SCRIPT"

echo "⚙️  Génération du lanceur (run.sh)..."
# UTILISATION DE 'sudo -u' au lieu de 'su -' pour garder le contrôle du dossier
# On force l'exécution dans BASE_DIR pour que run.sh soit créé au bon endroit
if sudo -u "$REAL_USER" bash -c "cd '$BASE_DIR' && ./setup.sh"; then
    echo "✅ Setup exécuté avec succès."
else
    echo "❌ Erreur lors de l'exécution de setup.sh. Vérifiez les logs."
    exit 1
fi

# Vérification que run.sh a bien été créé
if [ ! -f "$RUN_SCRIPT" ]; then
    echo "❌ ERREUR CRITIQUE : $RUN_SCRIPT n'a pas été créé par setup.sh !"
    exit 1
fi
chmod +x "$RUN_SCRIPT"

# --- 5. CRÉATION DU FICHIER .DESKTOP ---
echo "🖥️  Installation du raccourci système..."

# Emplacement standard système (visible par tous les utilisateurs)
DESKTOP_FILE="/usr/share/applications/antigravity.desktop"

cat > "$DESKTOP_FILE" <<EOF
[Desktop Entry]
Version=1.0
Type=Application
Name=Antigravity
Comment=Navigateur Sécurisé
Exec=$RUN_SCRIPT
Icon=web-browser
Terminal=false
Categories=Network;WebBrowser;
StartupWMClass=antigravity
EOF

chmod 644 "$DESKTOP_FILE"

# Mise à jour immédiate des menus (pour que l'icône apparaisse sans reboot)
if command -v update-desktop-database &> /dev/null; then
    update-desktop-database /usr/share/applications
fi

# Optionnel : Copie sur le Bureau de l'utilisateur si le dossier existe
USER_DESKTOP="/home/$REAL_USER/Desktop"
[ -d "/home/$REAL_USER/Bureau" ] && USER_DESKTOP="/home/$REAL_USER/Bureau"

if [ -d "$USER_DESKTOP" ]; then
    echo "📄 Création d'une copie sur le Bureau..."
    cp "$DESKTOP_FILE" "$USER_DESKTOP/"
    chmod +x "$USER_DESKTOP/antigravity.desktop"
    chown "$REAL_USER:$REAL_USER" "$USER_DESKTOP/antigravity.desktop"
fi

echo "-------------------------------------------------------"
echo "✅ Installation terminée avec succès !"
echo "🚀 Vous pouvez lancer Antigravity depuis votre menu d'applications."
echo "-------------------------------------------------------"
