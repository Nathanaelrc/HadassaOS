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
    calamares qml6-module-qtquick qt6-wayland \
    cups cups-browsed cups-filters cups-client system-config-printer \
    printer-driver-all printer-driver-cups-pdf \
    hplip hplip-gui hpijs-ppds \
    sane-airscan ipp-usb \

add-apt-repository -y universe

# HadassaOS installs with Calamares. Remove Ubiquity left by older builds of
# the same Cubic project.
mapfile -t ubiquity_packages < <(
    dpkg-query -W -f='${Package} ${db:Status-Status}\n' 'ubiquity*' 2>/dev/null |
        awk '$2 == "installed" { print $1 }'
)
if [ "${#ubiquity_packages[@]}" -gt 0 ]; then
    aptq purge "${ubiquity_packages[@]}"
fi
rm -rf /etc/ubiquity /usr/share/ubiquity
rm -f /etc/skel/Desktop/ubiquity.desktop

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
mkdir -p /usr/share/gnome-background-properties
{
    echo '<?xml version="1.0"?>'
    echo '<!DOCTYPE wallpapers SYSTEM "gnome-wp-list.dtd">'
    echo '<wallpapers>'
    for wp in /usr/share/backgrounds/hadassaos/*.png; do
        name="$(basename "$wp" .png)"
        printf '  <wallpaper deleted="false"><name>HadassaOS %s</name><filename>%s</filename><options>zoom</options></wallpaper>\n' \
            "${name#hadassaos-}" "$wp"
    done
    echo '</wallpapers>'
} >/usr/share/gnome-background-properties/hadassaos.xml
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
# Distribution identity shown in GNOME, GRUB, package tools and system
# settings. Cubic rewrites os-release when it generates the ISO, so the same
# helper also runs on every boot and inside the Calamares target.
cat >/usr/local/sbin/hadassaos-branding <<'EOF'
#!/bin/sh
cat >/usr/lib/os-release <<'OSR'
PRETTY_NAME="HadassaOS 26.04 LTS"
NAME="HadassaOS"
VERSION_ID="26.04"
VERSION="26.04.1 LTS (Resolute Raccoon)"
VERSION_CODENAME=resolute
ID=ubuntu
ID_LIKE=debian
HOME_URL="https://github.com/Nathanaelrc/HadassaOS"
DOCUMENTATION_URL="https://github.com/Nathanaelrc/HadassaOS"
SUPPORT_URL="https://github.com/Nathanaelrc/HadassaOS"
BUG_REPORT_URL="https://github.com/Nathanaelrc/HadassaOS/issues"
PRIVACY_POLICY_URL="https://www.ubuntu.com/legal/terms-and-policies/privacy-policy"
UBUNTU_CODENAME=resolute
LOGO=hadassaos-logo
OSR
ln -sf ../usr/lib/os-release /etc/os-release
cat >/etc/lsb-release <<'LSB'
DISTRIB_ID=HadassaOS
DISTRIB_RELEASE=26.04
DISTRIB_CODENAME=resolute
DISTRIB_DESCRIPTION="HadassaOS 26.04 LTS"
LSB
printf 'HadassaOS 26.04 LTS \\n \\l\n\n' >/etc/issue
printf 'HadassaOS 26.04 LTS\n' >/etc/issue.net
EOF
chmod 0755 /usr/local/sbin/hadassaos-branding
cat >/etc/systemd/system/hadassaos-branding.service <<'EOF'
[Unit]
Description=Apply HadassaOS distribution identity
DefaultDependencies=no
After=local-fs.target
Before=sysinit.target display-manager.service

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/hadassaos-branding

[Install]
WantedBy=sysinit.target
EOF
systemctl enable hadassaos-branding.service
/usr/local/sbin/hadassaos-branding

glib-compile-schemas "$EXTENSION_DIR/schemas"

mkdir -p /etc/dconf/profile /etc/dconf/db/local.d

cat >/etc/dconf/profile/user <<'EOF'
user-db:user
system-db:local
EOF

cat >/etc/dconf/profile/gdm <<'EOF'
user-db:user
system-db:gdm
file-db:/var/lib/gdm3/greeter-dconf-defaults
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

mkdir -p /usr/share/pixmaps /usr/share/icons/hicolor/256x256/apps
install -Dm644 "$HADASSA_DIR/assets/hadassaos-logo.png" \
    /usr/share/pixmaps/hadassaos-logo.png

# Calamares installer. The live medium is a stacked casper image whose
# minimal.squashfs is the complete HadassaOS system, so only that layer is
# copied to the target disk.
CALAMARES_DIR=/etc/calamares
CALAMARES_BRANDING="$CALAMARES_DIR/branding/hadassaos"
rm -rf "$CALAMARES_DIR"
install -d "$CALAMARES_DIR/modules" "$CALAMARES_BRANDING"
install -m644 "$HADASSA_DIR/assets/hadassaos-logo.png" "$CALAMARES_BRANDING/logo.png"
install -m644 "$HADASSA_DIR/assets/hadassaos-wordmark.png" "$CALAMARES_BRANDING/welcome.png"
install -m644 "$HADASSA_DIR/assets/wallpapers/hadassaos-montana.png" "$CALAMARES_BRANDING/slide.png"

cat >"$CALAMARES_DIR/settings.conf" <<'EOF'
---
modules-search: [ local ]

instances:
- id: hadassaos_target
  module: shellprocess
  config: shellprocess_hadassaos_target.conf

sequence:
- show:
  - welcome
  - locale
  - keyboard
  - partition
  - users
  - summary
- exec:
  - partition
  - mount
  - unpackfs
  - machineid
  - fstab
  - locale
  - keyboard
  - localecfg
  - luksbootkeyfile
  - shellprocess@hadassaos_target
  - users
  - networkcfg
  - hwclock
  - dracutlukscfg
  - dracut
  - grubcfg
  - bootloader
  - umount
- show:
  - finished

branding: hadassaos
prompt-install: true
dont-chroot: false
oem-setup: false
disable-cancel: false
disable-cancel-during-exec: true
hide-back-and-next-during-exec: true
quit-at-end: false
EOF

cat >"$CALAMARES_BRANDING/branding.desc" <<'EOF'
---
componentName: hadassaos
welcomeStyleCalamares: false
welcomeExpandingLogo: true
windowExpanding: normal
windowSize: 960px,640px
windowPlacement: center
sidebar: widget
navigation: widget

strings:
    productName: HadassaOS
    shortProductName: HadassaOS
    version: 26.04 LTS
    shortVersion: "26.04"
    versionedName: HadassaOS 26.04 LTS
    shortVersionedName: HadassaOS 26.04
    bootloaderEntryName: HadassaOS
    productUrl: https://github.com/Nathanaelrc/HadassaOS
    supportUrl: https://github.com/Nathanaelrc/HadassaOS/issues
    knownIssuesUrl: https://github.com/Nathanaelrc/HadassaOS/issues
    releaseNotesUrl: https://github.com/Nathanaelrc/HadassaOS

images:
    productLogo: "logo.png"
    productIcon: "logo.png"
    productWelcome: "welcome.png"

style:
    SidebarBackground: "#0F1B33"
    SidebarText: "#FFFFFF"
    SidebarTextCurrent: "#FFFFFF"
    SidebarBackgroundCurrent: "#0155FB"

slideshow: "show.qml"
slideshowAPI: 2
EOF

cat >"$CALAMARES_BRANDING/show.qml" <<'EOF'
import QtQuick 2.0
import calamares.slideshow 1.0

Presentation {
    id: presentation

    Timer {
        interval: 8000
        running: presentation.activatedInCalamares
        repeat: true
        onTriggered: presentation.goToNextSlide()
    }

    Slide {
        Image {
            anchors.fill: parent
            source: "slide.png"
            fillMode: Image.PreserveAspectCrop
        }
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 90
            color: "#B30F1B33"
            Text {
                anchors.centerIn: parent
                width: parent.width - 40
                color: "white"
                font.pixelSize: 20
                wrapMode: Text.WordWrap
                horizontalAlignment: Text.AlignHCenter
                text: "Bienvenido a HadassaOS. Estamos instalando tu sistema."
            }
        }
    }

    Slide {
        Image {
            anchors.fill: parent
            source: "slide.png"
            fillMode: Image.PreserveAspectCrop
        }
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 90
            color: "#B30F1B33"
            Text {
                anchors.centerIn: parent
                width: parent.width - 40
                color: "white"
                font.pixelSize: 20
                wrapMode: Text.WordWrap
                horizontalAlignment: Text.AlignHCenter
                text: "Brave, LibreOffice, Flathub e impresoras listos desde el primer inicio."
            }
        }
    }

    function onActivate() { presentation.currentSlide = 0; }
    function onLeave() { }
}
EOF

cat >"$CALAMARES_DIR/modules/welcome.conf" <<'EOF'
---
showSupportUrl: true
showKnownIssuesUrl: true
showReleaseNotesUrl: false
requirements:
    requiredStorage: 20
    requiredRam: 2.0
    internetCheckUrl: [ https://ubuntu.com, http://example.com ]
    check:
        - storage
        - ram
        - power
        - internet
        - root
    required:
        - storage
        - ram
        - root
geoip:
    style: "none"
EOF

cat >"$CALAMARES_DIR/modules/locale.conf" <<'EOF'
---
region: "America"
zone: "La_Paz"
localeGenPath: "/etc/locale.gen"
geoip:
    style: "xml"
    url: "https://geoip.ubuntu.com/lookup"
    selector: "TimeZone"
EOF

cat >"$CALAMARES_DIR/modules/keyboard.conf" <<'EOF'
---
xOrgConfFileName: "/etc/X11/xorg.conf.d/00-keyboard.conf"
convertedKeymapPath: "/lib/kbd/keymaps/xkb"
writeEtcDefaultKeyboard: true
EOF

cat >"$CALAMARES_DIR/modules/partition.conf" <<'EOF'
---
efiSystemPartition: "/boot/efi"
efi:
    recommendedSize: 512MiB
    minimumSize: 300MiB
    label: "EFI"
userSwapChoices:
    - none
    - file
initialSwapChoice: file
drawNestedPartitions: true
alwaysShowPartitionLabels: true
defaultFileSystemType: "ext4"
availableFileSystemTypes: ["ext4", "btrfs", "xfs"]
enableLuksAutomatedPartitioning: true
luksGeneration: luks1
showNotEncryptedBootMessage: false
partitionLayout:
    - name: "hadassaos"
      filesystem: unknown
      mountPoint: "/"
      size: 100%
EOF

cat >"$CALAMARES_DIR/modules/unpackfs.conf" <<'EOF'
---
unpack:
    - source: "/cdrom/casper/minimal.squashfs"
      sourcefs: "squashfs"
      destination: ""
EOF

cat >"$CALAMARES_DIR/modules/mount.conf" <<'EOF'
---
extraMounts:
    - device: proc
      fs: proc
      mountPoint: /proc
    - device: sys
      fs: sysfs
      mountPoint: /sys
    - device: /dev
      mountPoint: /dev
      options: [ bind ]
    - device: tmpfs
      fs: tmpfs
      mountPoint: /run
    - device: /run/udev
      mountPoint: /run/udev
      options: [ bind ]
    - device: efivarfs
      fs: efivarfs
      mountPoint: /sys/firmware/efi/efivars
      efi: true
mountOptions:
    - filesystem: default
      options: [ defaults ]
    - filesystem: efi
      options: [ defaults, umask=0077 ]
    - filesystem: btrfs
      options: [ defaults, noatime ]
      ssdOptions: [ discard=async ]
    - filesystem: ext4
      options: [ defaults ]
EOF

cat >"$CALAMARES_DIR/modules/fstab.conf" <<'EOF'
---
crypttabOptions: luks,keyscript=/bin/cat
EOF

cat >"$CALAMARES_DIR/modules/machineid.conf" <<'EOF'
---
systemd: true
systemd-style: uuid
dbus: true
dbus-symlink: true
EOF

cat >"$CALAMARES_DIR/modules/users.conf" <<'EOF'
---
defaultGroups:
    - adm
    - cdrom
    - dip
    - lpadmin
    - plugdev
    - name: sambashare
      must_exist: false
      system: true
    - sudo
sudoersGroup: sudo
sudoersConfigureWithGroup: false
setRootPassword: false
doReusePassword: false
doAutologin: false
passwordRequirements:
    minLength: 4
    maxLength: -1
allowWeakPasswords: true
allowWeakPasswordsDefault: false
user:
    shell: /bin/bash
    forbidden_names: [ root, hadassa ]
hostname:
    location: EtcFile
    writeHostsFile: true
    template: "${first}-hadassaos"
    forbidden_names: [ localhost ]
EOF

# Remove the live installer from the copied system before user homes are
# created from /etc/skel.
cat >"$CALAMARES_DIR/modules/shellprocess_hadassaos_target.conf" <<'EOF'
---
dontChroot: false
timeout: 900
script:
    - "-rm -f /etc/skel/Desktop/HadassaOS-Instalar.desktop /usr/share/applications/hadassaos-installer.desktop /usr/local/bin/hadassaos-installer /etc/xdg/autostart/hadassaos-installer.desktop /etc/systemd/user/ubuntu-desktop-installer.service"
    - "-systemctl disable hadassaos-live-setup.service"
    - "-rm -f /etc/systemd/system/hadassaos-live-setup.service /usr/local/sbin/hadassaos-live-setup"
    - "/usr/local/sbin/hadassaos-branding"
    - "-env DEBIAN_FRONTEND=noninteractive apt-get -y purge calamares calamares-data"
    - "-env DEBIAN_FRONTEND=noninteractive apt-get -y autoremove --purge"
    - "-rm -rf /etc/calamares"
EOF

cat >"$CALAMARES_DIR/modules/dracut.conf" <<'EOF'
---
options: [ "-f", "--regenerate-all" ]
EOF

cat >"$CALAMARES_DIR/modules/grubcfg.conf" <<'EOF'
---
overwrite: false
keep_distributor: false
defaults:
    GRUB_TIMEOUT: 5
    GRUB_TIMEOUT_STYLE: "menu"
    GRUB_ENABLE_CRYPTODISK: true
EOF

# Ubuntu's signed shim and GRUB look for their configuration in EFI/ubuntu.
cat >"$CALAMARES_DIR/modules/bootloader.conf" <<'EOF'
---
efiBootLoader: "grub"
kernelSearchPath: "/usr/lib/modules"
kernelPattern: "^vmlinuz.*"
grubInstall: "grub-install"
grubMkconfig: "grub-mkconfig"
grubCfg: "/boot/grub/grub.cfg"
grubProbe: "grub-probe"
efiBootMgr: "efibootmgr"
efiBootloaderId: "ubuntu"
installEFIFallback: true
EOF

cat >"$CALAMARES_DIR/modules/finished.conf" <<'EOF'
---
restartNowMode: user-checked
restartNowCommand: "systemctl -i reboot"
EOF

# Calamares needs root. GNOME runs on Wayland, so pass the session socket by
# absolute path; the live overlay can also hide this layer's ld.so.cache.
cat >/usr/local/bin/hadassaos-installer <<'EOF'
#!/bin/sh
if [ "${1:-}" = "--live-autostart" ]; then
    shift
    grep -qw 'boot=casper' /proc/cmdline || exit 0
fi
if [ "$(id -u)" -ne 0 ]; then
    if [ -n "$WAYLAND_DISPLAY" ] && [ -n "$XDG_RUNTIME_DIR" ]; then
        case "$WAYLAND_DISPLAY" in
            /*) ;;
            *) WAYLAND_DISPLAY="$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY" ;;
        esac
    fi
    exec sudo -n env \
        WAYLAND_DISPLAY="$WAYLAND_DISPLAY" \
        DISPLAY="$DISPLAY" \
        XAUTHORITY="$XAUTHORITY" \
        LANG="${LANG:-es_ES.UTF-8}" \
        LANGUAGE="${LANGUAGE:-es_ES:es}" \
        "$0" "$@"
fi
ldconfig
if [ -n "$WAYLAND_DISPLAY" ]; then
    export QT_QPA_PLATFORM='wayland;xcb'
fi
export XDG_RUNTIME_DIR=/run/user/0
mkdir -p "$XDG_RUNTIME_DIR"
chmod 0700 "$XDG_RUNTIME_DIR"
exec calamares -D6 "$@"
EOF
chmod 0755 /usr/local/bin/hadassaos-installer

cat >/usr/share/applications/hadassaos-installer.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=Instalar HadassaOS
Comment=Instalar HadassaOS en este equipo
Exec=/usr/local/bin/hadassaos-installer
Icon=hadassaos-logo
Terminal=false
StartupNotify=true
Categories=System;
Keywords=installer;instalar;calamares;
EOF

mkdir -p /etc/skel/Desktop
install -m755 /usr/share/applications/hadassaos-installer.desktop \
    /etc/skel/Desktop/HadassaOS-Instalar.desktop

# Live session: open Calamares at login and retire Ubuntu's installer, which
# ships in the stock live layer stacked above this system.
mkdir -p /etc/xdg/autostart /etc/systemd/user
cat >/etc/xdg/autostart/hadassaos-installer.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=Instalar HadassaOS
Exec=/usr/local/bin/hadassaos-installer --live-autostart
Icon=hadassaos-logo
NoDisplay=true
X-GNOME-Autostart-Delay=2
EOF
ln -sf /dev/null /etc/systemd/user/ubuntu-desktop-installer.service
cat >/usr/local/sbin/hadassaos-live-setup <<'EOF'
#!/bin/sh
rm -f /var/lib/snapd/desktop/applications/ubuntu-desktop-bootstrap_*.desktop
systemctl --no-block stop snap.ubuntu-desktop-bootstrap.subiquity-server.service 2>/dev/null || true
exit 0
EOF
chmod 0755 /usr/local/sbin/hadassaos-live-setup
cat >/etc/systemd/system/hadassaos-live-setup.service <<'EOF'
[Unit]
Description=Prepare the HadassaOS live session
ConditionKernelCommandLine=boot=casper
After=local-fs.target snapd.seeded.service
Before=display-manager.service

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/hadassaos-live-setup

[Install]
WantedBy=multi-user.target
EOF
systemctl enable hadassaos-live-setup.service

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

# GRUB only drops the "GNU/Linux" suffix for names it knows.
sed -i 's/^GRUB_DISTRIBUTOR=.*/GRUB_DISTRIBUTOR="HadassaOS"/' /etc/default/grub
sed -i 's/^    Ubuntu|\*GNU\/Linux)$/    Ubuntu|HadassaOS|*GNU\/Linux)/' /etc/grub.d/10_linux

# Boot splash: Ubuntu's bgrt two-step theme (firmware logo, spinner) with the
# HadassaOS logo as fallback and the HadassaOS wordmark instead of Ubuntu's.
# The live ISO initrd carries the same artwork.
for plymouth_art in bgrt-fallback watermark; do
    dpkg-divert --quiet --local --rename \
        --divert "/usr/share/plymouth/themes/spinner/$plymouth_art.png.ubuntu" \
        --add "/usr/share/plymouth/themes/spinner/$plymouth_art.png"
done
install -m644 "$HADASSA_DIR/assets/boot/plymouth-logo.png" \
    /usr/share/plymouth/themes/spinner/bgrt-fallback.png
install -m644 "$HADASSA_DIR/assets/boot/plymouth-watermark.png" \
    /usr/share/plymouth/themes/spinner/watermark.png
mkdir -p /etc/plymouth
cat >/etc/plymouth/plymouthd.conf <<'EOF'
[Daemon]
Theme=bgrt
ShowDelay=0
EOF
mkdir -p /usr/share/plymouth
cat >/usr/share/plymouth/plymouthd.defaults <<'EOF'
[Daemon]
Theme=bgrt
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
rm -rf "$PANEL_DIR" "$HADASSA_DIR"
sync

echo 'HadassaOS desktop and Panel Windows Like are ready.'
