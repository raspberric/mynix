{
  lib,
  pkgs,
  ...
}: {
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

  # WARP requires a '-' in systemd's D-Bus Version property. A conventional
  # vendor suffix enables its native resolved integration without changing the
  # source version or DNS policy. This requires a local systemd rebuild.
  systemd.package = pkgs.systemd.overrideAttrs (old: {
    mesonFlags = map (
      flag:
        if lib.hasPrefix "-Dversion-tag=" flag
        then lib.mesonOption "version-tag" "${old.version}-nixos"
        else flag
    ) old.mesonFlags;
  });

  systemd.services.cloudflare-warp = {
    requires = ["systemd-resolved.service"];
    after = ["systemd-resolved.service"];
  };
}
