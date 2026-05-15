# Operational Guides

How-tos for the remaining work on this project. Each section corresponds to a TODO item.

---

## TLS with Let's Encrypt

### What changes

Three things need updating together:

1. **NixOS config** — add ACME + nginx HTTPS virtualhost
2. **Attic config** — update `api-endpoint` from `http://` to `https://`
3. **Attic clients** — re-run `attic login` with the new HTTPS URL

### NixOS configuration changes

In `nixos/configuration.nix`:

```nix
# 1. Accept Let's Encrypt ToS and set contact email
security.acme = {
  acceptTerms = true;
  defaults.email = "your@email.com";
};

# 2. Replace the catch-all nginx virtualhost with a named one
services.nginx = {
  enable = true;
  recommendedProxySettings = true;

  virtualHosts."cache.yourdomain.com" = {
    enableACME = true;   # Nginx handles the ACME challenge automatically
    forceSSL = true;     # Redirect HTTP → HTTPS

    locations."/" = {
      proxyPass = "http://127.0.0.1:8080";
    };
  };
};

# 3. Update the Attic api-endpoint
services.atticd.settings = {
  listen = "127.0.0.1:8080";
  api-endpoint = "https://cache.yourdomain.com/";  # ← was http://
  # ... rest of settings unchanged
};
```

**What `enableACME = true` does under the hood:**
- NixOS creates a systemd service (`acme-cache.yourdomain.com.service`) that runs `certbot` or `acme.sh`
- It uses the HTTP-01 ACME challenge: Let's Encrypt GETs a token from `http://yourdomain/.well-known/acme-challenge/`
- Nginx serves that challenge automatically
- Certificate is stored at `/var/lib/acme/cache.yourdomain.com/`
- Nginx is reloaded automatically on renewal

**DNS prerequisite:** `cache.yourdomain.com` must point at your server's IP *before* you deploy. Let's Encrypt needs to reach the server to complete the challenge.

### Firewall

