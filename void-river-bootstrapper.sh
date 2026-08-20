#!/bin/sh
# void-river-bootstrap.sh
# Auto installer for a river desktop on void linux.
# Run as a normal user with sudo access. Not root.
# Safe to re-run -- every step below checks before it writes/installs.

### OPTIONS AND VARIABLES ###

dotfilesrepo="${DOTFILES_REPO:-}"   # set your own dotfiles git repo here, optional
name=$(whoami)
home="/home/$name"

### FUNCTIONS ###

error() { printf "%s\n" "$1" >&2; exit 1; }

needcmd() { command -v "$1" >/dev/null 2>&1; }

welcomemsg() {
	whiptail --title "welcome" \
		--msgbox "welcome to void-river-bootstrap.\n\nthis installs river, a full wayland stack, mesa drivers, and (optionally) your dotfiles.\n\nsafe to re-run if something goes wrong midway." 12 62

	whiptail --title "important" --yes-button "continue" --no-button "no, exit" \
		--yesno "this will change your system (packages, services, shell, config files). continue?" 8 70 || error "user aborted."
}

refreshsource() {
	sudo xbps-install -Su -y || error "failed to sync repos. check your network connection and try again."
}

installpkg() {
	sudo xbps-install -y "$1" >/dev/null 2>&1
	xbps-query -l 2>/dev/null | grep -q " ${1}-" || sudo xbps-install -y "$1" >/dev/null 2>&1
}

svcenable() {
	[ -e "/var/service/$1" ] && return
	[ -d "/etc/sv/$1" ] || return
	sudo ln -s "/etc/sv/$1" /var/service/
}

serviceinit() {
	for s in "$@"; do svcenable "$s"; done
}

maininstall() {
	n=$((n + 1))
	whiptail --title "installing programs" --infobox "installing \`$1\` ($n of $total)" 5 70
	installpkg "$1"
}

putgitrepo() {
	[ -z "$1" ] && return
	whiptail --infobox "cloning dotfiles..." 4 40
	sudo -u "$name" git clone --depth 1 "$1" "$home/.dotfiles-tmp" >/dev/null 2>&1 &&
		sudo -u "$name" cp -rfT "$home/.dotfiles-tmp" "$home" &&
		rm -rf "$home/.dotfiles-tmp"
}

systembeepoff() {
	sudo rmmod pcspkr 2>/dev/null
	grep -q pcspkr /etc/modprobe.d/nobeep.conf 2>/dev/null ||
		echo "blacklist pcspkr" | sudo tee -a /etc/modprobe.d/nobeep.conf >/dev/null
}

# verify mesa/egl actually got installed, since a broken renderer is
# the single biggest cause of river failing silently on hybrid gpu
# laptops. bail loudly here instead of letting the user hit it blind.
verifymesa() {
	xbps-query -l 2>/dev/null | grep -q "mesa-dri-" || error "mesa-dri failed to install. run: sudo xbps-install -S mesa-dri MesaLib -- then re-run this script."
	xbps-query -l 2>/dev/null | grep -q "^ii MesaLib-" || error "MesaLib failed to install. run: sudo xbps-install -S mesa-dri MesaLib -- then re-run this script."
}

# figure out which dri card to force river onto. on hybrid intel/nvidia
# laptops, nouveau's egl support is too weak for wlroots to init a
# renderer on, so prefer the intel card if both exist.
detectgpu() {
	intelcard=""
	nvidiacard=""
	for card in /dev/dri/card*; do
		[ -e "$card" ] || continue
		num=$(basename "$card" | tr -dc '0-9')
		drv=$(cat "/sys/class/drm/card${num}/device/driver/module/drivers/pci:"*"/module" 2>/dev/null)
		drv=$(readlink -f "/sys/class/drm/card${num}/device/driver" 2>/dev/null | xargs -r basename)
		case "$drv" in
		i915) intelcard="$card" ;;
		nouveau | nvidia) nvidiacard="$card" ;;
		esac
	done
	if [ -n "$intelcard" ] && [ -n "$nvidiacard" ]; then
		echo "$intelcard"
	fi
}

