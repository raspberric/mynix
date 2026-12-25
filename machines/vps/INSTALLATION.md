# First NixOS Server Installation over SSH

Use `nixos-anywhere`, Disko, and a Nix flake to install NixOS on a spare laptop.

**Plan:** Prepare and test the configuration on your workstation. Boot a temporary NixOS installer on the laptop. Check SSH. Then erase the target disk and install NixOS.

**All commands run on the workstation unless a step says otherwise.** This example uses NixOS **26.11**, an **x86-64 laptop**, **UEFI**, **one disk**, **ext4**, and **wired Ethernet**.

> **WARNING — DATA LOSS:** This procedure erases the disk that you set in `disk-config.nix`. Make a backup first. Keep physical access to the laptop for recovery.

## 1. Check the laptop and network

On the workstation, connect to the laptop's current Linux system:

```sh
ssh user@192.168.1.50
```

Run these commands **on the laptop**:

```sh
uname -m
lsblk -o NAME,SIZE,MODEL,TYPE,MOUNTPOINTS
ls -l /dev/disk/by-id/
test -d /sys/firmware/efi && echo UEFI || echo BIOS
free -h
sudo -n true
```

- Record the **correct disk ID**. Use `/dev/disk/by-id/...`, not `/dev/sda` if possible.
- Confirm **UEFI** before you use the example below. BIOS needs a different bootloader setup.
- Confirm SSH access as `root`, or as a user with **password-free sudo**. The example uses `user` before `kexec` and `root` after `kexec`.
- Connect the laptop by **Ethernet**. The standard `nixos-anywhere` kexec installer does **not** support Wi-Fi networks.
- The laptop must run compatible Linux with `kexec` support. It needs at least **1.5 GB of physical RAM** for this method.
- Reserve `192.168.1.50` for the Ethernet MAC address in your router's DHCP settings. Use your actual address in all commands.

> **CAUTION — LOSS OF ACCESS:** The laptop can get a different IP address after `kexec` or reboot. Check the address in your router if SSH fails. A failed `kexec` or network driver can require physical recovery.

## 2. Create the flake on the workstation

Create these files in a new directory. You can later move them into your main flake.

```text
nixos-server/
├── flake.nix
└── hosts/laptop-server/
    ├── configuration.nix
    ├── disk-config.nix
    └── hardware-configuration.nix
```

Create the directory and initialize Git:

```sh
mkdir -p nixos-server/hosts/laptop-server
cd nixos-server
git init
```

