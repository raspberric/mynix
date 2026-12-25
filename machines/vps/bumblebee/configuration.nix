{
  lib,
  vpsInstance,
  ...
}: let
  authorizedKeys = import ../authorized-keys.nix;
  hardwareConfig = ./hardware-configuration.nix;
in {
  imports = [
    ./disk-config.nix
    ../../../software/common/sessionVariables.nix
    ../../../software/modules/optimize.nix
    ../../../software/llms/litellm/litellm.nix
    ../../../software/services/hermes.nix
    ../../../software/devshells/nix-ld.nix
  ] ++ lib.optional (builtins.pathExists hardwareConfig) hardwareConfig;

  assertions = [
    {
      assertion = vpsInstance.deploymentReady;
      message = "Set deploymentReady = true in machines/vps/bumblebee/instance.nix after verifying the target disk and boot mode.";
    }
    {
      assertion = authorizedKeys != [];
      message = "Add at least one SSH public key to machines/vps/authorized-keys.nix.";
    }
    {
      assertion = !lib.hasInfix "REPLACE_WITH" vpsInstance.disk;
      message = "Replace placeholder Bumblebee disk path with a value verified on the target.";
    }
    {
      assertion = lib.hasPrefix "/dev/disk/by-id/" vpsInstance.disk;
      message = "Use a stable /dev/disk/by-id path for the Bumblebee disk.";
    }
    {
      assertion = builtins.match ".*-part[0-9]+" vpsInstance.disk == null;
      message = "Use a whole-disk ID, not a /dev/disk/by-id/*-partN partition path.";
    }
    {
      assertion = vpsInstance.bootMode == "uefi";
      message = "Bumblebee requires UEFI boot mode.";
    }
    {
      assertion = builtins.pathExists hardwareConfig;
      message = "Generate and import machines/vps/bumblebee/hardware-configuration.nix before installing Bumblebee.";
    }
  ];

  system.stateVersion = "26.05";

  boot = {
    tmp.cleanOnBoot = true;
    loader = {
      systemd-boot.enable = true;
      efi.canTouchEfiVariables = true;
    };
  };

  nix = {
    settings = {
      experimental-features = ["nix-command" "flakes"];
      trusted-users = ["xpo"];
      min-free = 1073741824;
      max-free = 5368709120;
    };
  };

  networking = {
    hostName = "bumblebee";
    useDHCP = true;
    firewall = {
      enable = true;
      allowPing = true;
    };
  };

  users.mutableUsers = false;
  users.users.xpo = {
    isNormalUser = true;
    description = "Xpo";
    extraGroups = ["wheel"];
    hashedPasswordFile = "/etc/nixos/secrets/xpo-password-hash";
    openssh.authorizedKeys.keys = authorizedKeys;
  };

  users.users.root.hashedPassword = "!";
  security.sudo.wheelNeedsPassword = true;

  services = {
    logind.settings.Login = {
      HandleLidSwitch = "ignore";
      HandleLidSwitchExternalPower = "ignore";
      HandleLidSwitchDocked = "ignore";
    };

    tailscale = {
      enable = true;
      openFirewall = true;
    };

    openssh = {
      enable = true;
      openFirewall = true;
      settings = {
        PermitRootLogin = "no";
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        PermitEmptyPasswords = false;
        AllowAgentForwarding = false;
        X11Forwarding = false;
        MaxAuthTries = 3;
        LoginGraceTime = 30;
      };
    };

    fail2ban.enable = true;
    fstrim.enable = true;
    journald.extraConfig = ''
      Storage=persistent
      SystemMaxUse=512M
      RuntimeMaxUse=128M
      MaxRetentionSec=1month
    '';
  };

  time.timeZone = "UTC";
  i18n.defaultLocale = "en_US.UTF-8";

  zramSwap.enable = true;
}
