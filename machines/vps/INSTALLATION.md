# Install NixOS with nixos-anywhere

Run workstation commands from the repository root. Use the `nixos-anywhere`
package pinned by this flake. The commands install Bumblebee, the only server
currently managed here. The VPS notes describe what to change for a future host.

> **Data loss:** Disko erases the selected disk. Back up your data and keep
> physical access or a provider console available until the new system works.

## 1. Connect and check the target

Set these variables on the workstation. Replace the sample address and SSH user:

```sh
export SERVER_IPV4=192.168.0.42
export SSH_KEY="$HOME/.ssh/id_ed25519"
export SETUP_HOST="user@$SERVER_IPV4"
```

Confirm that your public key is in [`authorized-keys.nix`](authorized-keys.nix)
for final `xpo` access. The temporary Linux system must also allow this key, but
it can use a different account. Use `root` or an account with password-free sudo.

### Bumblebee laptop

Use wired Ethernet. Reserve the IP address for the Ethernet MAC address on the
router so you can reconnect after kexec and reboot. Check the address again if
SSH stops responding. Boot in UEFI mode. The laptop must allow the kexec
installer to start and the configured systemd-boot loader to run; check Secure
Boot before proceeding.

### VPS (including Contabo)

Start with a temporary Linux system such as Ubuntu. Use a VM, not a container,
and provision at least 2 GiB of RAM. Record the assigned IPv4 address, prefix
and gateway from the provider. Use `root@$SERVER_IPV4` for `SETUP_HOST` if the
provider gives you root access. Install your SSH public key in the temporary OS
if necessary. Keep the provider console or rescue system available.

There is no VPS flake target yet. Add one with its own disk, boot and network
settings before following this guide for a VPS. Do not run the `.#bumblebee`
commands on a VPS.

### Preflight (both targets)

```sh
ssh -i "$SSH_KEY" "$SETUP_HOST" exit
nix run .#vps-kexec-probe -- -i "$SSH_KEY" "$SETUP_HOST"
```

The probe checks prerequisites, including 1.5 GiB of physical RAM and kexec
support. A pass does not guarantee that the installer will boot. If kexec is
not available, boot Bumblebee from a NixOS installer USB, or use the VPS
provider's rescue system and run the probe again. An installer must have SSH
access and the correct public key before you can continue.

## 2. Check the disk and network

```sh
nix run .#vps-facts -- \
  --output machines/vps/bumblebee/instance.nix -i "$SSH_KEY" "$SETUP_HOST"
```

This replaces the selected file and sets `deploymentReady = false`. If there
are multiple disks, rerun with `--disk /dev/disk/by-id/WHOLE_DISK_ID` before the
SSH arguments. Check the selected ID on the target:

```sh
DISK=$(nix eval --raw --file machines/vps/bumblebee/instance.nix disk)
ssh -i "$SSH_KEY" "$SETUP_HOST" \
  "readlink -f '$DISK'; lsblk -dn -o NAME,PATH,SIZE,TYPE,MODEL,SERIAL '$DISK'"
```

The path must identify the intended whole disk, not a `-partN` link, and
`TYPE` must be `disk`. Check it again from the installer before erasing it.

### Bumblebee laptop

Verify `bootMode = "uefi"`. Bumblebee uses DHCP, so the IPv4 fields are
observations, not static settings. Check that the Ethernet interface and the
router's reservation are correct. Disko makes a 512 MiB EFI system partition
mounted at `/boot` and an ext4 root partition. systemd-boot writes UEFI boot
entries.

### VPS (including Contabo)

Verify the interface, IP address, prefix and gateway against the provider's
values. When the provider requires static IPv4, disable DHCP, set the address and
prefix on that interface, and use the provider's gateway. Use resolvers that the
VM can reach. Check the interface name in the installer as well as the temporary
OS. A static configuration for the installed system does not supply network
access to the installer.

The old Contabo setup imported the NixOS `profiles/qemu-guest.nix` module for
its virtual hardware; it did not use a generated `hardware-configuration.nix`.
Use this profile only for a compatible QEMU VM. Keep the Disko layout and
bootloader settings consistent with the VM's actual boot mode:

| Boot mode | Disko | GRUB |
| --- | --- | --- |
| BIOS | Add a BIOS boot partition (`EF02` on GPT). | Install to the whole disk in `instance.nix`. |
| UEFI | Add a FAT EFI system partition (`EF00`) at `/boot`. | Use `devices = ["nodev"]`, `efiSupport = true`, and `efiInstallAsRemovable = true` for the EFI fallback path. Keep `efi.canTouchEfiVariables = false` as in the old Contabo setup. |

