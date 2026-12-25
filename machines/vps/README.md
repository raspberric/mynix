# Server setup

Bumblebee is a laptop server. Its configuration is in [`bumblebee/`](bumblebee/)
and uses the `.#bumblebee` flake output. It boots with UEFI and systemd-boot,
uses wired DHCP, and stays awake with the lid closed. Disko defines the EFI and
ext4 root partitions.

- [INSTALLATION.md](INSTALLATION.md): Install or reinstall with `nixos-anywhere`.
  This erases the selected disk.
- [REBUILD.md](REBUILD.md): Build and deploy updates from the workstation with
  `nixos-rebuild`. This does not format or migrate disks.

## Access

OpenSSH accepts keys for `xpo` from [`authorized-keys.nix`](authorized-keys.nix).
Root SSH and SSH password authentication are disabled. `xpo` needs a password
for `sudo` and has root-equivalent access as a trusted Nix user. The password
hash stays in `/etc/nixos/secrets/xpo-password-hash`, outside Git and the Nix
store. Tailscale is enabled for private access.

## Scripts

| Flake package | Purpose |
| --- | --- |
| `vps-kexec-probe` | Checks the target over SSH for kexec prerequisites. It does not reboot the target. |
| `vps-facts` | Reads the target's firmware mode, disk IDs, and IPv4 settings over SSH. Use `--output` to select the host's `instance.nix`; the default is `machines/vps/instance.nix`. The script replaces the output and sets `deploymentReady = false` for review. |
| `vps-password-hash` | Prompts for the sudo password and creates a temporary password-hash file for `nixos-anywhere --extra-files`. Stopping the helper deletes it. |

## Hermes Agent

Hermes runs as the unprivileged `hermes` user. It uses the localhost-only
LiteLLM `free-coding` pool and a rootless, resource-limited Podman sandbox for
terminal calls. Neither service opens a public firewall port. The Hermes gateway
starts at boot and starts LiteLLM as a dependency.

Use `hermes` as `xpo` to open the CLI. Use `systemctl status hermes-agent` and
`journalctl -u hermes-agent` to check the gateway. Provider credentials belong
in `/etc/litellm/credentials.env`, outside the Nix configuration and Hermes state.
Sandboxes cannot access host projects unless you add a volume mount.
