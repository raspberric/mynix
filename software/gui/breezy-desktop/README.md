# Breezy Desktop on the laptop

The laptop imports `software/gui/breezy-desktop/breezy-desktop.nix`, which installs Breezy
Desktop 2.12.4, its matching XR driver and vendor libraries, USB access rules,
and the GNOME extension. The extension supports GNOME 46–51. This package is
currently pinned to the upstream x86_64 release archives.

The VITURE positional-tracking SDK and its matching OpenCV 4.2 libraries are
included. All ELF dependencies must resolve during packaging; missing
dependencies are not ignored.

## Activate

1. Rebuild and switch to the `nixos` flake configuration:

   ```sh
   sudo nixos-rebuild switch --flake path:/home/xpo/config#nixos
   ```

   The `path:` reference includes the new files before they have been staged.
2. Log out of GNOME and log back into the Wayland session.
3. If Breezy is not enabled already, run:

   ```sh
   gnome-extensions enable breezydesktop@xronlinux.com
   ```

4. Connect the glasses directly to a USB-C port with DisplayPort Alt Mode.
5. In GNOME Settings → Displays, select **Join Displays**.
6. Launch **Breezy Desktop** from the application menu, or run `breezydesktop`.
   Enable its XR effect and add virtual monitors through the app.

The app also opens without glasses and shows the disconnected-device screen.

The driver starts with the graphical session. Its first start creates
`$XDG_CONFIG_HOME/xr_driver/config.ini` (normally `~/.config/xr_driver/config.ini`)
with desktop tracking enabled instead of mouse emulation. Existing configuration
is preserved, and settings remain editable in the app.

The service waits for a nonzero-MAC network interface usable by upstream's
hardware-ID lookup (normally Wi-Fi with an IPv4 address). It retries every five
seconds while waiting, because starting the driver too early permanently caches
a failed lookup and prevents license loading until the driver is restarted.

Default shortcuts:

- Recenter: **Ctrl+Super+Space**.
- Toggle XR effect: **Ctrl+Super+Backslash**.
- Toggle follow mode: **Ctrl+Super+0**.

Productivity licensing is managed by upstream in the app. Positional/6DoF tracking
requires its Productivity Pro entitlement after the trial.

## Troubleshooting

```sh
systemctl --user status xr-driver
journalctl --user -u xr-driver -b
gnome-extensions info breezydesktop@xronlinux.com
```

Driver logs are in `~/.local/state/xr_driver/driver.log` unless `XDG_STATE_HOME`
is set. UI logs are in `~/.local/state/breezy_gnome/logs/ui/`.

After changing USB rules, unplug and reconnect the glasses. If there is no image
even with the XR effect disabled, check the USB-C port's video support and cable
before troubleshooting tracking.

If Breezy shows no connected glasses and the driver repeatedly exits, check
`~/.local/state/xr_driver/driver.log`. For Luma Ultra, **Cannot open device**,
**jcx start failed**, and a segmentation fault can indicate missing USB access.
Video output can still work when the tracking SDK cannot access the USB device.

The package patches VITURE's add-only USB rule to also grant `uaccess` on later
device events. Otherwise, the current tag can disappear and access may not
transfer from GDM to the logged-in user. After rebuilding, reconnect the glasses
while logged in and run `systemctl --user restart xr-driver`. Reconnecting while
logged in can also temporarily restore access before rebuilding.

If the app says **No license found** and the driver log says **No hardwareId
found**, connect to Wi-Fi and restart the driver:

```sh
systemctl --user restart xr-driver
```

Then close and reopen Breezy Desktop so it requests its productivity trial
features again. No verification token is needed for the initial trial.

## Updating

Update the version and both release-archive hashes in `package.nix` together.
Check the new extension metadata, nested archive layout, SDK dependencies, and
the upstream strings patched during installation before rebuilding.
