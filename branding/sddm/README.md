# SDDM theme (`sddm/zeeos/`)

![ZeeOS SDDM layout, dark and light](zeeos/preview.png)

QML-only login theme (Qt 6, English only). Installs to `/usr/share/sddm/themes/zeeos/`; `build/` sets
`Current=zeeos` when `metadata.desktop` exists. Accent `#3D7AE0`. It reads the installed ZeeOS wallpaper
(`/usr/share/wallpapers/ZeeOS`, light and dark) and logo (`/usr/share/pixmaps/zeeos-logo.svg`) by path.
Set `mode=dark|light|auto` in `theme.conf`. With no users on the system it shows a username field instead
of account chips.

`preview.png` is a layout schematic from `src/preview.py`, not a screenshot. Wizard page icons for P6-5
are a follow-up. Not yet run in a real greeter: that needs the image boot test.
