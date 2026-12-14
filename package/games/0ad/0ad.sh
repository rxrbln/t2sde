#!/bin/sh
# --- T2-COPYRIGHT-BEGIN ---
# t2/package/*/0ad/0ad.sh
# Copyright (C) 2026 The T2 SDE Project
# SPDX-License-Identifier: GPL-2.0
# --- T2-COPYRIGHT-END ---

# 0ad - start 0 A.D. (0.28.0) on Linux.
#
# "pyrogenesis" is the name of the game executable; "0ad" is the name the
# game is known by.  Upstream installs the executable as "pyrogenesis" and
# provides "0ad" as the launcher (see build/resources/0ad.sh and
# source/tools/dist/build-appimage.sh), so this script follows the same
# convention:
#
#   /usr/games/0ad/binaries/system/pyrogenesis   the game (this installation)
#   /usr/bin/pyrogenesis                         symlink to the game
#   /usr/bin/0ad                                 this launcher
#
# The game finds its data relative to the executable (it strips the
# "system/<name>" part of the path), so no further configuration is needed.
#
# Video backend:
#   SDL2 picks Wayland automatically when WAYLAND_DISPLAY is set (the normal
#   case on this machine), and falls back to X11/XWayland otherwise. Setting
#   SDL_VIDEODRIVER explicitly (e.g. SDL_VIDEODRIVER=x11) overrides that.
#
# Renderer:
#   The GPU (hardware) renderer is the default.  Set AD_RENDERER=software to
#   use Mesa's software rasteriser (llvmpipe) instead, e.g. when the graphics
#   driver misbehaves:
#
#       AD_RENDERER=software 0ad
#
# The game needs to be able to write to <root>/binaries/data (it mounts
# binaries/data/l10n as a writable directory for translations), so the
# installation directory must belong to the user running the game.

set -e

# Locate the game executable.  "command -v" finds the packaged "pyrogenesis"
# (or this script's own directory), the explicit paths cover installations
# that do not put the game into $PATH.
pyrogenesis=
for candidate in \
	"$(command -v pyrogenesis 2>/dev/null || true)" \
	"$(dirname -- "$0")/pyrogenesis" \
	/usr/games/0ad/binaries/system/pyrogenesis \
	/usr/bin/pyrogenesis \
	/usr/local/bin/pyrogenesis
do
	if [ -n "$candidate" ] && [ -x "$candidate" ]; then
		pyrogenesis=$candidate
		break
	fi
done

if [ -z "$pyrogenesis" ]; then
	echo "0ad: pyrogenesis, the 0 A.D. game executable, not found" >&2
	exit 2
fi

# Renderer selection: the GPU is used unless software rendering is requested.
: "${AD_RENDERER:=hardware}"

case "$AD_RENDERER" in
hardware)
	unset LIBGL_ALWAYS_SOFTWARE
	;;
software)
	LIBGL_ALWAYS_SOFTWARE=1
	export LIBGL_ALWAYS_SOFTWARE
	;;
*)
	echo "0ad: unknown AD_RENDERER '$AD_RENDERER' (use hardware or software)" >&2
	exit 2
	;;
esac

# Run from the directory of the game executable, like a normal installation.
gamedir=$(dirname -- "$(readlink -f -- "$pyrogenesis" 2>/dev/null || echo "$pyrogenesis")")
cd -- "$gamedir"

exec "$pyrogenesis" "$@"
