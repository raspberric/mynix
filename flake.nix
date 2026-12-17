{
  description = "NixOS system configurations";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
    nixos-wsl.url = "github:nix-community/NixOS-WSL/main";
    lanzaboote = {
      url = "github:nix-community/lanzaboote/v1.0.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixpkgs-esp-dev.url = "github:mirrexagon/nixpkgs-esp-dev";
    mvim = {
      url = "path:./software/common/nvim";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    opencodeFlake = {
      url = "github:anomalyco/opencode?rev=aec0b9a6d8898f68f923aaf08b7306d931fd9d76";
    };
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
    herdrFlake.url = "github:ogulcancelik/herdr/v0.7.1";
    hermesAgent = {
      url = "github:NousResearch/hermes-agent";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixos-anywhere = {
      url = "github:nix-community/nixos-anywhere";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = {
    nixpkgs,
    nixos-wsl,
    lanzaboote,
    nixpkgs-esp-dev,
    mvim,
    opencodeFlake,
    nixpkgs-unstable,
    herdrFlake,
    hermesAgent,
    disko,
    nixos-anywhere,
    ...
  }: let
    system = "x86_64-linux";
    pkgs = import nixpkgs {
      inherit system;
      overlays = [
        mvim.overlays.default
        (_final: _prev: {
          opencode = opencodeFlake.packages.${system}.default;
        })
      ];
      config = {
        allowUnfree = true;
        android_sdk.accept_license = true;
      };
    };
    tools = import ./software/tools.nix {inherit pkgs;};
    vpsTools = import ./software/tools.nix {
      inherit pkgs;
      desktopTools = false;
    };
    dev = import ./software/dev.nix {inherit pkgs;};
    vpsDev = import ./software/dev.nix {
      inherit pkgs;
      claudeMemoryLimits = {
        high = "3G";
        max = "4G";
        swapMax = "512M";
      };
    };
    gui = import ./software/gui {inherit pkgs;};
    unstable = import nixpkgs-unstable {inherit system;};
    herdrConfigured = import ./software/common/herdr/herdr.nix {
      inherit pkgs;
      herdr = herdrFlake.packages.${system}.default;
    };
    vpsScripts = import ./machines/vps/scripts/vps.nix {inherit pkgs;};
    nixpkgsConfig.nixpkgs.config = {
      allowUnfree = true;
      android_sdk.accept_license = true;
    };
  in {
    nixosConfigurations = {
      nixos = nixpkgs.lib.nixosSystem {
        specialArgs = {
          inherit unstable;
        };
        modules = [
          nixpkgsConfig
          ./machines/laptop/configuration.nix
          ./software/modules/k3d.nix
          ./software/modules/optimize.nix
          ./software/modules/tailscale.nix
          ./software/modules/cloudflare-warp
          ./software/gui/breezy-desktop/breezy-desktop.nix
          ./software/services/srb-id.nix
          ./machines/laptop/hardware.nix
          ./software/gaming.nix
          ./software/gui/discord/discord-volume-fix.nix
          ./software/common/sessionVariables.nix
          ./software/devshells/nix-ld.nix
          (import ./software/lanzaboote {
            inherit pkgs lanzaboote;
            lib = pkgs.lib;
          })
          (import ./software/modules/virtualization.nix {inherit pkgs unstable;})
          {
            environment.systemPackages = [tools dev gui (import ./software/gui/kdenlive.nix {inherit pkgs;}) pkgs.mvim pkgs.fedev pkgs.pydev (import ./software/common/srb-id-pkcs11-chrome.nix {inherit pkgs;}) herdrConfigured];
          }
        ];
      };
      wsl = nixpkgs.lib.nixosSystem {
        modules = [
          nixpkgsConfig
          nixos-wsl.nixosModules.default
          ./machines/wsl/configuration.nix
          ./software/modules/optimize.nix
          ./software/common/sessionVariables.nix
          ./software/devshells/nix-ld.nix
          {
            nixpkgs.hostPlatform = system;
            environment.systemPackages = [tools dev pkgs.mvim];
          }
        ];
      };

      vps = nixpkgs.lib.nixosSystem {
        specialArgs.vpsInstance = import ./machines/vps/instance.nix;
        modules = [
          nixpkgsConfig
          disko.nixosModules.disko
          ./machines/vps/configuration.nix
          ./machines/vps/contabo.nix
          ./machines/vps/disk-config.nix
          ./software/common/sessionVariables.nix
          ./software/modules/optimize.nix
          ./software/llms/litellm/litellm.nix
          hermesAgent.nixosModules.default
          ./software/services/hermes.nix
          ./software/modules/tailscale.nix
          ./software/devshells/nix-ld.nix
          (import ./software/modules/virtualization.nix {inherit pkgs unstable;})
          {
            nixpkgs.hostPlatform = system;
            services.hermes-agent.package = hermesAgent.packages.${system}.minimal;
            environment.systemPackages = [vpsTools vpsDev herdrConfigured pkgs.mvim];
          }
        ];
      };
    };

    packages.${system} = {
      inherit tools dev gui;
      inherit (vpsScripts) vps-kexec-probe vps-facts vps-password-hash;
      nixos-anywhere = nixos-anywhere.packages.${system}.default;
      default = pkgs.symlinkJoin {
        name = "default";
        paths = [tools dev gui];
      };
    };

    devShells.${system} = {
      vscode = pkgs.mkShell {
        buildInputs = [pkgs.vscode];
      };

      cdev = import ./software/devshells/c.nix {
        inherit pkgs nixpkgs-esp-dev;
        vimFlavor = pkgs.cdev;
      };

      godev = import ./software/devshells/go.nix {
        inherit pkgs;
        vimFlavor = pkgs.godev;
      };

      rndev = import ./software/devshells/react-native.nix {inherit pkgs;};

      default = pkgs.mkShell {
        buildInputs = [pkgs.mvim];
        shellHook = ''
          echo "Welcome to the rice fields MF!"
        '';
      };
    };
  };
}
