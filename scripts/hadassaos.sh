#!/bin/bash
set -euo pipefail

export DEBIAN_FRONTEND=noninteractive
export DEBCONF_NONINTERACTIVE_SEEN=true
export NEEDRESTART_MODE=a
export NEEDRESTART_SUSPEND=1
export NEEDRESTART_VERBOSITY=0
export RUNLEVEL=1
APT_LOG=/tmp/hadassaos-apt.log
: >"$APT_LOG"

aptq() {
    apt-get -qq -y -o Dpkg::Use-Pty=0 "$@" 2>&1 | tee -a "$APT_LOG" >/dev/null
    local status="${PIPESTATUS[0]}"
    if [ "$status" -ne 0 ]; then
        echo "HadassaOS package operation failed:" >&2
        tail -n 50 "$APT_LOG" >&2
        exit "$status"
    fi
}

# Cubic is a chroot, not a running init system. Prevent package post-installs
# from starting or reloading daemons and from asking for service passwords.
mkdir -p /usr/sbin
cat >/usr/sbin/policy-rc.d <<'EOF'
#!/bin/sh
exit 101
EOF
chmod 0755 /usr/sbin/policy-rc.d

mkdir -p /etc/needrestart/conf.d
cat >/etc/needrestart/conf.d/hadassaos-cubic.conf <<'EOF'
$nrconf{restart} = 'a';
$nrconf{verbosity} = 0;
$nrconf{kernelhints} = -1;
$nrconf{kernel} = 1;
EOF

