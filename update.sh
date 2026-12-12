#!/bin/bash
# shellcheck disable=SC2086,SC2155,SC1094,SC1091

# Instalador de ajustes para Arch Linux
# por aleister888 <pacoe1000@gmail.com>
# Licencia: GNU GPLv3

# TODO: Detectar paquetes huérfanos incluso cuando el repositorio no ha cambiado
# para detectar paquetes innecesarios al hacer cambios locales antes de un push

[ -z "$DEBUG" ] && DEBUG=false

while getopts "d" opt; do
	case $opt in
	d) DEBUG=true ;;
	*) ;;
	esac
done

export DEBUG

source "$HOME/.dotfiles/assets/shell/profile"
source "$HOME/.dotfiles/assets/shell/shell-utils"

export DATA_DIR="${XDG_DATA_HOME:-$HOME/.local/share}"
export CONF_DIR="${XDG_CONFIG_HOME:-$HOME/.config}"
export ASSETDIR="$REPO_DIR/assets/configs"

export TMP_DIR="$(get_tmp_dir updater)"
export LOG_DIR="$(get_log_dir updater)"

#-------------------------------------------------------------------------------

notify_sudoers_change() {
	cat <<-'EOF'
		El archivo sudoers tiene cambios desde la última actualización

		Puedes actualizarlo con:
			sudo install -o root -g root -m 440 \
				"$HOME/.dotfiles/assets/configs/sudoers" /etc/sudoers
	EOF
	log "sudoers file outdated"
}

mapfile -t OLD_PACKAGE_LIST < <(
	find "$HOME/.dotfiles/assets/packages" -name '*.hjson' \
		-exec sh -c 'hjson -j "$1" | jq -r ".[] | .[]" ' _ {} \;
)

OG_HASH=$(sha256sum "$0" | awk '{print $1}')

if check_connection; then
	CONNECTED=true
else
	CONNECTED=false
	log "sin conexión" WARN
fi

if [ -d "$REPO_DIR/.git" ] && [ "$CONNECTED" == "true" ]; then
	OG_SUDOERS_HASH=$(sha256sum "$ASSETDIR/sudoers" | awk '{print $1}')
	git -C "$REPO_DIR" pull >/dev/null 2>&1 || log "couldn't pull repo"
	if [[ "$OG_SUDOERS_HASH" != $(sha256sum "$ASSETDIR/sudoers" | awk '{print $1}') ]]; then
		notify_sudoers_change
	fi
fi

mapfile -t PACKAGE_LIST < <(
	find "$HOME/.dotfiles/assets/packages" -name '*.hjson' \
		-exec sh -c 'hjson -j "$1" | jq -r ".[] | .[]" ' _ {} \;
)

# Detectar paquetes eliminados
mapfile -t REMOVED_PACKAGES < <(
	printf "%s\n" "${OLD_PACKAGE_LIST[@]}" |
		grep -Fxv -f <(printf "%s\n" "${PACKAGE_LIST[@]:-}") || true
)

