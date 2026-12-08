#!/usr/bin/env bash
export GDK_BACKEND=x11
export NO_AT_BRIDGE=1
cd "$HOME" || true

startlazarus "$@" &
sleep 3

# Mantem a sessao WSLg viva enquanto os processos exatos 'lazarus' ou 'startlazarus' estiverem abertos
UID_CUR="$(id -u)"
while pgrep -u "$UID_CUR" -x lazarus >/dev/null 2>&1 || pgrep -u "$UID_CUR" -x startlazarus >/dev/null 2>&1; do
    sleep 2
done
