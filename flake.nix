{
  description = "Deployment scripts for Attic binary cache server";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs?ref=nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";

    # NOTE: Attic is now included in nixpkgs! Both the NixOS module
    # (services.atticd) and packages (attic-server, attic-client) are
    # available directly from nixpkgs, so we don't need the attic flake.
  };

  outputs =
    {
      self,
      nixpkgs,
      flake-utils,
    }:
    let
      # Define the target system for your server
      # (VPS is x86_64-linux based on hardware config)
      targetSystem = "x86_64-linux";

      # Helper to get packages for a system
      pkgsFor =
        system:
        import nixpkgs {
          inherit system;
          config.allowUnfree = true;
        };
    in
    {
      # ============================================================
      # NixOS Configuration for the Attic server
      # ============================================================
      #
      # This defines the complete system configuration that will be
      # built locally and deployed to your server.
      #
      nixosConfigurations.attic-server = nixpkgs.lib.nixosSystem {
        system = targetSystem;

        modules = [
          # nixpkgs includes the atticd module, so it's automatically
          # available when you use services.atticd in configuration.nix
          ./nixos/configuration.nix
        ];
      };

    }
    //
      # ============================================================
      # Development shells (per-system)
      # ============================================================
      flake-utils.lib.eachDefaultSystem (
        system:
        let
          pkgs = pkgsFor system;
        in
        {
          devShells.default = pkgs.callPackage ./shell.nix { };
          packages.deploy-server = pkgs.writeShellScriptBin "deploy-attic-server" ''
            BUILD_ON_HOST=""
            function help() {
                echo ""
                echo "Usage: deploy-attic-server [ OPTIONS ]"
                echo "-h, --help           this message"
                echo "-r, --remote-build   whether the flake configuration should be"
                echo "                     built on the host"
            }

            while [[ $# -gt 0 ]]; do
                case "$1" in
                  "-b"|"--remote-build")
                    BUILD_ON_HOST="1"
                    shift
                    ;;
                 "-h"|"--help")
                    help
                    exit 0
                    ;;
                 *)
                   help
                   echo "unknown flag: $1"
                   exit 1
                   shift
                   ;;
                esac
            done
            SERVER_IP=$(${pkgs.terraform}/bin/terraform -chdir=terraform output -raw server_primary_ip)
            ARGS=("--flake" ".#attic-server" "--target-host" "root@$SERVER_IP")
            if [ -n "$BUILD_ON_HOST" ]; then
                ARGS+=("--build-host" "root@$SERVER_IP")
            fi
            exec nixos-rebuild switch ''${ARGS[@]}
          '';
        }
      );
}