Port 443 should already be open (it's in the config). Double-check:

```nix
networking.firewall.allowedTCPPorts = [ 22 80 443 ];
```

Port 80 must stay open even after enabling HTTPS — the ACME HTTP-01 challenge uses it.

### Deploy and verify

```bash
# Deploy
SERVER_IP=$(terraform -chdir=terraform output -raw server_primary_ip)
nixos-rebuild switch --flake .#rewot-attic-server --target-host root@$SERVER_IP

# Check cert issuance (takes ~30 seconds on first run)
ssh root@$SERVER_IP journalctl -u acme-cache.yourdomain.com -f

# Verify HTTPS
curl -v https://cache.yourdomain.com/
```

**If cert fails to issue:**
```bash
# Check the ACME service logs
ssh root@$SERVER_IP journalctl -u acme-cache.yourdomain.com

# Common causes:
# - DNS not propagated yet (check: dig cache.yourdomain.com)
# - Port 80 blocked at Hetzner firewall level
# - Typo in domain name
```

### Update Attic clients

After HTTPS is working, each client needs to re-login:

```bash
attic login hetzner https://cache.yourdomain.com <your-token>
```

---

## Flake-based NixOS Deployment

You're already doing this. This is a reference for the options.

### Deploy from local machine (recommended)

Nix evaluates the flake locally, builds (or fetches from cache), copies to server, activates:

```bash
SERVER_IP=$(terraform -chdir=terraform output -raw server_primary_ip)

nixos-rebuild switch \
  --flake .#rewot-attic-server \
  --target-host root@$SERVER_IP \
  --build-host localhost
```

### Deploy on the server itself

```bash
ssh root@$SERVER_IP
cd /path/to/repo   # needs git clone or scp first
nixos-rebuild switch --flake .#rewot-attic-server
```

### Update flake inputs

```bash
# Update everything
nix flake update

# Update only nixpkgs
nix flake lock --update-input nixpkgs

# Update only attic
nix flake lock --update-input attic

# See what changed
git diff flake.lock
```

### Rollback

```bash
# List generations
ssh root@$SERVER_IP nixos-rebuild list-generations

# Roll back to previous
ssh root@$SERVER_IP nixos-rebuild switch --rollback

# Or: reboot and select previous generation from GRUB menu
```

NixOS keeps all previous generations in `/nix/store`. Rolling back is instant — it just switches the symlink.

---

## Troubleshooting atticd

### atticd won't start

```bash
# Always start here
journalctl -u atticd -n 100 --no-pager
```

| Error | Cause | Fix |
|-------|-------|-----|
| `No such file: /etc/atticd.env` | Missing env file | Create it (see STATUS.md) |
| `Permission denied: /etc/atticd.env` | Wrong permissions | `chmod 600 /etc/atticd.env` |
| `Invalid base64` | Malformed JWT secret | `openssl rand -base64 64` and update env file |
| `Access Denied` (S3) | Wrong R2 credentials | Check key ID and secret in env file |
| `failed to lookup address` (DNS) | Bad R2 endpoint URL | Verify `ATTIC_SERVER_STORAGE__ENDPOINT` format |

DNS error note: if `nslookup` works but atticd can't resolve, check if the systemd service has network sandboxing:

```bash
systemctl cat atticd
# Look for: PrivateNetwork=true or RestrictAddressFamilies=
```

### Can't connect from outside

Work through the chain:

```bash
# 1. Is atticd running and listening?
systemctl status atticd
ss -tlnp | grep 8080     # Should show 127.0.0.1:8080

# 2. Is nginx running?
systemctl status nginx
ss -tlnp | grep :80      # Should show *:80

# 3. Does nginx proxy work locally?
curl http://localhost/

# 4. Is the NixOS firewall open?
iptables -L -n | grep -E "80|443"

# 5. Is the Hetzner firewall open?
# Check in Hetzner Cloud Console or: terraform show | grep firewall
```

### R2 upload errors

```bash
# Debug with AWS CLI directly
nix-shell -p awscli2

export AWS_ACCESS_KEY_ID=your_key
export AWS_SECRET_ACCESS_KEY=your_secret

aws s3 ls s3://attic-cache-0 \
  --endpoint-url https://YOUR_ACCOUNT_ID.r2.cloudflarestorage.com

# If this works, atticd should too
# If this fails, the credentials or endpoint URL are wrong
```

### Verify cache hits in CI

After a CI run, check server logs for `.narinfo` GET requests:

```bash
journalctl -u atticd -n 200 | grep narinfo
# You should see: GET /cache-name/<hash>.narinfo
```

A cache hit means Nix fetched a pre-built path from atticd instead of building it. If you only see POST requests (pushes) but no GETs, check that the substituter is configured in CI.

### Useful one-liners

```bash
# All listening ports
ss -tlnp

# Disk space for SQLite and storage
df -h /var/lib/atticd

# What env vars atticd actually sees
systemctl show atticd --property=Environment

# Restart after changing /etc/atticd.env
systemctl restart atticd

# Check the generated systemd service file
systemctl cat atticd
```

---

## SSH Hardening / Non-root Admin User

Currently root logs in directly with an SSH key. This is fine for a personal server but good practice to lock down.

### Create an admin user

In `nixos/configuration.nix`:

```nix
users.users.admin = {
  isNormalUser = true;
  extraGroups = [ "wheel" ];  # wheel = sudo access
  openssh.authorizedKeys.keys = [
    "ssh-ed25519 AAAA... your-key-here"
  ];
};

# Allow wheel users to sudo without password (optional)
security.sudo.wheelNeedsPassword = false;

# Disable root SSH login
services.openssh.settings = {
  PermitRootLogin = "no";
  PasswordAuthentication = false;
};
```

**Important:** Add the admin user and deploy *before* disabling root login. Test that `ssh admin@server` works before you lock yourself out.

### Fail2ban (optional)

```nix
services.fail2ban = {
  enable = true;
  maxretry = 5;
  bantime = "1h";
};
```

Automatically bans IPs with repeated failed SSH attempts.

---

## nixos-anywhere (Future)

Currently the deploy process is:
1. Terraform creates a Hetzner server (Ubuntu)
2. `nixos-infect` converts it to NixOS
3. Copy config + `nixos-rebuild switch`

With `nixos-anywhere`, steps 2 and 3 collapse into one command:

```bash
nix run github:nix-community/nixos-anywhere -- \
  --flake .#rewot-attic-server \
  root@$SERVER_IP
```

It uses `kexec` to boot into a minimal NixOS installer in RAM, partitions the disk (using `disko` for declarative partitioning), and installs your flake-defined system. No nixos-infect needed.

**Prerequisites:**
- A `disko` configuration declaring disk layout (partitions, filesystems, mount points)
- The flake already working with `nixos-rebuild`

**Why bother:**
- Can rebuild the server from scratch with one command
- Disk partitioning is version-controlled
- No manual conversion step
- Foundation for running multiple servers from the same flake

This is Enhancement 8 from the original plan. Worth doing once everything else is solid.
