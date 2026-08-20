#!/bin/sh
# void-river-bootstrap.sh
# Auto installer for a river desktop on Void Linux.
# Run as a normal user with wheel/sudo access. Not root.

### OPTIONS AND VARIABLES ###

dotfilesrepo="${DOTFILES_REPO:-}"   # set your own dotfiles git repo here
name=$(whoami)

### FUNCTIONS ###

error() { printf "%s\n" "$1" >&2; exit 1; }

welcomemsg() {
	whiptail --title "welcome" \
		--msgbox "welcome to void-river-bootstrap.\n\nthis installs river, a full wayland stack, and (optionally) your dotfiles on top of a void linux install." 10 60

	whiptail --title "important" --yes-button "continue" --no-button "no, exit" \
		--yesno "this assumes a fresh-ish void install and will change your system. continue?" 8 70 || error "user aborted."
}

refreshsource() {
	sudo xbps-install -Su -y || error "failed to sync repos. check your network."
}

installpkg() { sudo xbps-install -y "$1" >/dev/null 2>&1; }

svcenable() {
	[ -e "/var/service/$1" ] || sudo ln -s "/etc/sv/$1" /var/service/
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
	sudo -u "$name" git clone --depth 1 "$1" "/home/$name/.dotfiles-tmp" >/dev/null 2>&1 &&
		sudo -u "$name" cp -rfT "/home/$name/.dotfiles-tmp" "/home/$name" &&
		rm -rf "/home/$name/.dotfiles-tmp"
}

systembeepoff() {
	sudo rmmod pcspkr 2>/dev/null
	echo "blacklist pcspkr" | sudo tee -a /etc/modprobe.d/nobeep.conf >/dev/null
}

finalize() {
	whiptail --title "all done!" \
		--msgbox "provided there were no hidden errors, everything's in place.\n\nreboot, log in at the tty, and run 'river' to start.\n\nno display manager was set up on purpose -- start river straight from tty." 13 76
}

### THE ACTUAL SCRIPT ###

command -v whiptail >/dev/null 2>&1 || sudo xbps-install -y newt >/dev/null 2>&1

welcomemsg || error "user exited."

refreshsource

progs="river waybar foot fuzzel swaybg swayidle swaylock seatd \
xdg-desktop-portal xdg-desktop-portal-wlr polkit polkit-gnome \
pipewire wireplumber alsa-pipewire pavucontrol \
NetworkManager network-manager-applet bluez blueman \
thunar thunar-volman gvfs unzip zip p7zip \
nerd-fonts noto-fonts noto-fonts-emoji \
zsh git neovim btop base-devel grim slurp wl-clipboard mako"

total=$(echo "$progs" | wc -w)
n=0
for p in $progs; do maininstall "$p"; done

serviceinit dbus seatd NetworkManager bluetoothd

sudo usermod -aG _seatd "$name"

putgitrepo "$dotfilesrepo"

# fall back to a plain rice if no dotfiles repo was given
if [ -z "$dotfilesrepo" ]; then
	mkdir -p "/home/$name/.config/river" "/home/$name/.config/foot" "/home/$name/.config/waybar"

	cat > "/home/$name/.config/river/init" << 'RIVEREOF'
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
	chmod +x "/home/$name/.config/river/init"

	cat > "/home/$name/.config/foot/foot.ini" << 'FOOTEOF'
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

	cat > "/home/$name/.config/waybar/config.jsonc" << 'WBCONFEOF'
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

	cat > "/home/$name/.config/waybar/style.css" << 'WBCSSEOF'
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
	chown -R "$name:$name" "/home/$name/.config"
fi

mkdir -p "/home/$name/.config/autostart"
ln -sf /usr/share/applications/pipewire.desktop "/home/$name/.config/autostart/" 2>/dev/null
ln -sf /usr/share/applications/pipewire-pulse.desktop "/home/$name/.config/autostart/" 2>/dev/null

sudo mkdir -p /etc/alsa/conf.d
sudo ln -sf /usr/share/alsa/alsa.conf.d/50-pipewire.conf /etc/alsa/conf.d/
sudo ln -sf /usr/share/alsa/alsa.conf.d/99-pipewire-default.conf /etc/alsa/conf.d/

chsh -s /bin/zsh "$name" >/dev/null 2>&1

systembeepoff

finalize
