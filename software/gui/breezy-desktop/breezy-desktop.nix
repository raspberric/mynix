{pkgs, ...}: let
  breezy = pkgs.callPackage ./package.nix {};
in {
  environment.systemPackages = [breezy];
  services.udev.packages = [breezy];
  boot.kernelModules = ["uinput"];

  # Breezy and draw-on-gnome share the enabled-extensions key, so one dconf
  # database owns the whole list.
  programs.dconf.profiles.user.databases = [
    {
      settings."org/gnome/shell" = {
        enabled-extensions = [
          pkgs.gnomeExtensions.draw-on-gnome.extensionUuid
          breezy.extensionUuid
        ];
      };
    }
  ];

  systemd.user.services.xr-driver = {
    description = "Breezy Desktop XR glasses driver";
    wantedBy = ["graphical-session.target"];
    partOf = ["graphical-session.target"];
    after = ["graphical-session-pre.target"];

    preStart = ''
      # The driver permanently caches a failed hardware-ID lookup. On predictable
      # interface names it only considers interfaces with an IPv4 address, so
      # starting before DHCP finishes prevents even a cached license from loading.
      networkReady=false
      for interface in /sys/class/net/*; do
        [ -r "$interface/address" ] || continue
        read -r mac < "$interface/address"
        [ -n "$mac" ] && [ "$mac" != "00:00:00:00:00:00" ] || continue
        interfaceName="''${interface##*/}"
        if [[ "$interfaceName" == eth0 || "$interfaceName" == wlan0 ]] ||
          [ -n "$(${pkgs.iproute2}/bin/ip -4 -o address show dev "$interfaceName")" ]; then
          networkReady=true
          break
        fi
      done
      if [ "$networkReady" != true ]; then
        echo "Waiting for a network interface for XR license identification" >&2
        exit 1
      fi

      configDir="''${XDG_CONFIG_HOME:-$HOME/.config}/xr_driver"
      stateDir="''${XDG_STATE_HOME:-$HOME/.local/state}/xr_driver"
      mkdir -p "$configDir" "$stateDir"

      # First-run defaults: head tracking drives the desktop, not the mouse.
      if [ ! -e "$configDir/config.ini" ]; then
        cp ${pkgs.writeText "xr-driver-default-config.ini" ''
          disabled=false
          output_mode=external_only
          external_mode=breezy_desktop
        ''} "$configDir/config.ini"
        chmod u+w "$configDir/config.ini"
      fi
    '';

    serviceConfig = {
      ExecStart = "${breezy}/bin/xrDriver";
      Restart = "always";
      RestartSec = 5;
      UMask = "0077";
    };
  };
}