# Remove the local CD-ROM source left by the Cubic build.
for source in /etc/apt/sources.list /etc/apt/sources.list.d/*; do
    [ -f "$source" ] || continue
    grep -qiE 'file:/cdrom|cdrom:|/cdrom' "$source" ||
        continue
    rm -f "$source"
done

find /etc/apt -type f -iname '*cdrom*' -delete 2>/dev/null || true
sed -i '/^[[:space:]]*deb[[:space:]]\+.*file:\/\/\/cdrom/d' \
    /etc/apt/sources.list 2>/dev/null || true
sed -i '/^[[:space:]]*deb[[:space:]]\+.*file:\/cdrom/d' \
    /etc/apt/sources.list 2>/dev/null || true

aptq update
aptq install \
    software-properties-common \
    gnome-shell gnome-session gnome-control-center gdm3 \
    nautilus gnome-terminal gnome-tweaks gnome-system-monitor \
    gnome-disk-utility gnome-calculator gnome-calendar gnome-weather \
    gnome-clocks gnome-text-editor gnome-logs \
    gnome-backgrounds pipewire pipewire-pulse wireplumber \
    ubuntu-drivers-common \
    plymouth plymouth-theme-spinner \
    plymouth-themes \
    fonts-clear-sans \
    language-pack-es language-pack-es-base \
    language-pack-gnome-es language-pack-gnome-es-base \
    libreoffice libreoffice-writer libreoffice-calc libreoffice-impress \
    libreoffice-draw libreoffice-base libreoffice-math \
    libreoffice-gnome libreoffice-l10n-es libreoffice-help-es \
    hunspell-es aspell-es hyphen-es mythes-es \
    curl git ca-certificates \
    flatpak gnome-software gnome-software-plugin-flatpak \
    ubiquity ubiquity-casper ubiquity-frontend-gtk \
    cups cups-browsed cups-filters cups-client system-config-printer \
    printer-driver-all printer-driver-cups-pdf \
    hplip hplip-gui hpijs-ppds \
    sane-airscan ipp-usb \

add-apt-repository -y universe

# Brave is the default browser; its repository supplies future APT updates.
install -d -m0755 /usr/share/keyrings
curl -fsSLo /usr/share/keyrings/brave-browser-archive-keyring.gpg \
    https://brave-browser-apt-release.s3.brave.com/brave-browser-archive-keyring.gpg
curl -fsSLo /etc/apt/sources.list.d/brave-browser-release.sources \
    https://brave-browser-apt-release.s3.brave.com/brave-browser.sources
aptq update
aptq install brave-browser

# Install the current Papirus icon theme and set it as the system default.
add-apt-repository -y ppa:papirus/papirus >/dev/null 2>&1 || true
aptq update
aptq install papirus-icon-theme

# Keep Snap available as an optional choice, but do not preinstall snapd.
aptq purge snapd gnome-software-plugin-snap || true
rm -rf /snap /var/snap /var/lib/snapd

# Complete the Spanish system locale and make Spanish the default for new users.
sed -i 's/^# *es_ES.UTF-8 UTF-8/es_ES.UTF-8 UTF-8/' /etc/locale.gen
locale-gen es_ES.UTF-8
update-locale LANG=es_ES.UTF-8 LANGUAGE=es_ES:es LC_ALL=es_ES.UTF-8
cat >/etc/default/locale <<'EOF'
LANG=es_ES.UTF-8
LANGUAGE=es_ES:es
LC_ALL=es_ES.UTF-8
EOF

# GNOME normal has no Ubuntu Dock package. Do not purge nonexistent Ubuntu
# packages; remove only any Desktop Icons or Dock actors that already exist.
rm -rf \
    /usr/share/gnome-shell/extensions/ubuntu-dock@ubuntu.com \
    /usr/share/gnome-shell/extensions/ding@rastersoft.com \
    /usr/share/gnome-shell/extensions/ding@vanilla-ding.com

# Register Flathub for applications installed through GNOME Software.
flatpak remote-add --if-not-exists flathub \
    https://dl.flathub.org/repo/flathub.flatpakrepo
flatpak remote-modify --enable flathub

# Enable printing services for the installed system, but do not start them
# while Cubic is building inside the chroot.
systemctl enable cups.service cups-browsed.service avahi-daemon.service 2>/dev/null || true

UUID='zorin-style-panel@tuusuario.local'
EXTENSION_DIR="/etc/skel/.local/share/gnome-shell/extensions/$UUID"
PANEL_DIR="$(mktemp -d)"
HADASSA_DIR="$(mktemp -d)"

git clone --depth 1 https://github.com/Nathanaelrc/panel-windows-like.git "$PANEL_DIR"
git clone --depth 1 https://github.com/Nathanaelrc/HadassaOS.git "$HADASSA_DIR"
rm -rf "$EXTENSION_DIR"
mkdir -p "$EXTENSION_DIR"
cp -a "$PANEL_DIR"/. "$EXTENSION_DIR/"

for hadassa_asset in \
    "$HADASSA_DIR/assets/hadassaos-logo.png" \
    "$HADASSA_DIR/assets/wallpapers/hadassaos-montana.png" \
    "$HADASSA_DIR/assets/boot/hadassaos-boot.png"; do
    if [ ! -f "$hadassa_asset" ]; then
        echo "HadassaOS asset missing: $hadassa_asset" >&2
        exit 1
    fi
done

mkdir -p \
    /usr/share/backgrounds/hadassaos \
    /usr/share/pixmaps \
    /usr/share/plymouth/themes/hadassaos \
    /etc/skel/Pictures/Wallpapers
install -Dm644 "$HADASSA_DIR/assets/hadassaos-logo.png" \
    /usr/share/pixmaps/hadassaos-logo.png
install -Dm644 "$HADASSA_DIR/assets/hadassaos-logo.png" \
    /usr/share/icons/hicolor/256x256/apps/hadassaos-logo.png
install -Dm644 "$HADASSA_DIR/assets/wallpapers/"*.png \
    /usr/share/backgrounds/hadassaos/
cp -a "$HADASSA_DIR/assets/wallpapers/." \
    /etc/skel/Pictures/Wallpapers/
install -Dm644 "$HADASSA_DIR/assets/boot/hadassaos-boot.png" \
    /usr/share/plymouth/themes/hadassaos/hadassaos-boot.png
cat >/usr/share/plymouth/themes/hadassaos/hadassaos.plymouth <<'EOF'
[Plymouth Theme]
Name=HadassaOS
Description=Modern HadassaOS boot splash
ModuleName=script

[script]
ImageDir=/usr/share/plymouth/themes/hadassaos
ScriptFile=/usr/share/plymouth/themes/hadassaos/hadassaos.script
EOF
cat >/usr/share/plymouth/themes/hadassaos/hadassaos.script <<'EOF'
screen_width = Window.GetWidth();
screen_height = Window.GetHeight();

background = Image("hadassaos-boot.png");
background = background.Scale(screen_width, screen_height);
background_sprite = Sprite(background);
background_sprite.SetX(0);
background_sprite.SetY(0);
background_sprite.SetZ(-100);

Plymouth.SetBootProgressFunction(
    function (duration, progress) {
        /* The branded boot artwork remains static and clear while Plymouth
           reports only its native boot state. */
    }
);
EOF
rm -rf "$PANEL_DIR" "$HADASSA_DIR"

