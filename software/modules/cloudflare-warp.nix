{pkgs, ...}: {
  services.cloudflare-warp = {
    enable = true;
    # Older releases leave the APT pool but remain on the versioned download endpoint.
    package = pkgs.cloudflare-warp.overrideAttrs (old: {
      src = old.src.overrideAttrs (_: {
        urls = ["https://downloads.cloudflareclient.com/v1/download/noble-intel/version/${old.version}"];
      });
    });
  };

  services.resolved.enable = true;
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
}
