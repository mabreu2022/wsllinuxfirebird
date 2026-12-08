#!/usr/bin/env bash
set -euo pipefail

LINUX_USER="${1:-}"
WIN_PROFILE_WSL="${2:-}"

if [[ -z "$LINUX_USER" ]]; then
    LINUX_USER="$(awk -F: '$3 >= 1000 && $3 < 60000 {print $1; exit}' /etc/passwd)"
fi

if [[ -z "$LINUX_USER" ]]; then
    echo "ERRO: Nenhum usuario padrao encontrado no Ubuntu."
    exit 1
fi

USER_HOME="$(getent passwd "$LINUX_USER" | cut -d: -f6)"
echo "=========================================================="
echo " Configurando Ubuntu 26.04.1 LTS Desktop para: $LINUX_USER"
echo "=========================================================="

echo "[1/7] Configurando /etc/wsl.conf (systemd + interop + usuario padrao)..."
cat >/etc/wsl.conf <<EOF
[boot]
systemd=true

[user]
default=${LINUX_USER}

[interop]
enabled=true
appendWindowsPath=true
EOF

export DEBIAN_FRONTEND=noninteractive
APT_OPTS=(-y -o DPkg::Lock::Timeout=180 -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold")

cat >/etc/default/keyboard <<'EOF'
XKBMODEL="pc105"
XKBLAYOUT="br"
XKBVARIANT=""
XKBOPTIONS=""
BACKSPACE="guess"
EOF

echo "[2/7] Atualizando repositorios e pacotes do Ubuntu 26.04.1 LTS..."
apt-get update -o DPkg::Lock::Timeout=180
apt-get upgrade "${APT_OPTS[@]}"

echo "[3/7] Configurando idioma Portugues (Brasil) e teclado ABNT2..."
apt-get install "${APT_OPTS[@]}" locales language-pack-pt language-pack-pt-base keyboard-configuration console-setup
locale-gen pt_BR.UTF-8 en_US.UTF-8
update-locale LANG=pt_BR.UTF-8 LANGUAGE="pt_BR:pt:en"

echo "[4/7] Instalando ambiente Desktop XFCE4, XRDP, temas modernos e utilitarios..."
apt-get install "${APT_OPTS[@]}" \
    xfce4 \
    xfce4-goodies \
    xfce4-terminal \
    dbus-x11 \
    x11-xserver-utils \
    xrdp \
    xorgxrdp \
    arc-theme \
    papirus-icon-theme \
    fonts-ubuntu \
    fonts-liberation \
    fonts-noto-color-emoji \
    thunar-archive-plugin \
    file-roller \
    mousepad \
    ristretto \
    mesa-utils \
    vulkan-tools \
    pulseaudio-utils \
    curl \
    wget \
    ca-certificates \
    gnupg \
    git \
    htop \
    fastfetch

# Remove bloqueadores de tela e mascara gerenciadores de login/audio duplicados no WSL2
apt-get purge "${APT_OPTS[@]}" light-locker xfce4-screensaver xscreensaver 2>/dev/null || true
systemctl mask lightdm.service gdm.service gdm3.service 2>/dev/null || true
systemctl --global mask pulseaudio.service pulseaudio.socket 2>/dev/null || true
apt-get autoremove "${APT_OPTS[@]}"

echo "[5/7] Instalando navegador Google Chrome Stable (.deb oficial)..."
if ! command -v google-chrome >/dev/null 2>&1; then
    if wget -q -O /tmp/google-chrome-stable_current_amd64.deb "https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb"; then
        apt-get install "${APT_OPTS[@]}" /tmp/google-chrome-stable_current_amd64.deb || true
        rm -f /tmp/google-chrome-stable_current_amd64.deb
    fi
fi

echo "[6/7] Otimizando XRDP na porta 3390 e isolando sessao X11 do Wayland/WSLg..."
usermod -aG ssl-cert xrdp || true
for grp in video render audio ssl-cert; do
    getent group "$grp" >/dev/null && usermod -aG "$grp" "$LINUX_USER" || true
done

mkdir -p /tmp/.ICE-unix && chmod 1777 /tmp/.ICE-unix
echo "d /tmp/.ICE-unix 1777 root root -" >/etc/tmpfiles.d/x11-ice.conf

cp --update=none /etc/xrdp/xrdp.ini /etc/xrdp/xrdp.ini.bak 2>/dev/null || true
sed -i 's/^port=3389/port=3390/g' /etc/xrdp/xrdp.ini
sed -i 's/^max_bpp=.*/max_bpp=32/g' /etc/xrdp/xrdp.ini
sed -i 's/^xserverbpp=.*/xserverbpp=24/g' /etc/xrdp/xrdp.ini
sed -i 's/^use_vsock=.*/use_vsock=false/g' /etc/xrdp/xrdp.ini

if ! grep -q "^tcp_send_buffer_bytes=" /etc/xrdp/xrdp.ini; then
    sed -i '/^\[Globals\]/a tcp_send_buffer_bytes=4194304\ntcp_recv_buffer_bytes=4194304' /etc/xrdp/xrdp.ini
fi

# Regra Polkit para evitar popups de autenticacao de perfil de cor no login RDP
mkdir -p /etc/polkit-1/rules.d
cat >/etc/polkit-1/rules.d/45-allow-colord.rules <<'EOF'
polkit.addRule(function(action, subject) {
    if ((action.id == "org.freedesktop.color-manager.create-device" ||
         action.id == "org.freedesktop.color-manager.create-profile" ||
         action.id == "org.freedesktop.color-manager.delete-device" ||
         action.id == "org.freedesktop.color-manager.delete-profile" ||
         action.id == "org.freedesktop.color-manager.modify-device" ||
         action.id == "org.freedesktop.color-manager.modify-profile") &&
        subject.isInGroup("sudo")) {
        return polkit.Result.YES;
    }
});
EOF

# Oculta xfce4-power-manager no WSL2 (evita atraso de 25s tentando inibir suspensao de hardware)
mkdir -p "${USER_HOME}/.config/autostart"
cat >"${USER_HOME}/.config/autostart/xfce4-power-manager.desktop" <<'EOF'
[Desktop Entry]
Hidden=true
EOF

# Script startwm.sh isolado em X11 puro com dbus-run-session:
# - Evita conflito com o socket /run/user/UID/wayland-0 do WSLg (erro wlr-layer-shell)
# - Encerra todos os processos filhos imediatamente ao clicar em Encerrar Sessao (Log Out)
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

XRDP_RUN_DIR="/tmp/xrdp-runtime-$(id -u)"
mkdir -p "$XRDP_RUN_DIR"
chmod 700 "$XRDP_RUN_DIR"
export XDG_RUNTIME_DIR="$XRDP_RUN_DIR"

exec >"$HOME/.xsession-errors" 2>&1

setxkbmap -model pc105 -layout br 2>/dev/null || true

exec dbus-run-session -- sh -c '
    if [ -x /usr/lib/x86_64-linux-gnu/xfce4/notifyd/xfce4-notifyd ]; then
        /usr/lib/x86_64-linux-gnu/xfce4/notifyd/xfce4-notifyd >/dev/null 2>&1 &
    fi
    exec xfce4-session
'
EOF

chmod 755 "${USER_HOME}/startwm.sh"
cp -f "${USER_HOME}/startwm.sh" "${USER_HOME}/.xsession"

echo "[7/7] Aplicando tema visual moderno (Arc-Dark + Papirus-Dark) e atalhos..."
XSETTINGS_DIR="${USER_HOME}/.config/xfce4/xfconf/xfce-perchannel-xml"
mkdir -p "$XSETTINGS_DIR"
if [[ ! -f "${XSETTINGS_DIR}/xsettings.xml" ]]; then
    cat >"${XSETTINGS_DIR}/xsettings.xml" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xsettings" version="1.0">
  <property name="Net" type="empty">
    <property name="ThemeName" type="string" value="Arc-Dark"/>
    <property name="IconThemeName" type="string" value="Papirus-Dark"/>
    <property name="EnableEventSounds" type="bool" value="false"/>
  </property>
  <property name="Xft" type="empty">
    <property name="Antialias" type="int" value="1"/>
    <property name="Hinting" type="int" value="1"/>
    <property name="HintStyle" type="string" value="hintslight"/>
    <property name="RGBA" type="string" value="rgb"/>
  </property>
  <property name="Gtk" type="empty">
    <property name="FontName" type="string" value="Ubuntu 10"/>
    <property name="MonospaceFontName" type="string" value="Ubuntu Mono 11"/>
  </property>
</channel>
EOF
fi

if [[ -n "$WIN_PROFILE_WSL" && -d "$WIN_PROFILE_WSL" ]]; then
    ln -sfn "$WIN_PROFILE_WSL" "${USER_HOME}/Pasta-Windows" || true
    chown -h "${LINUX_USER}:${LINUX_USER}" "${USER_HOME}/Pasta-Windows" || true
fi

chown -R "${LINUX_USER}:${LINUX_USER}" "${USER_HOME}/.config" "${USER_HOME}/startwm.sh" "${USER_HOME}/.xsession" || true

if [[ -d /run/systemd/system ]]; then
    systemctl enable xrdp || true
    systemctl restart xrdp-sesman xrdp || true
fi

echo "=========================================================="
echo " Configuracao interna do Ubuntu 26.04.1 concluida!"
echo "=========================================================="
