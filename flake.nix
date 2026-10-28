{
  inputs = {
    nixpkgs.url = "nixpkgs/nixos-26.05";
    nixpkgs-unstable.url = "nixpkgs/nixos-unstable";
    spicetify-nix = {
      url = "github:Gerg-L/spicetify-nix";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
    zen-browser = {
      url = "github:0xc000022070/zen-browser-flake";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
    claude-desktop = {
      url = "github:nmcbride/claude-desktop-nix";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
    nix-flatpak.url = "github:gmodena/nix-flatpak/?ref=latest";
    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };
  };

  outputs =
    inputs@{
      nixpkgs,
      nixpkgs-unstable,
      spicetify-nix,
      ...
    }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      unstable = import nixpkgs-unstable {
        config = {
          allowUnfree = true;
        };
        inherit system;
      };
      mkHost =
        modules:
        nixpkgs.lib.nixosSystem {
          specialArgs = {
            inherit inputs unstable;
          };
          inherit modules;
        };
    in
    {
      # `nix fmt` formats every tracked .nix file; `nix flake check` lints .nix (and evaluates the hosts)
      formatter.${system} = pkgs.nixfmt-tree;
      checks.${system} = {
        statix = pkgs.runCommand "statix" { } ''
          ${pkgs.statix}/bin/statix check --config ${./.nix} ${./.nix}
          touch $out
        '';
        # A .nix file without its hash line in the rebuild script doesn't make `chezmoi apply` rebuild when edited
        rebuild-script = pkgs.runCommand "rebuild-script" { } ''
          cd ${./.}
          missing=
          for f in $(find .nix -type f -name '*.nix'); do
            grep -qF "include \"$f\"" run_onchange_before_linux1_install-packages.sh.tmpl || {
              echo "no hash line in run_onchange_before_linux1_install-packages.sh.tmpl for $f"
              missing=1
            }
          done
          [ -z "$missing" ]
          touch $out
        '';
      };

      # Project dev shells that direnv loads on cd; `mkproj <lang> [name]` (custom-commands.nu) starts a project
      templates = {
        python = {
          path = ./.flake-templates/python;
          description = "Python with uv";
        };
        node = {
          path = ./.flake-templates/node;
          description = "Node.js with TypeScript";
        };
        rust = {
          path = ./.flake-templates/rust;
          description = "Rust with rust-analyzer, clippy and rustfmt";
        };
      };

      nixosConfigurations = {
        nixos = mkHost [
          inputs.claude-desktop.nixosModules.default
          inputs.nix-flatpak.nixosModules.nix-flatpak
          inputs.nix-index-database.nixosModules.nix-index
          ./.nix/hosts/desktop
        ];
      };
    };
}
