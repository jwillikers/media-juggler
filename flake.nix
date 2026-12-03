{
  inputs = {
    flake-utils.url = "github:numtide/flake-utils";
    m4b-tool = {
      url = "github:sandreas/m4b-tool";
      inputs = {
        flake-utils.follows = "flake-utils";
        nixpkgs.follows = "nixpkgs";
      };
    };
    nix-update-scripts = {
      url = "github:jwillikers/nix-update-scripts";
      inputs = {
        flake-utils.follows = "flake-utils";
        nixpkgs.follows = "nixpkgs";
        pre-commit-hooks.follows = "pre-commit-hooks";
        treefmt-nix.follows = "treefmt-nix";
      };
    };
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
    pre-commit-hooks = {
      url = "github:cachix/pre-commit-hooks.nix";
      inputs = {
        nixpkgs.follows = "nixpkgs";
      };
    };
    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };
  outputs =
    {
      # deadnix: skip
      self,
      # deadnix: skip
      m4b-tool,
      nix-update-scripts,
      nixpkgs,
      # deadnix: skip
      nixpkgs-unstable,
      flake-utils,
      pre-commit-hooks,
      treefmt-nix,
    }@inputs:
    let
      overlays = import ./overlays { inherit inputs; };
      overlaysList = with overlays; [
        efficient-compression-tool
        overlays.m4b-tool
        isbnlib2
        media-juggler
      ];
    in
    flake-utils.lib.eachDefaultSystem (
      system:
      let
        pkgs = import nixpkgs {
          inherit system;
          overlays = overlaysList;
          config = {
            allowUnfree = true;
          };
        };
        pre-commit = pre-commit-hooks.lib.${system}.run (
          import ./pre-commit-hooks.nix { inherit pkgs treefmtEval; }
        );
        treefmtEval = treefmt-nix.lib.evalModule pkgs ./treefmt.nix;
      in
      {
        apps = {
          default = self.apps.${system}.update-nix-direnv;
          inherit (nix-update-scripts.apps.${system}) update-nix-direnv update-nixos-release;
          update-packages = {
            type = "app";
            program = builtins.toString (
              pkgs.writers.writeNu "update-packages" ''
                ^${pkgs.lib.getExe pkgs.nix-update} calibre-plugins.acsm --build --flake --version branch
                ^${pkgs.lib.getExe pkgs.nix-update} calibre-plugins.comicvine --build --flake
                ^${pkgs.lib.getExe pkgs.nix-update} calibre-plugins.embedcomicmetadata --build --flake --version branch
                ^${pkgs.lib.getExe pkgs.nix-update} calibre-plugins.extract_isbn --build --flake --use-github-releases --version-regex 'extract_isbn-([0-9.]+)'
                ^${pkgs.lib.getExe pkgs.nix-update} calibre-plugins.goodreads --build --flake --use-github-releases --version-regex 'goodreads-([0-9.]+)'
                ^${pkgs.lib.getExe pkgs.nix-update} calibre-plugins.kobo-metadata --build --flake
                ^${pkgs.lib.getExe pkgs.nix-update} calibre-plugins.modify_epub --build --flake --use-github-releases --version-regex 'modify_epub-([0-9.]+)'
                ^${pkgs.lib.getExe pkgs.nix-update} isbnlib --build --flake
                ^${pkgs.lib.getExe pkgs.nix-update} isbntools --build --flake
                ^${pkgs.lib.getExe treefmtEval.config.build.wrapper}
              ''
            );
          };
        };
        devShells.default = pkgs.mkShellNoCC {
          inherit (pre-commit) shellHook;
          nativeBuildInputs =
            with pkgs;
            [
              asciidoctor
              fish
              just
              lychee
              nushell
              treefmtEval.config.build.wrapper
            ]
            # Make formatters available for IDE's.
            ++ (builtins.attrValues treefmtEval.config.build.programs)
            ++ pre-commit.enabledPackages;
          inputsFrom = with pkgs; [
            media-juggler
          ];
        };
        formatter = treefmtEval.config.build.wrapper;
        packages = {
          inherit (pkgs) calibre-plugins;
          inherit (pkgs.python3Packages) isbnlib;
          inherit (pkgs) isbntools;
          inherit (pkgs) media-juggler;
          inherit (pkgs) media-juggler-png-optimizer;
          inherit (pkgs) minuimus;
          inherit (pkgs) pdfsizeopt;
          default = pkgs.media-juggler;
        };
      }
    )
    // {
      inherit overlays;
      homeModules.media-juggler = import ./home-manager-module.nix self;
      default = overlays.media-juggler;
    };
}
