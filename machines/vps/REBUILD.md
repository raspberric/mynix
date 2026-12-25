# Rebuild Bumblebee from the workstation

Run these commands from the repository root after [installation](INSTALLATION.md).
The `.#bumblebee` output selects Bumblebee. Build on the workstation and deploy over
SSH as `xpo`. The server must already trust `xpo` as a Nix user. Use the `xpo`
password when prompted for remote `sudo`; root SSH is disabled.

## Build, preview, and deploy

Set the server address and SSH key, then build and preview the activation:

```sh
export SERVER_IPV4="YOUR_SERVER_IPV4"
export SSH_KEY="$HOME/.ssh/id_ed25519"
export NIX_SSHOPTS="-i $SSH_KEY -o IdentitiesOnly=yes"

nixos-rebuild build --flake .#bumblebee
nixos-rebuild dry-activate \
  --flake .#bumblebee \
  --target-host "xpo@$SERVER_IPV4" \
  --ask-sudo-password
```

If the build and preview pass, activate the new configuration:

```sh
nixos-rebuild switch \
  --flake .#bumblebee \
  --target-host "xpo@$SERVER_IPV4" \
  --ask-sudo-password
```

Open a fresh SSH session and run `systemctl --failed` on the server.

## Bootloader or network changes

Keep physical or console access available. Use `boot` instead of `switch` to
make the configuration take effect on the next boot:

```sh
nixos-rebuild boot \
  --flake .#bumblebee \
  --target-host "xpo@$SERVER_IPV4" \
  --ask-sudo-password
```

Reboot when ready, then check SSH again. If the new generation fails, use the
console to select the previous generation from the boot menu.

## What not to rerun

Keep the reviewed `bumblebee/instance.nix`, generated hardware configuration,
and installed sudo password hash. Do not rerun `vps-facts`, the password helper,
or `nixos-anywhere` for routine updates. A rebuild does not run Disko, and changes
to `disk-config.nix` do not migrate the disk.
