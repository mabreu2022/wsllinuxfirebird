#!/usr/bin/env bash
set -euo pipefail

export DEBIAN_FRONTEND=noninteractive
APT_OPTS=(-y -o DPkg::Lock::Timeout=180 -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold")

DEB_DIR="${1:-/mnt/d/WSL/Installers/Lazarus-5.0RC1}"
LINUX_USER="${2:-}"
PROJECT_WSL_DIR="${3:-}"

if [[ -z "$LINUX_USER" ]]; then
    LINUX_USER="$(awk -F: '$3 >= 1000 && $3 < 60000 {print $1; exit}' /etc/passwd)"
fi
USER_HOME="$(getent passwd "$LINUX_USER" | cut -d: -f6)"

FPC_LAZ_DEB="$(ls "${DEB_DIR}"/fpc-laz_*_amd64.deb 2>/dev/null | head -n 1 || true)"
FPC_SRC_DEB="$(ls "${DEB_DIR}"/fpc-src_*_amd64.deb 2>/dev/null | head -n 1 || true)"
LAZARUS_DEB="$(ls "${DEB_DIR}"/lazarus-project_*_amd64.deb 2>/dev/null | head -n 1 || true)"

if [[ -z "$FPC_LAZ_DEB" || -z "$FPC_SRC_DEB" || -z "$LAZARUS_DEB" ]]; then
    echo "ERRO: Pacotes .deb do Lazarus/FPC nao encontrados em: $DEB_DIR"
    exit 1
fi

echo "=========================================================="
echo " Instalando Free Pascal 3.2.2 + Lazarus 5.0RC1 no Ubuntu"
echo "=========================================================="

apt-get update -o DPkg::Lock::Timeout=180

echo "[1/5] Instalando compiladores base (build-essential, gdb, libssl-dev) e fpc-laz..."
apt-get install "${APT_OPTS[@]}" \
    build-essential \
    binutils \
    gdb \
    libssl-dev \
    "$FPC_LAZ_DEB"

echo "[2/5] Instalando codigo-fonte do Free Pascal (fpc-src)..."
apt-get install "${APT_OPTS[@]}" "$FPC_SRC_DEB"

echo "[3/5] Instalando Lazarus 5.0RC1 IDE e dependencias GTK3/X11..."
apt-get install "${APT_OPTS[@]}" "$LAZARUS_DEB"

apt-mark hold fpc-laz fpc-src lazarus-project || true

echo "[4/5] Instalando wrapper /usr/local/bin/lazarus-wslg (suporte a IDE recompilado com IBX/OPM)..."
cat >/usr/local/bin/lazarus-wslg <<'EOF'
#!/usr/bin/env bash
export GDK_BACKEND=x11
export NO_AT_BRIDGE=1
cd "$HOME" || true

startlazarus "$@" &
sleep 3

UID_CUR="$(id -u)"
while pgrep -u "$UID_CUR" -x lazarus >/dev/null 2>&1 || pgrep -u "$UID_CUR" -x startlazarus >/dev/null 2>&1; do
    sleep 2
done
EOF
chmod 755 /usr/local/bin/lazarus-wslg

echo "[5/5] Criando atalho do Lazarus 5.0RC1 na Area de Trabalho do XFCE..."
DESKTOP_FILE="$(ls /usr/share/applications/*lazarus*.desktop 2>/dev/null | head -n 1 || true)"
if [[ -n "$DESKTOP_FILE" && -f "$DESKTOP_FILE" && -n "$USER_HOME" ]]; then
    mkdir -p "${USER_HOME}/Área de Trabalho" "${USER_HOME}/Desktop"
    for ddir in "${USER_HOME}/Área de Trabalho" "${USER_HOME}/Desktop"; do
        cp -f "$DESKTOP_FILE" "${ddir}/Lazarus.desktop"
        chmod +x "${ddir}/Lazarus.desktop"
    done
    chown -R "${LINUX_USER}:${LINUX_USER}" "${USER_HOME}/Área de Trabalho" "${USER_HOME}/Desktop"
fi

echo "--- Verificacao de versoes ---"
fpc -iV
lazbuild --version
echo "=========================================================="
echo " Lazarus 5.0RC1 instalado com sucesso!"
echo "=========================================================="
