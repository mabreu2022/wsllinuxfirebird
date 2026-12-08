#!/usr/bin/env bash
set -euo pipefail

export DEBIAN_FRONTEND=noninteractive
APT_OPTS=(-y -o DPkg::Lock::Timeout=180 -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold")

TARBALL="${1:-/mnt/d/WSL/Installers/Firebird-5.0/Firebird-5.0.4.1812-0-linux-x64.tar.gz}"
LINUX_USER="${2:-}"
if [[ -z "$LINUX_USER" ]]; then
    LINUX_USER="$(awk -F: '$3 >= 1000 && $3 < 60000 {print $1; exit}' /etc/passwd)"
fi

if [[ ! -f "$TARBALL" ]]; then
    echo "ERRO: Arquivo do Firebird nao encontrado em: $TARBALL"
    exit 1
fi

echo "=========================================================="
echo " Instalando Firebird 5.0 (64-bit) no Ubuntu 26.04.1 LTS"
echo "=========================================================="

echo "[1/5] Instalando bibliotecas de execucao (libtommath1, libtomcrypt1, libncurses6)..."
apt-get update -o DPkg::Lock::Timeout=180
apt-get install "${APT_OPTS[@]}" libtommath1 libtomcrypt1 libncurses6 libtinfo6 file

MULTIARCH_LIB="/usr/lib/x86_64-linux-gnu"
[[ ! -e "${MULTIARCH_LIB}/libtommath.so.0" && -e "${MULTIARCH_LIB}/libtommath.so.1" ]] && ln -sf libtommath.so.1 "${MULTIARCH_LIB}/libtommath.so.0"
[[ ! -e "${MULTIARCH_LIB}/libncurses.so.5" && -e "${MULTIARCH_LIB}/libncurses.so.6" ]] && ln -sf libncurses.so.6 "${MULTIARCH_LIB}/libncurses.so.5"
[[ ! -e "${MULTIARCH_LIB}/libtinfo.so.5"   && -e "${MULTIARCH_LIB}/libtinfo.so.6"   ]] && ln -sf libtinfo.so.6   "${MULTIARCH_LIB}/libtinfo.so.5"
ldconfig

echo "[2/5] Extraindo e executando instalador oficial do Firebird 5.0..."
if [[ ! -x /opt/firebird/bin/firebird ]]; then
    WORK_PARENT="/tmp/fb5_extract_$$"
    mkdir -p "$WORK_PARENT"
    tar -xzf "$TARBALL" -C "$WORK_PARENT"
    EXTRACTED_DIR="$(find "$WORK_PARENT" -maxdepth 1 -mindepth 1 -type d | head -n 1)"
    cd "$EXTRACTED_DIR"
    export ISC_PASSWORD="masterkey"
    ./install.sh -silent
    cd /
    rm -rf "$WORK_PARENT"
fi

echo "[3/5] Garantindo servico systemd e senha padrao SYSDBA = masterkey..."
systemctl daemon-reload || true
UNITS="$(systemctl list-unit-files --no-pager --no-legend 'firebird*' 2>/dev/null || true)"
if echo "$UNITS" | grep -q "^firebird\.service"; then
    FB_UNIT="firebird.service"
elif echo "$UNITS" | grep -q "^firebird-superserver\.service"; then
    FB_UNIT="firebird-superserver.service"
else
    FB_UNIT="$(echo "$UNITS" | awk '{print $1; exit}')"
fi

if [[ -n "${FB_UNIT:-}" ]]; then
    systemctl enable --now "$FB_UNIT"
fi

if [[ -f /opt/firebird/SYSDBA.password ]]; then
    # shellcheck disable=SC1091
    source /opt/firebird/SYSDBA.password || true
    if [[ -n "${ISC_PASSWD:-}" && "${ISC_PASSWD}" != "masterkey" ]]; then
        echo "Ajustando senha do SYSDBA para 'masterkey'..."
        echo "ALTER USER SYSDBA PASSWORD 'masterkey'; COMMIT; QUIT;" | /opt/firebird/bin/isql -q -user SYSDBA -password "${ISC_PASSWD}" localhost:employee || true
    fi
fi

echo "[4/5] Registrando libfbclient.so (64-bit) para IBX / SQLdb / Zeos no Lazarus..."
echo "/opt/firebird/lib" >/etc/ld.so.conf.d/firebird.conf
ln -sfn /opt/firebird/lib/libfbclient.so   "${MULTIARCH_LIB}/libfbclient.so"
ln -sfn /opt/firebird/lib/libfbclient.so.2 "${MULTIARCH_LIB}/libfbclient.so.2"
ln -sfn /opt/firebird/lib/libfbclient.so   /usr/lib/libfbclient.so
ln -sfn /opt/firebird/lib/libfbclient.so.2 /usr/lib/libfbclient.so.2
ln -sfn /opt/firebird/include/ibase.h      /usr/include/ibase.h || true
ln -sfn /opt/firebird/bin/isql             /usr/local/bin/isql-fb || true
ldconfig

mkdir -p /var/firebird/dados
chown -R firebird:firebird /var/firebird
chmod 2775 /var/firebird/dados
if [[ -n "$LINUX_USER" ]]; then
    usermod -aG firebird "$LINUX_USER" || true
fi

echo "[5/5] Testando conexao TCP localhost:3050..."
echo "SELECT rdb\$get_context('SYSTEM', 'ENGINE_VERSION') AS FB_VERSION FROM rdb\$database; QUIT;" | /opt/firebird/bin/isql -user SYSDBA -password masterkey localhost:employee

echo "=========================================================="
echo " Firebird 5.0 (64-bit) instalado e ativo com sucesso!"
echo "=========================================================="
