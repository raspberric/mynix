{
  lib,
  pkgs,
  ...
}: {
  services.cloudflare-warp = {
    enable = true;
    # Older releases leave the APT pool but remain on the versioned download endpoint.
    package = pkgs.cloudflare-warp.overrideAttrs (
      old:
        assert lib.assertMsg
        (old.version == "2026.3.846.0" && pkgs.stdenv.hostPlatform.system == "x86_64-linux")
        "The WARP systemd-version binary patch must be reviewed for this version/platform"; {
          src = old.src.overrideAttrs (_: {
            urls = ["https://downloads.cloudflareclient.com/v1/download/noble-intel/version/${old.version}"];
          });
          nativeBuildInputs = (old.nativeBuildInputs or []) ++ [pkgs.python3];
          # Patch the ELF before upstream postInstall wraps warp-svc in a shell script.
          postInstall =
            ''
              python3 -B ${./cloudflare-warp}/patch_systemd_version.py "$out/bin/warp-svc"
            ''
            + (old.postInstall or "");
          postInstallCheck =
            (old.postInstallCheck or "")
            + ''
              python3 -B ${./cloudflare-warp}/test_systemd_version.py "$out/bin/.warp-svc-wrapped"
            '';
        }
    );
  };

  services.resolved.enable = true;
  networking.networkmanager.dns = "systemd-resolved";

  systemd.services.cloudflare-warp = {
    requires = ["systemd-resolved.service"];
    after = ["systemd-resolved.service"];
  };
}