The old GRUB setup kept up to 10 boot entries (`configurationLimit = 10`).
Do not copy the VPS bootloader or static network settings to Bumblebee.

## 3. Boot the temporary installer

Kexec interrupts the temporary Linux system, but this phase does not run Disko.
It should leave the target in the installer for the remaining steps.

### Bumblebee laptop: generate hardware configuration

```sh
nix run .#nixos-anywhere -- \
  --flake .#bumblebee --target-host "$SETUP_HOST" -i "$SSH_KEY" \
  --phases kexec --generate-hardware-config nixos-generate-config \
  machines/vps/bumblebee/hardware-configuration.nix
```

Before Disko runs, `nixos-anywhere` runs `nixos-generate-config` over SSH on
Bumblebee's temporary installer. It saves the output to
`machines/vps/bumblebee/hardware-configuration.nix` in the workstation's repo.
The workstation imports this file when it builds `.#bumblebee` in step 4.

Check that the generated file does not duplicate file systems managed by Disko.
`nixos-anywhere` marks the new file as intent-to-add so the Git flake can see it.
If you booted a NixOS installer USB instead, use its `root` SSH account as
`SETUP_HOST` and run the same command; nixos-anywhere skips kexec when it detects
the installer.

### VPS: use the guest profile

Use the VPS's own flake target and keep `--phases kexec`. If the guest profile
covers the VM's hardware, omit `--generate-hardware-config` and its arguments.

### Check installer access (both targets)

```sh
ssh -i "$SSH_KEY" "root@$SERVER_IPV4" \
  "grep -Eq '^VARIANT_ID=(installer|\"installer\")$' /etc/os-release && lsblk -dn -o NAME,PATH,SIZE,TYPE,MODEL,SERIAL '$DISK'"
```

Update `SERVER_IPV4` if the address changed. The standard kexec installer
normally reuses the old system's SSH host keys, so keep the trusted entry in
`known_hosts`. A USB installer can present a different key. If SSH reports a
new or changed key, verify it through a trusted console before accepting it
or replacing an existing entry. Do not proceed until the SSH check confirms
both the installer and the target disk.

## 4. Prepare the password and build

Set `deploymentReady = true` in the selected `instance.nix` only after you
verify the values and the intended output. In a second workstation terminal,
run `nix run .#vps-password-hash` and leave it running. Copy its printed
`export secret_dir=...` command into the first terminal. The helper keeps the
`xpo` sudo password hash outside Git and the Nix store.

```sh
nix build --no-link .#nixosConfigurations.bumblebee.config.system.build.toplevel
nix build --no-link .#nixosConfigurations.bumblebee.config.system.build.diskoScript
```

Both builds must pass. You can also test the layout in a local VM:

```sh
nix run .#nixos-anywhere -- --flake .#bumblebee --vm-test
```

A VM test does not check the actual disk, target hardware or provider network.

## 5. Install NixOS

> **Disk erase:** Check that the target is still the temporary installer and
> that the build selects the disk checked in step 3. The next command formats
> that disk, installs NixOS, and reboots.

```sh
nix run .#nixos-anywhere -- \
  --flake .#bumblebee --target-host "root@$SERVER_IPV4" -i "$SSH_KEY" \
  --build-on local --phases disko,install,reboot \
  --copy-host-keys --extra-files "$secret_dir"
```

`--copy-host-keys` preserves the verified installer's SSH server identity in
NixOS. It does not copy your workstation's private key or authorize user logins.

## 6. Verify the installed system

Keep the verified installer entry in your workstation's `known_hosts` and
connect as `xpo`, not `root`. If SSH reports an unexpected key, stop. Use a
trusted console to check the server fingerprint with
`ssh-keygen -E sha256 -lf /etc/ssh/ssh_host_ed25519_key.pub` before replacing
any entry.

```sh
ssh -i "$SSH_KEY" "xpo@$SERVER_IPV4"
```

On the installed system:

```sh
sudo --validate
sudo test -s /etc/nixos/secrets/xpo-password-hash
sudo stat -c '%U:%G %a %n' /etc/nixos/secrets/xpo-password-hash
systemctl --failed
ip -4 route
getent ahostsv4 cache.nixos.org
findmnt /
```

Expect `root:root 600` for the hash. Check `/boot` on UEFI targets. On
Bumblebee, close the lid and confirm that SSH remains available. On the VPS,
verify the provider route and test a fresh SSH login after changing any provider
firewall rules. If using Tailscale, enroll with `sudo tailscale up` and test
access again. Stop the password helper with `Ctrl+C` to remove the temporary
copy of the hash. Keep the installed copy for future activations.
