{pkgs, ...}: let
  configFile = builtins.toFile "lazygit-config.yml" ''
    git:
      branchLogCmd: "git log --graph --all --color=always --abbrev-commit --decorate --date=relative --pretty=medium {{branchName}} --"
      pagers:
        - pager: ""
        - externalDiffCommand: "difft --color=always"
        - externalDiffCommand: "difft --color=always --display=inline"
    customCommands:
      - key: '<c-g>'
        context: 'global'
        description: 'All branches, jump to HEAD'
        command: >-
          git --no-pager log --graph --all HEAD
          --color=always --decorate --oneline
          | less -R -j5 -p "$(git rev-parse --short HEAD)"
        output: terminal
  '';
in
  pkgs.writeShellApplication {
    name = "lazygit";
    runtimeInputs = [
      pkgs.lazygit
      pkgs.difftastic
      pkgs.git
      pkgs.less
    ];
    text = ''
      exec ${pkgs.lazygit}/bin/lazygit -ucf "${configFile}" "$@"
    '';

    meta = pkgs.lazygit.meta;
  }