**`flake.nix`**:

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    disko.url = "github:nix-community/disko";
    disko.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs = { nixpkgs, disko, ... }: {
    nixosConfigurations.laptop-server = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        disko.nixosModules.disko
        ./hosts/laptop-server/disk-config.nix
        ./hosts/laptop-server/configuration.nix
        ./hosts/laptop-server/hardware-configuration.nix
      ];
    };
  };
}
```

**`hosts/laptop-server/configuration.nix`**:

```nix
{ ... }:
{
  networking.hostName = "laptop-server";
  networking.networkmanager.enable = true;

  services.openssh = {
    enable = true;
    openFirewall = true;
    settings = {
      PermitRootLogin = "prohibit-password";
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
    };
  };

  users.users.root.openssh.authorizedKeys.keys = [
    "ssh-ed25519 REPLACE_WITH_YOUR_PUBLIC_KEY workstation"
  ];

  # UEFI boot only.
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  # Keep the server awake when you close the lid.
  services.logind.settings.Login = {
    HandleLidSwitch = "ignore";
    HandleLidSwitchExternalPower = "ignore";
    HandleLidSwitchDocked = "ignore";
  };

  system.stateVersion = "26.11";
}
```

On the **workstation**, get your public key with `cat ~/.ssh/id_ed25519.pub`. Replace the sample key with the **full public key**. Do not copy the private key into the flake.

> **WARNING — SSH LOCKOUT:** The final NixOS system does not use the old OS SSH settings. You must enable OpenSSH and add the correct public key as shown above. Confirm that the wired network works before the final reboot.

**`hosts/laptop-server/disk-config.nix`**:

```nix
{ ... }:
{
  disko.devices.disk.main = {
    type = "disk";
    device = "/dev/disk/by-id/REPLACE_WITH_THE_REAL_DISK_ID";
    content = {
      type = "gpt";
      partitions = {
        ESP = {
          size = "1G";
          type = "EF00";
          content = {
            type = "filesystem";
            format = "vfat";
            mountpoint = "/boot";
            mountOptions = [ "umask=0077" ];
          };
        };
        root = {
          size = "100%";
          content = {
            type = "filesystem";
            format = "ext4";
            mountpoint = "/";
          };
        };
      };
    };
  };
}
```

> **WARNING — WRONG DISK:** Check the disk ID against `lsblk` and `/dev/disk/by-id/`. Disko will remove existing partitions and data from this disk during installation.

Create a **temporary** hardware file:

**`hosts/laptop-server/hardware-configuration.nix`**:

```nix
{ ... }: {}
```

This file lets Nix evaluate your initial flake. `nixos-anywhere` will replace it with the real hardware configuration.

## 3. Check the initial configuration (safe)

On the workstation:

```sh
nix flake lock
git add -N flake.nix flake.lock hosts/laptop-server/*.nix
nix flake check
nix eval --raw .#nixosConfigurations.laptop-server.config.system.build.toplevel.drvPath
nix run github:nix-community/nixos-anywhere -- \
  --flake .#laptop-server --vm-test
```

`--vm-test` tests the Disko layout and NixOS installation in a VM. It does **not** change the laptop's disk. It needs working virtualization support on the workstation.

`nix flake check` does not replace the explicit NixOS evaluation, build, or VM test. The temporary hardware file also cannot prove that the laptop will boot.

## 4. Boot the temporary installer and detect hardware

> **CAUTION — SERVICE INTERRUPTION:** `kexec` stops the old OS and boots a temporary installer in RAM. Your SSH session will close. The old disk is **not formatted** in this step, but the old OS stops running. Do not start this step without a recovery plan.

On the workstation:

```sh
nix run github:nix-community/nixos-anywhere -- \
  --flake .#laptop-server \
  --target-host user@192.168.1.50 \
  -i ~/.ssh/id_ed25519 \
  --phases kexec \
  --generate-hardware-config nixos-generate-config \
    ./hosts/laptop-server/hardware-configuration.nix
```

Replace `user` with the account that has password-free sudo; if you can log in as root, use `root@192.168.1.50`. The `-i` option uses your workstation's existing SSH key. The installer uses its **own SSH settings**, not the final `configuration.nix`. The hardware file is generated on the laptop and saved to your workstation. Disko does not run in this phase.

**Check SSH before you continue:**

```sh
ssh -i ~/.ssh/id_ed25519 root@192.168.1.50
cat /etc/os-release
lsblk
```

Confirm that `/etc/os-release` shows `VARIANT_ID=installer`. Exit the SSH shell. If you cannot reconnect, **do not run the disk step**. Check the laptop's new IP address or use its screen and keyboard.

> **CAUTION — SSH HOST KEY:** The installer can have a different SSH host key. Verify the change before you remove an old `known_hosts` entry with `ssh-keygen -R 192.168.1.50`. Never turn off host-key checks as a permanent fix.

## 5. Validate the real configuration (safe)

On the workstation, check the generated file. It should contain hardware settings but no duplicate `fileSystems` definitions; Disko defines the file systems.

```sh
git add flake.nix flake.lock hosts/laptop-server/*.nix
nix flake check
nix eval --raw .#nixosConfigurations.laptop-server.config.system.build.toplevel.drvPath
nix build --no-link .#nixosConfigurations.laptop-server.config.system.build.toplevel
nix build --no-link .#nixosConfigurations.laptop-server.config.system.build.diskoScript
nix run github:nix-community/nixos-anywhere -- \
  --flake .#laptop-server --vm-test
```

All builds run on the **workstation**. These commands do not format the laptop's disk. For a different target CPU architecture, use a compatible remote builder or cross-build setup.

Before installation, confirm all these items:

- [ ] The backup is complete.
- [ ] The target disk ID is correct.
- [ ] The laptop uses UEFI. Secure Boot will permit the selected bootloader (or it is disabled).
- [ ] The full SSH public key is in `configuration.nix`.
- [ ] NetworkManager and OpenSSH are enabled.
- [ ] SSH to the **temporary installer** works.
- [ ] NixOS and Disko builds and the VM test pass.

## 6. Install NixOS (destructive)

> **DANGER — DISK ERASE:** The next command removes the data and partitions on the target disk. Do not run it until you complete the checks above.
>
> **DANGER — WRONG ENVIRONMENT:** The command skips `kexec`. Confirm that the laptop is **still in the temporary installer**, not the old installed OS.

On the workstation:

```sh
nix run github:nix-community/nixos-anywhere -- \
  --flake .#laptop-server \
  --target-host root@192.168.1.50 \
  -i ~/.ssh/id_ed25519 \
  --build-on local \
  --phases disko,install,reboot
```

The command creates the partitions, installs NixOS, and reboots the laptop. `--build-on local` builds on the workstation. If this build mode does not support your target architecture, choose a suitable builder.

## 7. Check the new server

After the reboot, reconnect from the workstation:

```sh
ssh -i ~/.ssh/id_ed25519 root@192.168.1.50
```

If SSH reports a changed host key, verify that the new NixOS system caused the change. Then update the `known_hosts` entry.

Run these commands **on the laptop**:

```sh
cat /etc/os-release
systemctl status sshd --no-pager
ip addr
findmnt /
```

Check that NixOS runs, SSH works, and the root file system is mounted. Test that the laptop stays awake when you close its lid.

Commit the generated hardware file and configuration on your workstation:

```sh
git add flake.nix flake.lock hosts/laptop-server/
git commit -m "Add laptop NixOS server"
```

## 8. Apply later changes

Edit the flake on the **workstation**. Build and deploy with:

```sh
nix build --no-link .#nixosConfigurations.laptop-server.config.system.build.toplevel
nixos-rebuild switch --flake .#laptop-server \
  --target-host root@192.168.1.50
```

This does **not** run Disko. Do not run `nixos-anywhere` again for routine system updates. Use `nixos-rebuild` instead.

## Problems to watch for

| Problem | What to do |
| --- | --- |
| SSH fails after `kexec` | Check DHCP and the IP address. Use Ethernet. Have physical recovery ready. |
| SSH fails after installation | Check the final SSH public key, firewall, network, and host key. |
| No boot after installation | Check UEFI/BIOS mode, Secure Boot, and bootloader settings. |
| Flake cannot find a file | In a Git flake, use `git add` or `git add -N` for new files. |
| Installation fails due to low RAM | Use local builds. Use a USB installer if `kexec` cannot run. |
| Laptop suspends | Check lid settings and other power-management services. |
| Encrypted disk stops unattended boot | Configure remote unlock before you use full-disk encryption. |

**Fallback:** If `kexec` fails, boot a NixOS installer USB with physical access. Start SSH in that installer, then use `nixos-anywhere` from the workstation.

## References

- [nixos-anywhere quickstart](https://nix-community.github.io/nixos-anywhere/quickstart.html)
- [nixos-anywhere CLI options and phases](https://github.com/nix-community/nixos-anywhere/blob/main/docs/cli.md)
- [nixos-anywhere system requirements](https://nix-community.github.io/nixos-anywhere/)
- [Disko examples](https://github.com/nix-community/disko/tree/master/example)
- [NixOS installation manual](https://nixos.org/manual/nixos/stable/)