# xdg_runtime_dir + river autostart. normally pam/elogind sets this up
# on login, but a bare seatd setup with no display manager doesn't, so
# we write it to every profile file a login shell might actually read
# -- .zprofile for zsh, .bash_profile/.profile as a fallback in case
# the shell change hasn't taken effect yet on the next login.
autostartblock() {
	cat << BLOCKEOF

if [ -z "\$XDG_RUNTIME_DIR" ]; then
    export XDG_RUNTIME_DIR=/run/user/\$(id -u)
    mkdir -p "\$XDG_RUNTIME_DIR"
    chmod 700 "\$XDG_RUNTIME_DIR"
fi
$([ -n "$gpudev" ] && echo "export WLR_DRM_DEVICES=$gpudev")
if [ -z "\$WAYLAND_DISPLAY" ] && [ "\$(tty)" = "/dev/tty1" ]; then
    exec river
fi
BLOCKEOF
}

writeprofile() {
	f="$1"
	sudo -u "$name" touch "$f"
	grep -q "XDG_RUNTIME_DIR" "$f" 2>/dev/null && return
	autostartblock | sudo -u "$name" tee -a "$f" >/dev/null
}

setupruntime() {
	writeprofile "$home/.zprofile"
	writeprofile "$home/.bash_profile"
	writeprofile "$home/.profile"
}

finalize() {
	whiptail --title "all done!" \
		--msgbox "everything's in place.\n\nlog out completely (or reboot) and log back in at the tty -- river will start automatically.\n\nif your shell wasn't changed to zsh until just now, a plain reboot is the safest way to make sure the login shell change takes effect too." 13 76
}

### THE ACTUAL SCRIPT ###

[ "$(id -u)" -eq 0 ] && error "don't run this as root. run it as your normal user."

command -v whiptail >/dev/null 2>&1 || sudo xbps-install -y newt >/dev/null 2>&1
command -v whiptail >/dev/null 2>&1 || error "could not install whiptail (newt package). check your network."

welcomemsg || error "user exited."

refreshsource

progs="river waybar foot fuzzel swaybg swayidle swaylock seatd \
xdg-desktop-portal xdg-desktop-portal-wlr polkit polkit-gnome \
mesa-dri MesaLib \
pipewire wireplumber alsa-pipewire pavucontrol \
NetworkManager network-manager-applet bluez blueman \
thunar thunar-volman gvfs unzip zip p7zip \
nerd-fonts noto-fonts noto-fonts-emoji \
zsh git neovim btop base-devel grim slurp wl-clipboard mako"

total=$(echo "$progs" | wc -w)
n=0
for p in $progs; do maininstall "$p"; done

verifymesa

serviceinit dbus seatd NetworkManager bluetoothd

sudo usermod -aG _seatd "$name"

putgitrepo "$dotfilesrepo"

# fall back to a plain rice if no dotfiles repo was given, and only if
# these configs don't already exist -- don't clobber a rice you've
# already tweaked by hand on a re-run.
if [ -z "$dotfilesrepo" ]; then
	sudo -u "$name" mkdir -p "$home/.config/river" "$home/.config/foot" "$home/.config/waybar"

	if [ ! -s "$home/.config/river/init" ]; then
		sudo -u "$name" tee "$home/.config/river/init" >/dev/null << 'RIVEREOF'
#!/bin/sh
riverctl map normal Mod4 Return spawn foot
riverctl map normal Mod4 D spawn fuzzel
riverctl map normal Mod4 Q close
riverctl map normal Mod4+Shift E exit
riverctl map normal Mod4 J focus-view next
riverctl map normal Mod4 K focus-view previous
riverctl map normal Mod4+Shift J swap next
riverctl map normal Mod4+Shift K swap previous
for i in $(seq 1 9); do
	tagmask=$((1 << (i - 1)))
	riverctl map normal Mod4 "$i" set-focused-tags "$tagmask"
	riverctl map normal Mod4+Shift "$i" set-view-tags "$tagmask"
	riverctl map normal Mod4+Control "$i" toggle-focused-tags "$tagmask"
done
riverctl default-layout rivertile
riverctl map normal Mod4 H send-layout-cmd rivertile "main-ratio -0.05"
riverctl map normal Mod4 L send-layout-cmd rivertile "main-ratio +0.05"
riverctl map normal Mod4 Space zoom
riverctl map normal Mod4 F toggle-fullscreen
riverctl border-width 2
riverctl border-color-focused 0xe0782a
riverctl border-color-unfocused 0x3b3f45
riverctl set-repeat 40 300
riverctl focus-follows-cursor normal
[ -f ~/Pictures/wallpaper.jpg ] && swaybg -i ~/Pictures/wallpaper.jpg -m fill &
swayidle -w timeout 300 'swaylock -f' &
waybar &
rivertile -view-padding 6 -outer-padding 6 &
RIVEREOF
		chmod +x "$home/.config/river/init"
	fi

	if [ ! -s "$home/.config/foot/foot.ini" ]; then
		sudo -u "$name" tee "$home/.config/foot/foot.ini" >/dev/null << 'FOOTEOF'
