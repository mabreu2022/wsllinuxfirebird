#!/usr/bin/env bash
set -euo pipefail

LINUX_USER="${1:-}"
if [[ -z "$LINUX_USER" ]]; then
    LINUX_USER="$(awk -F: '$3 >= 1000 && $3 < 60000 {print $1; exit}' /etc/passwd)"
fi
USER_HOME="$(getent passwd "$LINUX_USER" | cut -d: -f6)"

echo "[1/4] Encerrando sessao XRDP anterior travada (se houver)..."
pkill -u "$LINUX_USER" -f "xfce4-session|xfce4-panel|xfdesktop|xfwm4|xfce4-notifyd|xorgxrdp|Xorg :10" 2>/dev/null || true
sleep 1

echo "[2/4] Limpando cache de sessao antiga e desativando xfce4-power-manager no WSL2..."
rm -rf "${USER_HOME}/.cache/sessions" "${USER_HOME}/.xsession-errors" "${USER_HOME}/.xsession-errors.old"
mkdir -p "${USER_HOME}/.config/autostart"
cat >"${USER_HOME}/.config/autostart/xfce4-power-manager.desktop" <<'EOF'
[Desktop Entry]
Hidden=true
EOF

echo "[3/4] Criando startwm.sh isolado em X11 puro com dbus-run-session (encerramento imediato no Log Out)..."
cat >"${USER_HOME}/startwm.sh" <<'EOF'
#!/bin/sh
export LANG=pt_BR.UTF-8
export LANGUAGE=pt_BR:pt:en
export DESKTOP_SESSION=xfce
export XDG_CURRENT_DESKTOP=XFCE
export XDG_SESSION_TYPE=x11
export XDG_CONFIG_DIRS=/etc/xdg/xdg-xfce:/etc/xdg
export XDG_DATA_DIRS=/usr/share/xfce4:/usr/share/xfce:/usr/local/share:/usr/share:/var/lib/snapd/desktop
export GDK_BACKEND=x11
export QT_QPA_PLATFORM=xcb
export SDL_VIDEODRIVER=x11
export CLUTTER_BACKEND=x11
export NO_AT_BRIDGE=1

unset WAYLAND_DISPLAY
unset DBUS_SESSION_BUS_ADDRESS

# Diretorio runtime exclusivo para XRDP (sem o socket wayland-0 do WSLg!)
XRDP_RUN_DIR="/tmp/xrdp-runtime-$(id -u)"
mkdir -p "$XRDP_RUN_DIR"
chmod 700 "$XRDP_RUN_DIR"
export XDG_RUNTIME_DIR="$XRDP_RUN_DIR"

exec >"$HOME/.xsession-errors" 2>&1

setxkbmap -model pc105 -layout br 2>/dev/null || true

# dbus-run-session garante um barramento limpo e encerra TODOS os servicos imediatamente ao sair do XFCE
exec dbus-run-session -- sh -c '
    if [ -x /usr/lib/x86_64-linux-gnu/xfce4/notifyd/xfce4-notifyd ]; then
        /usr/lib/x86_64-linux-gnu/xfce4/notifyd/xfce4-notifyd >/dev/null 2>&1 &
    fi
    exec xfce4-session
'
EOF

chmod 755 "${USER_HOME}/startwm.sh"
cp -f "${USER_HOME}/startwm.sh" "${USER_HOME}/.xsession"
chown -R "${LINUX_USER}:${LINUX_USER}" "${USER_HOME}/startwm.sh" "${USER_HOME}/.xsession" "${USER_HOME}/.config/autostart"

echo "[4/4] Reiniciando servicos xrdp-sesman e xrdp..."
systemctl restart xrdp-sesman xrdp
systemctl is-active xrdp-sesman xrdp
echo "Correcao XRDP + XFCE4 X11 concluida!"
