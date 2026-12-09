#!/usr/bin/env bash
sleep 1
killall xdg-desktop-portal-hyprland
killall xdg-desktop-portal-gnome
killall xdg-desktop-portal-kde
killall xdg-desktop-portal-lxqt
killall xdg-desktop-portal-wlr
killall xdg-desktop-portal-termfilechooser
killall xdg-desktop-portal-gtk
killall xdg-desktop-portal
sleep 1

# Use different directory on NixOS
if [ -d /run/current-system/sw/libexec ]; then
  libDir=/run/current-system/sw/libexec
else
  libDir=/usr/lib
fi

$libDir/xdg-desktop-portal-hyprland &

# File chooser portal (yazi via termfilechooser). Optional; only start if installed.
if command -v xdg-desktop-portal-termfilechooser >/dev/null 2>&1; then
  xdg-desktop-portal-termfilechooser &
elif [ -x "$libDir/xdg-desktop-portal-termfilechooser" ]; then
  "$libDir/xdg-desktop-portal-termfilechooser" &
fi

# GTK portal provides FileChooser fallback (and other dialogs) on Hyprland.
if [ -x "$libDir/xdg-desktop-portal-gtk" ]; then
  "$libDir/xdg-desktop-portal-gtk" &
fi

sleep 2
$libDir/xdg-desktop-portal &