font=JetBrainsMono Nerd Font:size=11
[main]
term=xterm-256color
pad=8x8
[cursor]
style=beam
[colors]
background=1a1c1e
foreground=d8d8d0
regular0=1a1c1e
regular1=d95c5c
regular2=8fae6e
regular3=d9a53c
regular4=7a93ad
regular5=c07a9e
regular6=8fae9e
regular7=d8d8d0
bright0=4a4f57
bright1=e08080
bright2=a8c68a
bright3=e0b85c
bright4=93a8c0
bright5=cf94b4
bright6=a8c6b8
bright7=f0f0e8
selection-foreground=1a1c1e
selection-background=e0782a
FOOTEOF
	fi

	if [ ! -s "$home/.config/waybar/config.jsonc" ]; then
		sudo -u "$name" tee "$home/.config/waybar/config.jsonc" >/dev/null << 'WBCONFEOF'
{
  "layer": "top", "position": "top", "height": 28, "spacing": 4,
  "modules-left": ["river/tags", "river/window"],
  "modules-center": ["clock"],
  "modules-right": ["network", "cpu", "memory", "battery", "pulseaudio", "tray"],
  "river/tags": { "num-tags": 9 },
  "clock": { "format": "{:%I:%M %p}" },
  "cpu": { "format": " {usage}%" },
  "memory": { "format": " {used:0.2f}GiB/{total:0.2f}GiB" },
  "battery": { "format": "{icon} {capacity}%", "format-icons": ["", "", "", "", ""] },
  "network": { "format-wifi": " {essid}", "format-ethernet": " connected", "format-disconnected": "! disconnected" },
  "pulseaudio": { "format": "{icon} {volume}%", "format-icons": { "default": ["", "", ""] } },
  "tray": { "spacing": 8 }
}
WBCONFEOF
	fi

	if [ ! -s "$home/.config/waybar/style.css" ]; then
		sudo -u "$name" tee "$home/.config/waybar/style.css" >/dev/null << 'WBCSSEOF'
* { font-family: "JetBrainsMono Nerd Font"; font-size: 13px; min-height: 0; }
window#waybar { background-color: #1a1c1e; color: #d8d8d0; }
#river-tags button { padding: 0 6px; background-color: transparent; color: #6b7078; }
#river-tags button.occupied { color: #d8d8d0; }
#river-tags button.focused { color: #1a1c1e; background-color: #e0782a; }
#river-window { color: #d8d8d0; padding: 0 8px; }
#clock { color: #e0782a; font-weight: bold; }
#cpu, #memory, #battery, #network, #pulseaudio, #tray { padding: 0 10px; color: #d8d8d0; }
#battery.warning { color: #d9a53c; }
#battery.critical { color: #d95c5c; }
#network.disconnected { color: #d95c5c; }
WBCSSEOF
	fi
fi

sudo -u "$name" mkdir -p "$home/.config/autostart"
ln -sf /usr/share/applications/pipewire.desktop "$home/.config/autostart/" 2>/dev/null
ln -sf /usr/share/applications/pipewire-pulse.desktop "$home/.config/autostart/" 2>/dev/null

sudo mkdir -p /etc/alsa/conf.d
sudo ln -sf /usr/share/alsa/alsa.conf.d/50-pipewire.conf /etc/alsa/conf.d/
sudo ln -sf /usr/share/alsa/alsa.conf.d/99-pipewire-default.conf /etc/alsa/conf.d/

gpudev=$(detectgpu)
setupruntime

chown -R "$name:$name" "$home/.config" "$home/.zprofile" "$home/.bash_profile" "$home/.profile" 2>/dev/null

sudo chsh -s /bin/zsh "$name" >/dev/null 2>&1

systembeepoff

finalize

echo ""
echo "done. reboot with: sudo reboot"
echo "then log in at the tty -- river should start on its own."
