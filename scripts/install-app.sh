#!/bin/bash
# Compila o Notchestra em Release e instala em /Applications (ou ~/Applications se não der).
# Depois disso o app abre pelo Spotlight, pelo Launchpad e pode ficar fixo no Dock.
# Uso: scripts/install-app.sh [Release|Debug]   (padrão Release)
set -euo pipefail
cd "$(dirname "$0")/.."

configuration="${1:-Release}"
scripts/build-app.sh "$configuration"
built="App/build/Build/Products/$configuration/Notchestra.app"

dest_dir="/Applications"
if [ ! -w "$dest_dir" ]; then
    dest_dir="$HOME/Applications"
    mkdir -p "$dest_dir"
fi
dest="$dest_dir/Notchestra.app"

# Fecha a versão aberta para o macOS não continuar usando o app antigo.
osascript -e 'tell application id "dev.notchestra.Notchestra" to quit' >/dev/null 2>&1 || true
sleep 1
pkill -x Notchestra >/dev/null 2>&1 || true

rm -rf "$dest"
ditto "$built" "$dest"
# Atualiza o ícone no Finder e no Dock.
touch "$dest"

echo "Instalado em $dest"
open "$dest"
