{pkgs, ...}: let
  ghosttyConfigured = import ./ghostty.nix {inherit pkgs;};
  discordConfigured = import ./discord/discord.nix {inherit pkgs;};
  okularConfigured = import ./okular.nix {inherit pkgs;};
in
  pkgs.symlinkJoin {
    name = "gui";
    paths = with pkgs; [
      ghosttyConfigured
      okularConfigured
      discordConfigured
      inkscape
      google-chrome
    ];
  }
