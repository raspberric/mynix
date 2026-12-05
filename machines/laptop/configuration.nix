{
  pkgs,
  ...
}: {
  boot.loader.systemd-boot.enable = true;
  boot.loader.systemd-boot.configurationLimit = 10;
  boot.loader.efi.canTouchEfiVariables = true;
  nix.settings.experimental-features = ["nix-command" "flakes"];
  networking.hostName = "nixos";
  networking.networkmanager.enable = true;
  time.timeZone = "Europe/Belgrade";
  i18n.defaultLocale = "en_US.UTF-8";
  services.xserver.enable = true;
  services.displayManager.gdm.enable = true;
  services.desktopManager.gnome.enable = true;
  environment.systemPackages = [pkgs.gnomeExtensions.draw-on-gnome];
  programs.dconf.profiles.user.databases = [
    {
      settings."org/gnome/shell" = {
        enabled-extensions = [pkgs.gnomeExtensions.draw-on-gnome.extensionUuid];
      };
    }
  ];
  services.xserver.xkb = {
    layout = "us";
    variant = "";
  };
  services.printing.enable = true;
  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
  };
  services.resolved.enable = true;
  services.cloudflare-warp = {
    enable = true;
    # Older releases leave the APT pool but remain on the versioned download endpoint.
    package = pkgs.cloudflare-warp.overrideAttrs (old: {
      src = old.src.overrideAttrs (_: {
        urls = ["https://downloads.cloudflareclient.com/v1/download/noble-intel/version/${old.version}"];
      });
    });
  };
  networking.networkmanager.dns = "systemd-resolved";
  # WARP's systemd version parser falls back to editing /etc/resolv.conf on NixOS.
  # Register its proxy with resolved for the lifetime of the tunnel instead.
  services.udev.packages = [
    (pkgs.writeTextDir "lib/udev/rules.d/90-cloudflare-warp-resolved.rules" ''
      ACTION=="add", SUBSYSTEM=="net", KERNEL=="CloudflareWARP", TAG+="systemd", ENV{SYSTEMD_WANTS}+="cloudflare-warp-resolved.service"
    '')
  ];
  systemd.services.cloudflare-warp-resolved = {
    description = "Register WARP DNS with systemd-resolved";
    bindsTo = ["sys-subsystem-net-devices-CloudflareWARP.device" "cloudflare-warp.service"];
    requires = ["systemd-resolved.service"];
    after = [
      "sys-subsystem-net-devices-CloudflareWARP.device"
      "cloudflare-warp.service"
      "systemd-resolved.service"
    ];
    partOf = ["systemd-resolved.service"];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      Restart = "on-failure";
      RestartSec = 1;
      ExecStart = [
        "${pkgs.systemd}/bin/resolvectl dns CloudflareWARP 127.0.2.2 127.0.2.3"
        "${pkgs.systemd}/bin/resolvectl domain CloudflareWARP ~."
      ];
      ExecStop = "-${pkgs.systemd}/bin/resolvectl revert CloudflareWARP";
    };
  };
  users.users.xpo = {
    isNormalUser = true;
    description = "xpo";
    extraGroups = ["networkmanager" "wheel"];
  };
  environment.variables.EDITOR = "nvim";
  nixpkgs.config.allowUnfree = true;
  specialisation = {
    on-the-go.configuration = {
      system.nixos.tags = ["on-the-go"];
      boot.blacklistedKernelModules = pkgs.lib.mkForce [
        "nouveau"
        "nvidia"
        "nvidia_drm"
        "nvidia_modeset"
        "nvidia_uvm"
      ];
      services.xserver.videoDrivers = pkgs.lib.mkForce [
        "modesetting"
      ];
      services.udev.extraRules = pkgs.lib.mkForce ''
        ACTION=="add", SUBSYSTEM=="pci", ATTR{vendor}=="0x10de", ATTR{remove}="1", ATTR{power/control}="auto"
      '';
    };
  };
  services.openssh = {
    enable = true;
    settings.PasswordAuthentication = true;
    settings.PermitRootLogin = "no";
    openFirewall = true;
  };

  networking.firewall.checkReversePath = "loose";

  services.pcscd = {
    enable = true;
    plugins = [pkgs.ccid];
  };

  system.stateVersion = "25.05";
}