# Distribution identity shown in GNOME, package tools and system settings.
cat >/etc/lsb-release <<'EOF'
DISTRIB_ID=HadassaOS
DISTRIB_RELEASE=26.04
DISTRIB_CODENAME=hadassa
DISTRIB_DESCRIPTION="HadassaOS 26.04 LTS"
EOF

sed -i \
    -e 's/^NAME=.*/NAME="HadassaOS"/' \
    -e 's/^PRETTY_NAME=.*/PRETTY_NAME="HadassaOS 26.04 LTS"/' \
    -e 's/^HOME_URL=.*/HOME_URL="https:\/\/github.com\/Nathanaelrc\/HadassaOS"/' \
    -e 's/^DOCUMENTATION_URL=.*/DOCUMENTATION_URL="https:\/\/github.com\/Nathanaelrc\/HadassaOS"/' \
    -e 's/^SUPPORT_URL=.*/SUPPORT_URL="https:\/\/github.com\/Nathanaelrc\/HadassaOS"/' \
    -e 's/^BUG_REPORT_URL=.*/BUG_REPORT_URL="https:\/\/github.com\/Nathanaelrc\/HadassaOS\/issues"/' \
    /etc/os-release

# Brand Ubiquity itself so the installer does not show Ubuntu text or logos.
find /usr/share/ubiquity -type f \( -name '*.ui' -o -name '*.py' -o -name '*.glade' \) \
    -exec sed -i \
        -e 's/Ubuntu Server/HadassaOS/g' \
        -e 's/Ubuntu/HadassaOS/g' \
        -e 's/ubuntu/hadassaos/g' \
        '{}' + 2>/dev/null || true
sed -i 's/hostname = .ubuntu./hostname = "hadassaos"/' \
    /usr/share/ubiquity/plugininstall.py 2>/dev/null || true

glib-compile-schemas "$EXTENSION_DIR/schemas"

mkdir -p /etc/dconf/profile /etc/dconf/db/local.d

cat >/etc/dconf/profile/user <<'EOF'
user-db:user
system-db:local
EOF

cat >/etc/dconf/profile/gdm <<'EOF'
user-db:user
system-db:gdm
EOF

mkdir -p /etc/dconf/db/gdm.d
cat >/etc/dconf/db/gdm.d/00-hadassaos <<'EOF'
[org/gnome/login-screen]
logo='/usr/share/pixmaps/hadassaos-logo.png'
disable-user-list=false
enable-fingerprint-authentication=true
EOF

cat >/etc/dconf/db/gdm.d/10-hadassaos-theme <<'EOF'
[org/gnome/desktop/background]
picture-uri='file:///usr/share/backgrounds/hadassaos/hadassaos-montana.png'
picture-uri-dark='file:///usr/share/backgrounds/hadassaos/hadassaos-montana.png'
picture-options='zoom'

[org/gnome/desktop/interface]
icon-theme='Papirus'
font-name='Clear Sans 10'
document-font-name='Clear Sans 10'
monospace-font-name='Clear Sans 10'
EOF

mkdir -p /etc/ubiquity
cat >/etc/ubiquity/hadassaos.conf <<'EOF'
[ubiquity]
base=HadassaOS
distribution=HadassaOS
locale=es_ES.UTF-8
timezone=America/La_Paz
EOF

mkdir -p /etc/skel/Desktop
install -Dm755 /usr/share/applications/ubiquity.desktop \
    /etc/skel/Desktop/ubiquity.desktop 2>/dev/null || true