if ((${#REMOVED_PACKAGES[@]})); then
	REMOVED_FILE="$LOG_DIR/uneeded_packages_$(date '+%Y-%m-%d_%H-%M-%S').txt"
	printf '%s\n' "${REMOVED_PACKAGES[@]}" | tee "$REMOVED_FILE"
	log "${#REMOVED_PACKAGES[@]} paquetes huérfanos detectados: $REMOVED_FILE"
fi

# Guardamos el hash tras hacer pull
NEW_HASH=$(sha256sum "$0" | awk '{print $1}')

# Si el script se actualizó, usar la versión más reciente
if [ "$OG_HASH" != "$NEW_HASH" ]; then
	exec "$0" "$@"
fi

REPO_PKGS=$(printf "%s\n" "${PACKAGE_LIST[@]}" | cut -d/ -f2) # Quitamos "repo/"
INSTALLED_PKGS=$(yay -Qq)                                     # Paquetes
INSTALLED_PKGS+=$(pacman -Qg | awk '{print $1}' | sort -u)    # Grupos

PKGS_TO_INSTALL=$(comm -23 <(printf "%s\n" "$REPO_PKGS" | sort -u) \
	<(printf "%s\n" "$INSTALLED_PKGS" | sort -u))

# This might not be accurante but pacman/local is worse as it updates when
# installing a new package, not only when updating
get_days_since_last_update() {
	get_age_days() {
		echo $((($(date +%s) - $(stat -c %Y $1)) / 86400))
	}

	_core=$(get_age_days /var/lib/pacman/sync/core.db)
	_extra=$(get_age_days /var/lib/pacman/sync/extra.db)
	_multilib=$(get_age_days /var/lib/pacman/sync/multilib.db)

	_min=$_core

	for n in "$_extra" "$_multilib"; do
		((n < _min)) && _min=$n
	done

	echo $_min
}
export -f get_days_since_last_update

DAYS_SINCE_LAST_UPDATE=$(get_days_since_last_update)
SHOULD_RUN_HYPRPM=false

if [ $DAYS_SINCE_LAST_UPDATE -ge $UPDATE_INTERVAL_DAYS ] && $CONNECTED; then
	sudo /usr/bin/pacman -Sy
	PKGS_TO_UPDATE=$(pacman -Qu | awk '{print $1}')
	PKGS_TO_UPDATE_COUNT=$(echo "$PKGS_TO_UPDATE" | wc -l)

	if [ $PKGS_TO_UPDATE_COUNT -gt 0 ]; then
		print_msg "Actualizando el sistema..."

		if /usr/bin/sudo pacman -Syu; then
			if echo "$PKGS_TO_UPDATE" | grep -q hyprland; then
				SHOULD_RUN_HYPRPM=true
			fi

			is_chroot || "$HOME"/.dotfiles/updater/nix-conf
		fi
	fi
fi

if [ -n "$PKGS_TO_INSTALL" ] && $CONNECTED; then
	print_msg "Instalando nuevos paquetes..."

	yay -Sy --noconfirm --needed --asexplicit $PKGS_TO_INSTALL
	$SHOULD_RUN_HYPRPM && hyprpm update
fi

# shellcheck disable=SC2046
# pacman -D falla si todos los paquetes de la lista ya estában marcados
sudo /usr/bin/pacman -D --asexplicit $(xargs <<<$REPO_PKGS) >/dev/null 2>&1 || true

ensure_dir "$HOME/.local/bin" >/dev/null
ensure_dir "$HOME/.cache" >/dev/null
ensure_dir "$CONF_DIR" >/dev/null
ensure_dir "$DATA_DIR" >/dev/null

#-------------------------------------------------------------------------------

ensure_dir "$DATA_DIR/nvim/site/spell" >/dev/null

[ ! -f "$DATA_DIR/nvim/site/spell/es.utf-8.spl" ] &&
	wget 'https://ftp.nluug.nl/pub/vim/runtime/spell/es.utf-8.spl' -q -O \
		"$DATA_DIR/nvim/site/spell/es.utf-8.spl" &

[ ! -f "$DATA_DIR/nvim/site/spell/es.utf-8.sug" ] &&
	wget 'https://ftp.nluug.nl/pub/vim/runtime/spell/es.utf-8.sug' -q -O \
		"$DATA_DIR/nvim/site/spell/es.utf-8.sug" &

#-------------------------------------------------------------------------------

(cd $REPO_DIR && stow --adopt --target=${HOME}/.local/bin/ bin/) >/dev/null &
(cd $REPO_DIR && stow --adopt --target=${HOME}/.config/ .config/) >/dev/null &

mkdir -p "$CONF_DIR/zsh"
ln -sf "$REPO_DIR/assets/shell/profile" "$CONF_DIR/zsh/.zprofile"
ln -sf "$REPO_DIR/assets/shell/profile" "$HOME/.profile"
ln -sf "$REPO_DIR/assets/shell/profile" "$HOME/.bash_profile"

delete_broken_symlinks "$HOME/.local/bin" &
delete_broken_symlinks "$CONF_DIR" &

mkdir -p ~/.config/xdg-desktop-portal/
cat <<-EOF >~/.config/xdg-desktop-portal/portals.conf
	[preferred]
	default=hyprland
EOF

#-------------------------------------------------------------------------------

sudo /usr/bin/archlinux-java set java-21-openjdk

"$HOME"/.dotfiles/updater/conf-services
"$HOME"/.dotfiles/updater/install-bin &
"$HOME"/.dotfiles/updater/install-conf
"$HOME"/.dotfiles/updater/lf-dbus &

wait

fc-cache -f &

"$HOME"/.dotfiles/updater/xdg-default-apps &

#-------------------------------------------------------------------------------

if [ ! -e "$REPO_DIR/assets/configs/index.theme" ]; then
	mkdir -p "$DATA_DIR/icons/default"
	cp "$REPO_DIR/assets/configs/index.theme" \
		"$DATA_DIR/icons/default/index.theme"
fi &

rm -rf ~/.config/gtk-4.0/* ~/.config/gtk-3.0/settings.ini

mkdir -p "$HOME/.local/share/nwg-look" "$HOME/.config/gtk-3.0" "$HOME/.config/gtk-4.0"
install "$ASSETDIR/gtk/gsettings" "$HOME/.local/share/nwg-look/gsettings"

# El comando falla cuando se invoca el script desde stage3.sh ($DISPLAY = nil)
is_chroot || dconf write /org/gnome/desktop/interface/color-scheme "'prefer-dark'"

nwg-look -a 2>/dev/null
nwg-look -x 2>/dev/null

if [ ! -f "$CONF_DIR/gtk-3.0/bookmarks" ]; then
	cat <<-EOF >"$CONF_DIR/gtk-3.0/bookmarks"
		file://$HOME
		file://$HOME/Descargas
		file://$HOME/Documentos
		file://$HOME/Imágenes
		file://$HOME/Vídeos
		file://$HOME/Música
	EOF
fi

if [ ! -d /usr/local/share/themes/Gruvbox-Dark ]; then
	# https://www.pling.com/p/1681313/
	unzip "$ASSETDIR/gtk/Gruvbox-Dark-BL-LB.zip" -d "$TMP_DIR"/
	sudo /usr/bin/mkdir -p /usr/local/share/themes
	sudo /usr/bin/rm -rf /usr/local/share/themes/Gruvbox-*
	sudo /usr/bin/cp -rf "$TMP_DIR"/Gruvbox-Dark/ /usr/local/share/themes/
	sudo /usr/bin/cp -rf "$TMP_DIR"/Gruvbox-Dark-hdpi /usr/local/share/themes/
	sudo /usr/bin/cp -rf "$TMP_DIR"/Gruvbox-Dark-xhdpi /usr/local/share/themes/
fi &

mkdir -p "$CONF_DIR/qt5ct" "$CONF_DIR/qt6ct"
cat <<-EOF | tee "$CONF_DIR/qt5ct/qt5ct.conf" "$CONF_DIR/qt6ct/qt6ct.conf" >/dev/null
	[Appearance]
	color_scheme_path=$REPO_DIR/assets/qt-colors/Gruvbox.conf
	custom_palette=true
	icon_theme=Papirus-Dark
	style=Fusion

	[Fonts]
	fixed="Fira Sans Compressed Mono,12,0,0,0,0,0,0,0,0,Bold"
	general="Fira Sans Compressed,12,0,0,0,0,0,0,0,0,Bold"
EOF

#-------------------------------------------------------------------------------

LF_ETC="https://raw.githubusercontent.com/gokcehan/lf/master/etc"

download "$LF_ETC/colors.example" "$CONF_DIR/lf/colors" &
download "$LF_ETC/icons.example" "$CONF_DIR/lf/icons" &

#-------------------------------------------------------------------------------

"$HOME"/.dotfiles/updater/hide-unwanted-desktop

ensure_dir "${XDG_DATA_HOME:-$HOME/.local/share}/applications" >/dev/null

cp -f "$HOME/.dotfiles/assets/desktop/rdp.desktop" \
	"${XDG_DATA_HOME:-$HOME/.local/share}/applications/rdp.desktop"

#-------------------------------------------------------------------------------

[ ! -f "$WINEPREFIX/drive_c/windows/syswow64/mfc42.dll" ] && {
	is_chroot || winetricks -q mfc42
}

is_chroot || arkenfox-auto-update >/dev/null 2>&1

wait
