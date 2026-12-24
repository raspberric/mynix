# VPS

This configuration has two separate workflows:

- For routine updates, use `nixos-rebuild` from the workstation or on the VPS.
- For a new installation or a reinstall, use `nixos-anywhere`. This erases the
  target disk. See [Install or Reinstall NixOS](#install-or-reinstall-nixos).

`machines/vps/instance.nix` contains reviewed machine facts and must remain
committed with `deploymentReady = true` after installation. SSH public keys live
in `machines/vps/authorized-keys.nix`. Password hashes never enter Git or the
Nix store.

Run workstation commands from the repository root unless stated otherwise.

## Rebuild From Workstation

This is the preferred routine for a small VPS: configuration builds locally,
then its closure is copied and activated remotely. Root SSH remains disabled;
activation uses `xpo` and asks for the sudo password.

The VPS config makes `xpo` a trusted Nix user so it can import custom paths
built on the workstation. Nix trusted users have root-equivalent control through
the daemon; this is appropriate only because `xpo` is the sole administrator.

From the workstation repository:

```bash
export SERVER_IPV4="YOUR_SERVER_IPV4"
export SSH_KEY="$HOME/.ssh/id_ed25519"
export NIX_SSHOPTS="-i $SSH_KEY -o IdentitiesOnly=yes"

nixos-rebuild build --flake .#vps

nixos-rebuild dry-activate \
  --flake .#vps \
  --target-host "xpo@$SERVER_IPV4" \
  --ask-sudo-password

nixos-rebuild switch \
  --flake .#vps \
  --target-host "xpo@$SERVER_IPV4" \
  --ask-sudo-password
```

For bootloader or network changes, keep provider console access open and use
`nixos-rebuild boot` instead of `switch`, then reboot deliberately.

The password hash already exists on the VPS. Do not run the password helper or
pass `--extra-files` again for normal rebuilds.

An existing VPS that predates the trusted-user setting must apply it once from
inside VPS before workstation pushes can succeed:

```bash
cd "$HOME/config"
git pull --ff-only
sudo nixos-rebuild switch --flake .#vps
```

## Rebuild On The VPS

The repository is public, but nixos-anywhere installs only the built system, not
the source checkout. Connect from the workstation:

```bash
ssh -i "$SSH_KEY" "xpo@$SERVER_IPV4"
```

Then clone the repository inside VPS:

```bash
git clone https://github.com/raspberric/mynix.git "$HOME/config"
cd "$HOME/config"
```

For each later update, push the reviewed commit from the workstation, then run
inside VPS:

```bash
cd "$HOME/config"
git pull --ff-only

nixos-rebuild build --flake .#vps
nixos-rebuild dry-activate --flake .#vps --sudo
nixos-rebuild switch --flake .#vps --sudo
```

Do not rerun `vps-facts`: committed `instance.nix` is the machine definition,
not data to regenerate during updates.

## Rebuild Safety

Both rebuild methods evaluate the same `nixosConfigurations.vps` and produce the
same result when they use the same commit and `flake.lock`.

Normal `nixos-rebuild` does not format or repartition disks. Disko is destructive
only when invoked explicitly, including through the initial nixos-anywhere Disko
phase. Changing `disk-config.nix` alone also does not migrate an existing disk.

Never use `nixos-anywhere` for routine updates.

## Hermes Agent

The VPS runs Hermes as the unprivileged `hermes` system user. It uses the
localhost-only LiteLLM `free-coding` pool and runs every terminal tool call in
a rootless, resource-limited Podman sandbox. Neither Hermes nor LiteLLM opens
a public firewall port.

After deploying the configuration, connect over SSH as `xpo` and use the
shared CLI state directly:

```bash
hermes
```

The gateway starts at boot. Starting it also starts its required LiteLLM
dependency:

```bash
sudo systemctl start hermes-agent
sudo systemctl stop hermes-agent
sudo systemctl restart hermes-agent
sudo systemctl status hermes-agent
sudo journalctl -u hermes-agent -f
```

Keep provider credentials in `/etc/litellm/credentials.env`; do not add them
to the Nix configuration or Hermes state. Confirm the sandbox runtime after
starting Hermes:

```bash
sudo -u hermes env XDG_RUNTIME_DIR=/run/hermes-agent podman info
```

Hermes sandbox containers are deliberately isolated from host project
directories. To let an agent work on a repository, clone it from within the
Hermes session or add an explicit, reviewed volume mount to the Hermes service
configuration.

## Install or Reinstall NixOS

**Warning: This procedure erases all data on the selected disk.**

### 1. Connect To Temporary Linux

Create an `x86_64` VPS with at least 2 GiB RAM and a temporary Ubuntu
installation. Record its exact IPv4 address, prefix length, and gateway from the
provider panel.

Use one local SSH key pair for temporary root access and final `xpo` access:

```bash
export SERVER_IPV4="YOUR_SERVER_IPV4"
export SSH_KEY="$HOME/.ssh/id_ed25519"
```

If the provider initially provides only a root password, install the public key once:

```bash
ssh-copy-id -i "$SSH_KEY.pub" "root@$SERVER_IPV4"
```

Confirm key-based access:

```bash
ssh -i "$SSH_KEY" "root@$SERVER_IPV4"
```

Exit that SSH session before continuing with workstation commands.

### 2. Check Kexec Support

The temporary Linux system normally boots the nixos-anywhere installer with
`kexec`. Run the non-destructive preflight from the workstation:

```bash
nix run .#vps-kexec-probe -- \
  -i "$SSH_KEY" \
  "root@$SERVER_IPV4"
```

If Ubuntu fails, boot the provider’s rescue mode and rerun the probe. Rescue mode is
not required when temporary Ubuntu passes.

### 3. Generate `instance.nix`

Collect initial firmware, disk, and network observations over SSH:

```bash
nix run .#vps-facts -- \
  -i "$SSH_KEY" \
  "root@$SERVER_IPV4"
```

This replaces `machines/vps/instance.nix` and writes
`deploymentReady = false`. It is an initial provisioning helper, not part of
routine rebuilds.

If multiple physical disks exist, select one explicitly:

```bash
nix run .#vps-facts -- \
  --disk /dev/disk/by-id/WHOLE_DISK_ID \
  -i "$SSH_KEY" \
  "root@$SERVER_IPV4"
```

### 4. Review Destructive Values

Review `machines/vps/instance.nix` manually:

- Confirm `disk` is the intended whole-disk `/dev/disk/by-id/...` path.
- Confirm `bootMode` is `bios` or `uefi`.
- Confirm `interface` is the default network interface.
- Replace observed IPv4 values with exact provider panel values when they differ.
- Confirm your public key exists in `machines/vps/authorized-keys.nix`.

Verify the selected disk against the temporary host:

```bash
DISK="$(nix eval --raw --expr '(import ./machines/vps/instance.nix).disk')"
ssh -i "$SSH_KEY" "root@$SERVER_IPV4" \
  "readlink -f '$DISK'; lsblk -dn -o NAME,PATH,SIZE,TYPE,MODEL,SERIAL '$DISK'"
```

The result must have `TYPE` equal to `disk`, match the expected VPS disk,
and not end in `-partN`.

Set `deploymentReady = true` only after every value is verified. Commit and push
the reviewed configuration before installation so the VPS can later clone the
same source. Public IP addresses and SSH public keys are not secrets.

### 5. Prepare Sudo Password

The final SSH service accepts keys only. User `xpo` still needs a password for
`sudo`. In terminal 1 on the workstation, run:

```bash
nix run .#vps-password-hash
```

The helper creates a protected temporary tree, prints an `export secret_dir=...`
command, and waits. Leave it running.

In terminal 2, copy the printed export and restore the other variables:

```bash
export secret_dir="/tmp/PATH_PRINTED_BY_SCRIPT"
export SERVER_IPV4="YOUR_SERVER_IPV4"
export SSH_KEY="$HOME/.ssh/id_ed25519"
```

### 6. Validate And Install

From terminal 2:

```bash
nix flake check
nix build .#nixosConfigurations.vps.config.system.build.toplevel
```

Both commands must pass. Keep provider console or rescue access available, then
run the destructive installation:

```bash
nix run .#nixos-anywhere -- \
  --flake .#vps \
  --target-host "root@$SERVER_IPV4" \
  -i "$SSH_KEY" \
  --extra-files "$secret_dir"
```

This erases the selected disk, installs the bootloader and NixOS, then reboots.

### 7. Verify NixOS

Through the provider console, display the new server fingerprints:

```bash
for key in /etc/ssh/ssh_host_*_key.pub; do
  ssh-keygen -E sha256 -lf "$key"
done
```

On the workstation, remove the obsolete temporary-OS host key and connect:

```bash
ssh-keygen -R "$SERVER_IPV4"
ssh -i "$SSH_KEY" "xpo@$SERVER_IPV4"
```

Compare the fingerprint before accepting it. Then run these checks inside VPS:

```bash
sudo --validate
sudo test -s /etc/nixos/secrets/xpo-password-hash
sudo stat -c '%U:%G %a %n' /etc/nixos/secrets/xpo-password-hash
systemctl --failed
ip -4 address
ip -4 route
getent ahostsv4 cache.nixos.org
findmnt /
findmnt /boot
df -h
```

Expected secret ownership and mode are `root:root 600`. Enroll Tailscale with
`sudo tailscale up`, then verify one more fresh SSH login.

After successful installation, return to terminal 1 and press `Ctrl+C`. The
password helper deletes its temporary secret tree.

## Post-Install Hardening

After verifying NixOS firewall and SSH, optionally assign a provider firewall as
an external defense-in-depth layer:

- Allow TCP port `22` for SSH.
- Allow ICMP for diagnostics.
- Optionally allow UDP port `41641` for direct Tailscale connections.
- Drop other unsolicited inbound traffic.

Keep provider console access open while applying provider firewall rules, then
verify another SSH connection. Tailscale can use DERP relays without UDP 41641.

## Recovery And Maintenance

- Boot the provider’s rescue mode if normal SSH fails.
- Keep `/etc/nixos/secrets/xpo-password-hash`; every activation reads it.
- A manual `passwd` change is overwritten on the next activation unless this
  hash file is updated too.
- Keep reviewed source pushed off-host and back up application data separately.
- Update `flake.lock` on a trusted machine, build successfully, then deploy.
- Do not enable blind automatic flake updates on VPS.
- Provider snapshots are short-term rollback aids, not durable backups.