mkdir -p /usr/share/pixmaps /usr/share/icons/hicolor/256x256/apps
install -Dm644 "$HADASSA_DIR/assets/hadassaos-logo.png" \
    /usr/share/pixmaps/hadassaos-logo.png
install -Dm755 /usr/share/applications/ubiquity.desktop \
    /etc/skel/Desktop/HadassaOS-Instalar.desktop 2>/dev/null || true
sed -i \
    -e 's/^Name=.*/Name=Instalar HadassaOS/' \
    -e 's/^Comment=.*/Comment=Instalar HadassaOS en este equipo/' \
    -e 's/^Icon=.*/Icon=hadassaos-logo/' \
    /etc/skel/Desktop/HadassaOS-Instalar.desktop 2>/dev/null || true

for ubiquity_logo in \
    /usr/share/ubiquity/pixmaps/ubuntu_installed.png \
    /usr/share/ubiquity/pixmaps/panel.png; do
    if [ -f "$ubiquity_logo" ]; then
        install -Dm644 "$HADASSA_DIR/assets/hadassaos-logo.png" "$ubiquity_logo"
    fi
done

dconf update
gtk-update-icon-cache -f -t /usr/share/icons/hicolor 2>/dev/null || true

mkdir -p /etc/skel
cat >/etc/skel/.pam_environment <<'EOF'
PRINTING_SUPPORTED=1
EOF

mkdir -p /etc/skel/.config/fontconfig/conf.d
cat >/etc/skel/.config/fontconfig/conf.d/99-hadassaos-fonts.conf <<'EOF'
<?xml version="1.0"?>
<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
<fontconfig>
  <alias>
    <family>sans-serif</family>
    <prefer><family>Clear Sans</family></prefer>
  </alias>
  <alias>
    <family>serif</family>
    <prefer><family>Clear Sans</family></prefer>
  </alias>
</fontconfig>
EOF

mkdir -p /etc/skel/.config/gtk-3.0 /etc/skel/.config/gtk-4.0
for gtk_dir in /etc/skel/.config/gtk-3.0 /etc/skel/.config/gtk-4.0; do
    cat >"$gtk_dir/settings.ini" <<'EOF'
[Settings]
gtk-font-name=Clear Sans 10
EOF
done


mkdir -p /etc/skel/.config
cat >/etc/skel/.config/mimeapps.list <<'EOF'
[Default Applications]
x-scheme-handler/http=brave-browser.desktop
x-scheme-handler/https=brave-browser.desktop
x-scheme-handler/about=brave-browser.desktop
x-scheme-handler/unknown=brave-browser.desktop
text/html=brave-browser.desktop
application/xhtml+xml=brave-browser.desktop

[Added Associations]
x-scheme-handler/http=brave-browser.desktop
x-scheme-handler/https=brave-browser.desktop
text/html=brave-browser.desktop
application/xhtml+xml=brave-browser.desktop
EOF

update-alternatives --install /usr/bin/x-www-browser x-www-browser \
    /usr/bin/brave-browser 100
update-alternatives --set x-www-browser /usr/bin/brave-browser

cat >/etc/dconf/db/local.d/00-hadassaos-desktop <<'EOF'
[org/gnome/desktop/interface]
color-scheme='default'
show-battery-percentage=true
icon-theme='Papirus'
font-name='Clear Sans 10'
document-font-name='Clear Sans 10'
monospace-font-name='Clear Sans 10'
text-scaling-factor=1.0

[org/gnome/desktop/session]
idle-delay=uint32 300

[org/gnome/desktop/peripherals/touchpad]
tap-to-click=true

[org/gnome/desktop/input-sources]
sources=[('xkb','es')]

[org/gnome/desktop/background]
picture-uri='file:///usr/share/backgrounds/hadassaos/hadassaos-montana.png'
picture-uri-dark='file:///usr/share/backgrounds/hadassaos/hadassaos-montana.png'
picture-options='zoom'

