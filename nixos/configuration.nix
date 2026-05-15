# NixOS configuration for Attic binary cache server
{ config, pkgs, ... }:

{
  imports = [
    ./hardware-configuration.nix
  ];

  system.stateVersion = "25.11";

  networking = {
    hostName = "rewot-attic-server";

    firewall = {
      enable = true;
      allowedTCPPorts = [
        22 # SSH
        80 # HTTP (nginx reverse proxy)
        443 # HTTPS (for future Let's Encrypt)
      ];
    };
  };

  services.fail2ban = {
    enable = true;
    maxretry = 3;
    bantime = "1h";
  };

  # Ref:
  # https://wiki.nixos.org/wiki/ACMEhttps://wiki.nixos.org/wiki/ACME
  security.acme =
    let
      domainName = "rewot-tower.duckdns.org";
    in
    {
      acceptTerms = true;
      defaults.email = "admin@${domainName}";
    };

  services.openssh = {
    enable = true;
    settings = {
      PermitRootLogin = "prohibit-password"; # Only SSH keys, no passwords
      PasswordAuthentication = false;
    };
  };

  # User configuration
  users.users = {
    # Root user SSH keys
    root.openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILlLG9O457iLOCjVt65I1CR9bd/QT3CGFYQvyqHv3cQF matei@rewot-smibmuhb"
    ];

    # Admin user with sudo access
    admin = {
      isNormalUser = true;
      extraGroups = [ "wheel" ]; # wheel group gets sudo access
      openssh.authorizedKeys.keys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILlLG9O457iLOCjVt65I1CR9bd/QT3CGFYQvyqHv3cQF matei@rewot-smibmuhb"
      ];
    };
  };

  # Allow wheel group to use sudo without password
  security.sudo.wheelNeedsPassword = false;

  services.atticd = {
    enable = true;

    # Use environment file for secrets (RS256 JWT key + R2 credentials)
    environmentFile = "/etc/atticd.env";

    settings = {
      # Listen on localhost only, nginx will reverse proxy
      listen = "127.0.0.1:8080";

      # API endpoint advertised to clients
      # api-endpoint = "http://46.225.180.3/";
      api-endpoint = "https://rewot-attic.duckdns.org/";

      # Storage: Cloudflare R2
      storage = {
        type = "s3";
        region = "auto"; # Cloudflare R2 uses "auto" for region
        bucket = "attic-cache-0";
        # https://c31020e8bb1863a2047bca6e4dca193c.r2.cloudflarestorage.com/attic-cache-0
        endpoint = "https://c31020e8bb1863a2047bca6e4dca193c.r2.cloudflarestorage.com";
        # endpoint set via ATTIC_SERVER_STORAGE_ENDPOINT env var
        # credentials set via AWS_ACCESS_KEY_ID and AWS_SECRET_ACCESS_KEY env vars
      };

      # Database: SQLite
      # database.url = "sqlite:///var/lib/atticd/server.db";
    };
  };

  # NOTE: enables reverse proxying so we don't have to worry about TLS
  # termination, request buffers and other bits and pieces.
  services.nginx = {
    enable = true;

    # NOTE: adds headers like `X-Forwarder-For` and `X-Forwarded-Proto`
    recommendedProxySettings = true;

    virtualHosts."rewot-attic.duckdns.org" = {
      # Default catch-all virtual host
      # default = true;
      enableACME = true;
      forceSSL = true;

      locations."/" = {
        proxyPass = "http://127.0.0.1:8080";
      };
    };
  };

  # System packages
  environment.systemPackages = with pkgs; [
    vim
    neovim
    btop
    curl
    attic-client # For local testing and admin commands
    openssl
  ];
}
