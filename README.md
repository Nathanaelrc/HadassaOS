# HadassaOS

HadassaOS is an Ubuntu 26.04 GNOME distribution with:

- a bottom Windows-style taskbar;
- GNOME 50 compatible;
- Brave as the default browser;
- GNOME Software with APT and Flatpak;
- Flathub enabled;
- Papirus icons;
- NVIDIA drivers optional;
- Snap optional and not preinstalled;
- eight custom wallpapers (listed in Settings → Background) and the HadassaOS "montaña" logo; alternative logo styles live in `assets/logos/`.

## Build

The custom project is built with [Cubic](https://launchpad.net/~cubic-wizard/+archive/ubuntu/experimental).

Inside the Cubic terminal:

```bash
apt-get update
apt-get install -y curl
curl -fLo /tmp/hadassaos.sh \
  https://raw.githubusercontent.com/Nathanaelrc/HadassaOS/main/scripts/hadassaos.sh
bash /tmp/hadassaos.sh
```

## Base

- Ubuntu 26.04.1 LTS Server AMD64.
- GNOME Desktop Minimal.
- Graphical GDM login.
- NVIDIA proprietary driver remains optional.

## Custom assets

Branding and wallpapers are stored in `assets/`.

## Final cleanup

The installer script removes its temporary copy, the Cubic CD-ROM source,
APT cache residue and build logs. It does not create a customization script
inside `/home` or `/etc/skel`; normal users only receive the final desktop
configuration.

## Releases

Generated ISO files are published under GitHub Releases instead of being committed
to the repository, because ISO images are large binary artifacts.