[org/gnome/shell]
enabled-extensions=['zorin-style-panel@tuusuario.local']
favorite-apps=['brave-browser.desktop','org.gnome.Nautilus.desktop','org.gnome.Terminal.desktop','org.gnome.Settings.desktop']

[org/gnome/shell/extensions/dash-to-dock]
dock-position='BOTTOM'
autohide=true
dock-fixed=false
extend-height=false
show-apps-at-top=false
intellihide=false
disable-overview-on-startup=false
EOF

cat >/etc/dconf/db/local.d/10-panel-windows-like <<'EOF'
[org/gnome/shell/extensions/zorin-style-panel]
panel-position='bottom'
app-menu-icon='hadassaos-logo'
launcher-icon-size=30
panel-font-family='Clear Sans'
panel-font-size=10
menu-font-family='Clear Sans'
menu-font-size=10
panel-height=48
panel-floating=false
panel-autohide=false
dynamic-transparency=true
use-system-accent=true
hide-dock-with-panel=true
show-secondary-monitors=true
show-desktop-button=true
center-taskbar=false
center-launcher=false
EOF

for dock_uuid in \
    'ding@rastersoft.com' \
    'ubuntu-dock@ubuntu.com' \
    'dash-to-dock@micxgx.gmail.com'; do
    gnome-extensions disable "$dock_uuid" 2>/dev/null || true
done

dconf update

if getent group lpadmin >/dev/null; then
    sed -i 's/^%lpadmin .*/%lpadmin ALL=(ALL:ALL) ALL/' /etc/sudoers 2>/dev/null || true
fi

mkdir -p /etc/skel/.local/share/flatpak

# Prevent desktop-wide GNOME dock/dock icons from being enabled by package defaults.
mkdir -p /etc/skel/.config
cat >/etc/skel/.config/hadassaos-no-dock <<'EOF'
# GNOME DING and Ubuntu Dock are intentionally disabled in HadassaOS.
EOF

# Boot identity and Plymouth logo.
cat >/etc/default/grub.d/hadassaos.cfg <<'EOF'
GRUB_DISTRIBUTOR="HadassaOS"
GRUB_TIMEOUT_STYLE=menu
GRUB_TIMEOUT=5
EOF

mkdir -p /etc/plymouth
cat >/etc/plymouth/plymouthd.conf <<'EOF'
[Daemon]
Theme=hadassaos
ShowDelay=0
EOF
mkdir -p /usr/share/plymouth
cat >/usr/share/plymouth/plymouthd.defaults <<'EOF'
[Daemon]
Theme=hadassaos
EOF
update-initramfs -u
# GRUB is regenerated by the installer on the physical target. Updating it
# inside Cubic would probe the host disks, not the ISO filesystem.

gtk-update-icon-cache -f -t /usr/share/icons/hicolor 2>/dev/null || true

systemctl enable gdm3
systemctl set-default graphical.target

# Finalize the live system without leaving build artifacts or the installer script.
find /etc/apt/sources.list.d -maxdepth 1 -type f \
    -name '*cubic-cdrom-disabled' -delete 2>/dev/null || true
aptq -y autoremove --purge
aptq clean
aptq autoclean
rm -rf /var/cache/apt/archives/partial
find /var/cache/apt/archives -maxdepth 1 -type f \
    -name '*.deb' -delete 2>/dev/null || true
find /var/log -maxdepth 1 -type f \( -name '*.gz' -o -name '*.old' -o -name '*.[0-9]' \) \
    -delete 2>/dev/null || true
journalctl --rotate --vacuum-time=1s 2>/dev/null || true
truncate -s 0 /etc/machine-id 2>/dev/null || true
truncate -s 0 /var/log/lastlog 2>/dev/null || true
truncate -s 0 /root/.bash_history 2>/dev/null || true
rm -f /tmp/hadassaos.sh /root/hadassaos.sh
rm -f /usr/sbin/policy-rc.d
rm -f /etc/needrestart/conf.d/hadassaos-cubic.conf
unset NEEDRESTART_MODE NEEDRESTART_SUSPEND NEEDRESTART_VERBOSITY RUNLEVEL
sync

echo 'HadassaOS desktop and Panel Windows Like are ready.'
