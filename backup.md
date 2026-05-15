
### 4.4 Verify Services Are Running

```bash
# Check atticd service
systemctl status atticd

# You should see:
#   Active: active (running)
#   Main PID: XXXXX (atticd)

# Check nginx service
systemctl status nginx

# Check the services are listening
ss -tlnp | grep -E '(8080|80)'
# Should show:
#   LISTEN  127.0.0.1:8080   (atticd)
#   LISTEN  *:80             (nginx)

# Test Attic locally (on the server)
curl -I http://localhost:8080
# Should return HTTP 200 or 404 (not connection refused)

# Test through nginx
curl -I http://localhost
# Same result, proving nginx is proxying correctly
```

### 4.5 Check Logs for Errors

```bash
# Attic service logs
journalctl -u atticd -f

# Look for:
# - "Listening on ..." - Good, server started
# - "Error" or "Failed" - Bad, something's wrong

# Nginx logs
journalctl -u nginx -f

# Common issues:
# - "Connection refused" - Attic not running
# - "502 Bad Gateway" - Attic crashed during request
```

---

## 5. Create Cache and Admin Token

Attic is running, but it has no caches yet. You need to:
1. Create an admin token (permission to do everything)
2. Create a cache (named storage for packages)
3. Configure your local Nix to use the cache

### 5.1 Generate Admin Token

```bash
# On the server
ssh -i ~/.ssh/hetzner_root root@$SERVER_IP

# Generate an admin token with full permissions
# The token is a JWT signed with your HS256 secret
atticadm make-token \
  --sub "admin" \
  --validity "1y" \
  --pull "*" \
  --push "*" \
  --delete "*" \
  --create-cache "*" \
  --configure-cache "*" \
  --configure-cache-retention "*" \
  --destroy-cache "*"
```

**Understanding the flags:**

| Flag | Permission | What it allows |
|------|------------|----------------|
| `--sub "admin"` | Subject claim | Identifies the token (like a username) |
| `--validity "1y"` | Expiration | Token expires in 1 year |
| `--pull "*"` | Read access | Download from any cache |
| `--push "*"` | Write access | Upload to any cache |
| `--create-cache "*"` | Create caches | Make new caches |
| `--destroy-cache "*"` | Delete caches | Remove entire caches |

The `"*"` means "any cache". You could restrict to specific cache names.

**Copy the token output.** It will look like:
```
eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiJhZG1pbiIsImV4cCI6MTc...
```

### 5.2 Decode the Token (Optional but Educational)

Back on your local machine, you can decode the JWT to see what's inside:

```bash
# If you have the pretty-token.py script:
python3 pretty-token.py "YOUR_TOKEN_HERE"

# Or use jq to decode (JWT is just base64):
echo "YOUR_TOKEN_HERE" | cut -d. -f2 | base64 -d 2>/dev/null | jq .
```

You'll see something like:
```json
{
  "sub": "admin",
  "exp": 1756789012,
  "https://jwt.attic.rs/v1": {
    "caches": {
      "*": {
        "r": 1,    // pull (read)
        "w": 1,    // push (write)
        "d": 1,    // delete
        "cc": 1,   // create-cache
        ...
      }
    }
  }
}
```

This is the "payload" part of the JWT - the actual permissions encoded in the token.

### 5.3 Configure Attic Client

On your **local machine**:

```bash
# Get server IP
SERVER_IP=$(terraform -chdir=terraform output -raw server_primary_ip)

# Log in to your Attic server
# "hetzner" is just a name you choose - it's how you'll refer to this server
attic login hetzner "http://$SERVER_IP" YOUR_ADMIN_TOKEN_HERE

# Verify the login worked
attic cache list
# (Should return empty list, no caches yet)
```

The `attic login` command stores the server URL and token in `~/.config/attic/config.toml`.

### 5.4 Create a Cache

```bash
# Create a cache named "ci" (or whatever you prefer)
attic cache create ci

# Verify it was created
attic cache list
# Should show: ci

# Get cache details
attic cache info ci
```

**What is a cache?**

Think of it like a folder:
- One Attic server can have multiple caches
- Each cache has its own access permissions
- Packages in one cache are isolated from others
- You might have: `ci` (read-write for CI), `team-dev` (read-write for team), `public` (read-only for everyone)

### 5.5 Configure Nix to Use the Cache

This tells Nix to look for pre-built packages in your cache before building locally.

```bash
# Add your cache as a substituter
attic use ci

# This modifies ~/.config/nix/nix.conf to add:
# - substituters = http://YOUR_IP ...
# - trusted-public-keys = ci:SIGNING_KEY ...
```

**Verify the configuration:**
```bash
cat ~/.config/nix/nix.conf
# Should include your cache URL
```

**Note:** For the cache to be used, you need to either:
1. Run `nix` commands with `--option` flags, OR
2. Be a trusted user (add yourself to `trusted-users` in `/etc/nix/nix.conf`), OR
3. Run as root

For personal use, adding yourself to trusted users is easiest. On NixOS:
```nix
nix.settings.trusted-users = [ "root" "@wheel" "yourusername" ];
```

On non-NixOS with Nix installed, edit `/etc/nix/nix.conf`:
```
trusted-users = root yourusername
```

---

## 6. End-to-End Test

Now for the real test - actually verifying your cache works. This section is longer than you might expect because **testing a cache properly is surprisingly tricky**. If you test wrong, you'll think it's working when it isn't.

### 6.1 Understanding Substituter Priority (Why Testing is Tricky)

Before we test, you need to understand how Nix chooses where to get packages from. This is crucial - without this knowledge, you might test with `nixpkgs#hello` and think your cache is working when Nix is actually using cache.nixos.org.

**The Substituter Chain**

When Nix needs a package (e.g., `/nix/store/abc123-hello-2.12.1`), it checks substituters **in order**:

```
1. Is it in my local store?           → Yes? Done.
2. Is it in substituter #1?           → Yes? Download from there.
3. Is it in substituter #2?           → Yes? Download from there.
4. ...
5. No substituter has it              → Build from source.
```

**Analogy:** Think of substituters like a list of libraries. Nix asks each library "Do you have this book?" If the first library says yes, it gets the book there and stops asking.

**The default order (after running `attic use ci`):**

```bash
# Check your substituter order
nix config show | grep "^substituters"
# Typical output:
# substituters = http://YOUR_IP https://cache.nixos.org/
```

**The problem:** If `cache.nixos.org` is listed (and it usually is), and you test with a package like `hello` that's in cache.nixos.org, Nix will:
1. Check your cache first - "Does http://YOUR_IP have hello?" - probably no (you haven't pushed it)
2. Check cache.nixos.org - "Does cache.nixos.org have hello?" - yes!
3. Download from cache.nixos.org

Your cache isn't being tested at all!

**What happens if your cache IS listed first AND has the package?**

Even then, there's a subtlety. Nix might have the narinfo cached locally and skip checking your server entirely. This is why proper testing requires:
1. Using a package that definitely isn't in upstream caches
2. Clearing local caches
3. Watching server logs to confirm requests arrive

---

### 6.2 Configure Your Local Machine to Use the Cache

Before testing, let's make sure your local Nix is configured to use your Attic cache.

#### Option A: User-level Configuration (Recommended)

This doesn't require root and only affects your user:

```bash
# The `attic use` command handles this automatically
attic use ci

# Verify it was added
cat ~/.config/nix/nix.conf
```

Expected content in `~/.config/nix/nix.conf`:
```
substituters = http://YOUR_IP/ https://cache.nixos.org/
trusted-public-keys = ci:SIGNING_KEY_HERE cache.nixos.org-1:6NCHdD59X431...
```

**Important:** For user-level substituters to work, you must be a **trusted user**. Check:

```bash
nix config show | grep trusted-users
```

If your username isn't listed, you need to add yourself (requires root):

```bash
# On NixOS, edit configuration.nix:
nix.settings.trusted-users = [ "root" "@wheel" "matei" ];  # Add your username

# On non-NixOS (macOS or Linux with Nix installed):
sudo sh -c 'echo "trusted-users = root matei" >> /etc/nix/nix.conf'
sudo launchctl kickstart -k system/org.nixos.nix-daemon  # macOS
# or
sudo systemctl restart nix-daemon  # Linux
```

#### Option B: System-wide Configuration

For all users on the machine:

```bash
# /etc/nix/nix.conf
substituters = http://YOUR_IP/ https://cache.nixos.org/
trusted-public-keys = ci:SIGNING_KEY_HERE cache.nixos.org-1:6NCHdD59X431...
```

Then restart the Nix daemon:
```bash
sudo systemctl restart nix-daemon  # Linux
sudo launchctl kickstart -k system/org.nixos.nix-daemon  # macOS
```

#### Understanding trusted-public-keys

**Why do we need this?**

Binary caches sign their packages. When Nix downloads a package, it:
1. Downloads the NAR (archive) and signature
2. Verifies the signature against a trusted public key
3. Only uses the package if verification passes

**Analogy:** It's like a wax seal on a letter. The seal proves the letter came from who it claims and wasn't tampered with. The public key is like knowing what the sender's seal looks like.

Without the correct public key in `trusted-public-keys`, Nix will refuse to use packages from your cache (or fall back to building from source).

#### Verify Configuration is Active

```bash
# Show all effective Nix settings
nix config show

# Specifically check substituters
nix config show | grep -E "^(substituters|trusted-public-keys)"

# The output should include your cache URL and signing key
```

---

### 6.3 Building a Test Package NOT in Upstream

Here's the key insight: **any package in nixpkgs is probably already in cache.nixos.org**. To truly test your cache, you need something that isn't there.

#### Option A: Create a Custom Package (Most Reliable)

Let's create a simple derivation that definitely won't be in any upstream cache. Add this to your project's `flake.nix`:

```nix
{
  description = "Attic binary cache infrastructure";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
  };

  outputs = { self, nixpkgs }:
  let
    system = "x86_64-linux";
    pkgs = nixpkgs.legacyPackages.${system};
  in {
    # ... your existing outputs ...

    # Test package for cache validation
    # This will NEVER be in cache.nixos.org because:
    # 1. It's custom to your flake
    # 2. It includes a timestamp/hash unique to your repo
    packages.${system}.cache-test = pkgs.writeShellScriptBin "cache-test" ''
      #!/usr/bin/env bash
      echo "Cache test package"
      echo "Built from: ${self.sourceInfo.narHash or "dirty"}"
      echo "Build time: $(date)"
    '';
  };
}
```

**What's happening here:**
- `writeShellScriptBin` creates a simple derivation with a shell script
- The script content includes `self.sourceInfo.narHash`, which is unique to your flake's current state
- This guarantees the resulting store path is unique to your project

**Why this works:** The store path is determined by the hash of all inputs. Since `self.sourceInfo.narHash` is unique to your repository's state, the resulting derivation is unique. cache.nixos.org has never seen this derivation and never will.

#### Option B: Override an Existing Package

If you don't want to modify your flake, you can create a unique derivation on the command line:

```bash
# Build hello but with a custom environment variable
# The env var changes the build, producing a unique store path
nix build --impure --expr '
  let
    pkgs = import <nixpkgs> {};
  in
  pkgs.hello.overrideAttrs (old: {
    MY_UNIQUE_VAR = "attic-test-${toString builtins.currentTime}";
  })
'
```

**Warning:** The `--impure` flag is needed because `builtins.currentTime` accesses impure system state. This is fine for testing but don't use it in real builds.

#### Option C: Use a Very Recent Package from Unstable

Sometimes nixpkgs has packages that were just added and haven't been built by Hydra yet:

```bash
# Check when a package was last updated on Hydra
# If it's very recent, it might not be cached yet
nix build nixpkgs#some-obscure-package
```

This is unreliable - the package might get cached at any time. Options A or B are better.

**Recommendation:** Use Option A. It's deterministic, always works, and clearly shows you're testing your cache.

---

### 6.4 Push to Cache

Now let's build your test package and push it to your cache.

```bash
# Build the test package (using Option A from above)
nix build .#cache-test

# Check what we built
ls -la result/
# result -> /nix/store/HASH-cache-test

# Get the exact store path
TEST_PATH=$(readlink -f ./result)
echo "Test package path: $TEST_PATH"

# Push to your cache
attic push ci $TEST_PATH

# Expected output:
# Pushing 1 paths to ci...
# cache-test  [============] 100%
```

**What just happened:**
1. Attic read the NAR (Nix ARchive) from your local store
2. Computed the hash and checked if it's already in the cache (it isn't)
3. Split it into chunks (for deduplication)
4. Compressed each chunk with zstd
5. Uploaded chunks to R2
6. Recorded metadata in SQLite on the server

#### Verify It's in the Cache

```bash
# Check the cache has your package
attic cache info ci

# Expected output includes package count:
# Cache: ci
# Public: false
# Packages: 1
# Storage: X bytes

# You can also SSH to the server and check directly
ssh -i ~/.ssh/hetzner_root root@$SERVER_IP \
  "sqlite3 /var/lib/atticd/server.db 'SELECT name FROM objects;'"
# Should include: cache-test
```

#### What's Stored Where?

At this point:
- **R2 bucket**: Contains the compressed NAR chunks
- **SQLite on server**: Contains metadata linking the store path to the chunks
- **Server memory**: The package info is ready to serve

---

### 6.5 Test Cache Hit

This is the moment of truth. We'll delete the package locally and rebuild, verifying it comes from YOUR cache.

#### Step 1: Clear Local State

```bash
# Remove the build result symlink
rm -f ./result

# Find the exact store path
TEST_PATH=$(nix build .#cache-test --print-out-paths)
echo "Store path: $TEST_PATH"

# Delete it from your local Nix store
nix store delete $TEST_PATH

# Verify it's gone
nix path-info $TEST_PATH 2>&1 || echo "Good - package is not in local store"
```

**Important:** If you get a "path is still alive" error, it means something is still referencing the path. Run garbage collection:
```bash
nix-collect-garbage
```

#### Step 2: Start Watching Server Logs

In a **separate terminal**, watch the server logs:

```bash
SERVER_IP=$(terraform -chdir=terraform output -raw server_primary_ip)
ssh -i ~/.ssh/hetzner_root root@$SERVER_IP "journalctl -u atticd -f"
```

You'll see output when requests come in. Look for GET requests with your package's store path.

#### Step 3: Rebuild and Watch

Back in your main terminal:

```bash
# Rebuild with verbose output to see where packages come from
nix build .#cache-test -L --print-build-logs

# The -L flag shows build logs including substitution attempts
```

**What you should see in the server logs:**
```
GET /HASH-cache-test.narinfo HTTP/1.1" 200
GET /nar/CHUNK_HASH HTTP/1.1" 200
```

- The `.narinfo` request asks "Do you have this package?"
- The `/nar/` requests download the actual chunks

**What you should see in your local terminal:**
```
copying path '/nix/store/HASH-cache-test' from 'http://YOUR_IP'...
```

If you see `from 'http://YOUR_IP'`, congratulations - your cache is working!

#### Step 4: Verify the Download Source

For extra confirmation:

```bash
# Check where the package came from
nix path-info --store $TEST_PATH --json | jq .
# Look for the "ca" field - it shows the content address

# Another way - rebuild with trace output
nix build .#cache-test --rebuild -vvv 2>&1 | grep -i "trying"
# Should show attempts to your cache first
```

#### Troubleshooting: Cache Miss When You Expected a Hit

If the package wasn't fetched from your cache:

1. **Check the package is actually in your cache:**
   ```bash
   attic cache info ci
   # Look for package count > 0
   ```

2. **Check your substituter is listed:**
   ```bash
   nix config show | grep substituters
   # Your cache URL should be first
   ```

3. **Check the signature key is trusted:**
   ```bash
   nix config show | grep trusted-public-keys
   # Your cache's key should be listed
   ```

4. **Try with explicit substituter:**
   ```bash
   nix build .#cache-test --substituters "http://$SERVER_IP" --trusted-public-keys "ci:YOUR_KEY"
   ```

5. **Check server is reachable:**
   ```bash
   curl -I "http://$SERVER_IP/"
   # Should return HTTP 200
   ```

---

### 6.6 Measure the Win

Now let's quantify the benefit of your cache.

#### Time Comparison

```bash
# Time a build FROM SCRATCH (no cache, no local copy)
# First, delete the package again
nix store delete $(nix build .#cache-test --print-out-paths)

# Build with NO substituters (forces local build)
time nix build .#cache-test --substituters ""
# Example: real 0m2.456s (small package, mostly Nix overhead)

# Delete again
nix store delete $(nix build .#cache-test --print-out-paths)

# Build WITH your cache
time nix build .#cache-test
# Example: real 0m1.234s (download is faster than rebuild)
```

For our tiny test package, the difference is small. The real savings come with large packages:

```bash
# Try with a larger package (if you have it in your cache)
nix build nixpkgs#ffmpeg  # ~100MB, compiles many codecs
attic push ci ./result

# Then test rebuild time vs cache fetch time
# Cache fetch: seconds
# From-scratch build: potentially 30+ minutes
```

#### Cache Statistics

Check how your cache is performing:

```bash
# Server-side statistics
ssh -i ~/.ssh/hetzner_root root@$SERVER_IP

# Check database size
du -sh /var/lib/atticd/server.db
# Example: 48K (grows with more packages)

# Count objects in cache
sqlite3 /var/lib/atticd/server.db "SELECT COUNT(*) FROM objects;"

# See most recently added packages
sqlite3 /var/lib/atticd/server.db \
  "SELECT name, created_at FROM objects ORDER BY created_at DESC LIMIT 5;"

# Check R2 usage (via Cloudflare dashboard or API)
# R2 charges per GB stored and per request
```

#### What's a Good Cache Hit Rate?

For a personal cache, you should aim for:

| Metric | Good | Great | Notes |
|--------|------|-------|-------|
| **CI cache hit rate** | 70% | 90%+ | Most builds reuse deps |
| **Local dev cache hit** | 50% | 80%+ | Depends on workflow |
| **Space savings** | 2:1 | 5:1 | Dedup + compression |

**How to calculate cache hit rate:**

```bash
# Count cache hits vs misses from server logs
ssh -i ~/.ssh/hetzner_root root@$SERVER_IP

# Count 200 OK responses (cache hits)
journalctl -u atticd --since "today" | grep "200" | wc -l

# Count 404 responses (cache misses - package not found)
journalctl -u atticd --since "today" | grep "404" | wc -l

# Hit rate = 200s / (200s + 404s)
```

#### Real-World Impact

Once your cache has common packages, a fresh `nix develop` in a project should:
- **Without cache:** 5-15 minutes downloading from cache.nixos.org
- **With your cache:** 30s - 2 minutes (your server is likely closer/faster for you)

For CI builds:
- **Without cache:** Every build downloads deps
- **With your cache:** Build artifacts shared between CI runs

---

### 6.7 What You've Learned

By completing this section, you now understand:

1. **Substituter priority** - Nix checks caches in order, first match wins
2. **Why upstream packages don't test your cache** - cache.nixos.org has them already
3. **How to create a guaranteed-unique derivation** - Using `self.sourceInfo` or overrides
4. **How to verify a cache hit** - Server logs and build output
5. **How to measure cache effectiveness** - Timing, hit rates, storage

**Key takeaway:** Testing with the right package is just as important as having the cache running. A false-positive test is worse than no test - you'll think it's working when it isn't, and discover the problem at the worst time (like when CI fails at 2am).

---

## 7. Troubleshooting

### Common Issues and Solutions

#### "Connection refused" when accessing cache

```bash
# Check if Attic is running
systemctl status atticd

# If not running, check why it failed
journalctl -u atticd -e

# Common causes:
# - Missing /etc/atticd.env file
# - Invalid JWT secret format (must be base64)
# - Invalid R2 credentials
```

#### "401 Unauthorized" when pushing

```bash
# Your token might be expired or invalid
# Check token expiration
python3 pretty-token.py "YOUR_TOKEN" | grep exp

# Re-generate token on server
atticadm make-token --sub admin --validity 1y --push "*" --pull "*" --create-cache "*"

# Re-login locally
attic login hetzner "http://$SERVER_IP" NEW_TOKEN
```

#### "502 Bad Gateway" from nginx

```bash
# Attic crashed during the request
# Check logs
journalctl -u atticd -e

# Common causes:
# - Out of memory (unlikely on 4GB)
# - R2 connection timeout
# - Database corruption (rare)

# Restart Attic
systemctl restart atticd
```

#### Uploads fail with "timeout"

```bash
# Large packages might timeout
# Check nginx config allows large bodies
nginx -T | grep client_max_body_size
# Should show 2048M or similar

# Check proxy timeouts
nginx -T | grep proxy_.*_timeout
```

#### Cache misses even though package was pushed

```bash
# Check if the path exists in your cache
attic cache list ci
# Verify the package name appears

# Check Nix is using your substituter
nix config show | grep substituters
# Your cache URL should be listed

# Check trusted-public-keys
nix config show | grep trusted-public-keys
# Your cache's key should be listed

# Try with explicit substituter
nix build nixpkgs#hello --substituters "http://$SERVER_IP"
```

### Useful Debug Commands

```bash
# On server:

# Check Attic is listening
ss -tlnp | grep 8080

# Watch Attic logs in real-time
journalctl -u atticd -f

# Check disk space (SQLite can grow)
df -h /var/lib/atticd

# Inspect SQLite database
sqlite3 /var/lib/atticd/server.db ".tables"
sqlite3 /var/lib/atticd/server.db "SELECT COUNT(*) FROM objects;"

# Check nginx config is valid
nginx -t

# Test Attic directly (bypassing nginx)
curl -v http://127.0.0.1:8080/

# On local machine:

# Check cached Attic config
cat ~/.config/attic/config.toml

# List all Nix substituters in use
nix config show | grep substituters

# Verbose build to see cache activity
nix build nixpkgs#hello -vvv 2>&1 | grep -i "trying"
```

---

## What's Next?

Once you have the basic cache working, consider these enhancements (from your PRD):

1. **HTTPS with Let's Encrypt** - Secure your cache with TLS
2. **CI Integration** - Add cache to GitHub Actions
3. **User Management** - Create read-only tokens for CI, separate admin tokens
4. **Monitoring** - Track cache hit rates and storage usage

Each of these builds on what you've learned here. The foundation is solid - now it's about adding capabilities.

---

## Quick Reference

### Commands Cheat Sheet

```bash
# Get server IP
SERVER_IP=$(terraform -chdir=terraform output -raw server_primary_ip)

# SSH to server
ssh -i ~/.ssh/hetzner_root root@$SERVER_IP

# Deploy configuration
scp -i ~/.ssh/hetzner_root nixos/configuration.nix root@$SERVER_IP:/etc/nixos/
ssh -i ~/.ssh/hetzner_root root@$SERVER_IP "nixos-rebuild switch"

# Generate admin token (on server)
atticadm make-token --sub admin --validity 1y --pull "*" --push "*" --create-cache "*"

# Cache operations (local)
attic login hetzner "http://$SERVER_IP" TOKEN
attic cache create ci
attic cache list
attic push ci ./result
attic use ci

# Debug (on server)
systemctl status atticd
journalctl -u atticd -f
sqlite3 /var/lib/atticd/server.db ".tables"
```

### File Locations

| File | Location | Purpose |
|------|----------|---------|
| NixOS config | `/etc/nixos/configuration.nix` | System configuration |
| Secrets | `/etc/atticd.env` | JWT key, R2 credentials |
| Database | `/var/lib/atticd/server.db` | SQLite metadata |
| Attic logs | `journalctl -u atticd` | Service logs |
| Attic client config | `~/.config/attic/config.toml` | Server URLs and tokens |
| Nix config | `~/.config/nix/nix.conf` | Substituter settings |

---

**You're ready to deploy!** Follow the steps above, and you'll have a working binary cache. Remember: it's okay if things don't work on the first try - that's when you learn the most. Check the logs, understand the error, and fix it.

# Attic Binary Cache Deployment - PRD

## Project Overview

Deploy a self-hosted Attic Nix binary cache on Hetzner Cloud with NixOS to:
1. **Learn Terraform** (highest priority - IaaS infrastructure provisioning)
2. **Learn NixOS** (highest priority - declarative system configuration)
3. **Learn idiomatic Nix** (flakes, follows, packaging patterns)
4. Speed up CI and local builds with binary caching
5. Learn about infrastructure management, JWT auth, and cloud costs

## Approach: MVP First

**Philosophy:** Ship fast, learn by doing, iterate based on real usage.

**Timeline:** 12-15 hours (one weekend) for working cache, then enhance as needed.

---

## Success Criteria

### MVP (Must Have)
- [ ] Working Attic server accessible via HTTPS
- [ ] Can push builds to cache locally
- [ ] Can pull from cache (verified with cache hits in logs)
- [ ] Infrastructure fully managed by Terraform
- [ ] Can explain what each component does

### Enhancements (Nice to Have)
- [ ] GitHub Actions CI uses the cache
- [ ] Build time reduced by >50% in CI
- [ ] Monthly cost under $5 (target: $2)
- [ ] Automated deployment with `nix run .#deploy`
- [ ] Documentation for others to use

---

## Architecture Decisions

### Technology Stack

| Component | Choice | Why |
|-----------|--------|-----|
| **Infrastructure** | Terraform + Hetzner Cloud | Learn Terraform with IaaS (full control vs PaaS) |
| **Compute** | Hetzner CX22 (4GB RAM, 2 vCPU) | Cost-effective (~$6/month), real VPS control |
| **OS** | NixOS (via nixos-infect) | Learn declarative system config, immutable infrastructure |
| **Deployment** | Native NixOS service | systemd service (not containers), learn NixOS modules |
| **Storage (MVP)** | Local disk | Simplest for MVP, migrate to R2 later |
| **Storage (Enhancement)** | Cloudflare R2 | S3-compatible, 10GB free, no egress fees |
| **Database** | SQLite on disk | Simple, free, good enough for personal use |
| **Attic Mode** | Monolithic | Single process (API + GC), simpler |
| **Web Server** | Nginx (reverse proxy) | Port 80 → 8080, HTTPS later with Let's Encrypt |
| **JWT** | HS256 | Simpler than RS256, fine for personal use |

### Cost Estimate

| Service | Resource | Cost/Month |
|---------|----------|------------|
| Hetzner Cloud | CX22 server (4GB RAM, 2 vCPU, 40GB SSD) | €5.83 (~$6.40) |
| Hetzner Cloud | IPv4 address | $0 (included) |
| Hetzner Cloud | 20TB traffic | $0 (included) |
| Storage (MVP) | Local disk | $0 (included in server) |
| R2 (Enhancement) | 10GB storage | $0 (free tier) |
| **Total (MVP)** | | **~$6.40/month** |
| **Total (with R2)** | | **~$7-8/month** |

**Cost vs Fly.io:** +$2-4/month, but you get:
- 4GB RAM vs 256MB (16x more)
- Full IaaS control vs PaaS abstraction
- Better Terraform learning (real infrastructure resources)
- NixOS experience (declarative system management)

---

## Implementation: 6 Phases to MVP (12-15 hours)

### Phase 0: Preparation (30 minutes)

**Goal:** Gather credentials and prepare environment

**Tasks:**
- Create Hetzner Cloud account (https://console.hetzner.cloud/)
- Generate Hetzner API token (read + write permissions)
- Verify SSH key exists: `ls ~/.ssh/id_ed25519.pub`
- Decide server location (nbg1/fsn1/hel1 - pick closest to you)

**Learning:** Cloud provider setup, API token management

**Verify:**
- Hetzner account created
- API token saved securely
- SSH public key ready

---

### Phase 1: Dev Environment (1 hour)

**Goal:** Set up local tools and Terraform configuration

**Tasks:**
- Update `flake.nix`: Add Attic input with `follows` mechanism
- Update `shell.nix`: Add terraform, openssh, nixos-rebuild
- Create `.envrc.example` with HCLOUD_TOKEN template
- Create `.envrc` with actual token
- Create `terraform/` directory structure
- Create `terraform/versions.tf` with hcloud provider
- Run `terraform init`

**Learning:** Nix flake inputs, `follows` deduplication, Terraform provider setup

**Verify:**
- `nix develop` works
- `attic --version` shows version (from flake input)
- `terraform --version` works
- `terraform init` downloads hcloud provider

---

### Phase 2: Terraform Infrastructure (2 hours)

**Goal:** Provision Hetzner server and install NixOS

**Tasks:**
- Create `terraform/variables.tf` (server location, type, SSH key path)
- Create `terraform/main.tf`:
  - `hcloud_ssh_key` resource (your public key)
  - `hcloud_firewall` resource (allow SSH port 22, HTTP port 80)
  - `hcloud_server` resource (CX22, Ubuntu 24.04)
- Create `terraform/cloud-init.yaml` (nixos-infect bootstrap script)
- Create `terraform/outputs.tf` (server IP, SSH command, Attic URL)
- Run `terraform plan` (review: should create 3 resources)
- Run `terraform apply`
- Wait ~5 minutes for nixos-infect to convert Ubuntu → NixOS
- Verify: `ssh root@<IP> nixos-version`

**Learning:** Terraform resources, dependencies, cloud-init, nixos-infect

**Verify:**
- `terraform plan` shows 3 resources to create
- `terraform apply` succeeds
- Can SSH to server: `ssh root@<SERVER_IP>`
- Server runs NixOS: `nixos-version` output
- Hetzner console shows server running

---

### Phase 3: NixOS Configuration (1.5 hours)

**Goal:** Create NixOS system configuration for Attic

**Tasks:**
- Create `nixos/` directory
- Create `nixos/configuration.nix`:
  - Basic system config (hostname, firewall)
  - SSH server with key-only auth
  - Attic service via NixOS module (`services.atticd`)
  - Nginx reverse proxy (80 → 8080)
  - System packages (vim, htop, attic-client)
- Create `nixos/attic-secrets.env.example` (JWT secret template)
- Generate JWT signing secret: `openssl rand -base64 64`
- Update flake.lock: `nix flake update`

**Learning:** NixOS modules, systemd services, secrets management, nginx config

**Verify:**
- `nix flake check` passes
- configuration.nix syntax valid
- Secret template exists

---

### Phase 4: Deploy NixOS Configuration (1 hour)

**Goal:** Deploy Attic service to server

**Tasks:**
- Create `/etc/atticd.env` on server with JWT secret
- Copy `nixos/configuration.nix` to server: `/etc/nixos/configuration.nix`
- SSH to server and run `nixos-rebuild switch`
- Check service status: `systemctl status atticd`
- Test locally on server: `curl http://localhost:8080`
- Test from your machine: `curl http://<SERVER_IP>`

**Learning:** nixos-rebuild, systemd service management, remote deployment

**Verify:**
- `systemctl status atticd` shows "active (running)"
- `curl http://localhost:8080` returns Attic response (on server)
- `curl http://<SERVER_IP>` works from local machine
- `journalctl -u atticd` shows no errors

---

### Phase 5: JWT & Cache Creation (1 hour)

**Goal:** Generate admin token and create first cache

**Tasks:**
- SSH to server
- Generate admin token: `atticadm make-token` (with full permissions)
- Copy token to local machine
- Verify token with `python3 pretty-token.py <token>`
- Configure Attic client: `attic login hetzner http://<SERVER_IP> <token>`
- Create cache: `attic cache create ci-cache`
- Configure Nix substituter: `attic use ci-cache`
- Verify `~/.config/nix/nix.conf` updated

**Learning:** JWT token generation, Attic client config, Nix substituters

**Verify:**
- `attic cache list` shows "ci-cache"
- `attic cache info ci-cache` shows cache details
- Token decodes correctly
- Nix config has substituter entry

---

### Phase 6: End-to-End Test (1 hour)

**Goal:** Verify the entire cache works

**Test Flow:**
1. Build locally: `nix build nixpkgs#hello`
2. Push to cache: `attic push ci-cache ./result`
3. Verify on server: `ssh root@<IP> ls -lh /var/lib/atticd/storage/`
4. Clean local: `nix-collect-garbage -d && rm ./result`
5. Rebuild: `nix build nixpkgs#hello` (should use cache)
6. Check server logs: `ssh root@<IP> journalctl -u atticd -n 50`
7. Verify cache hit (look for GET requests in logs)

**Success Metrics:**
- Push succeeds, files appear in `/var/lib/atticd/storage/`
- Rebuild is significantly faster (cache hit)
- Server logs show HTTP requests
- Database grows: `du -sh /var/lib/atticd/server.db`

**🎉 You now have a working binary cache on Hetzner with NixOS!**

---

## Enhancement Track (Do Later)

### Enhancement 1: HTTPS with Let's Encrypt (2 hours)

**When:** HTTP works but you want secure connections

**What:**
- Add `security.acme` configuration to NixOS
- Update nginx virtualHost with `enableACME = true`
- Add email for Let's Encrypt notifications
- Update Attic client URLs to https://
- Test automatic certificate renewal

**Learning:** ACME protocol, certificate lifecycle, NixOS ACME module

**Success:** HTTPS access, automatic cert renewal, A+ SSL rating

---

### Enhancement 2: SSH Hardening & User Management (1 hour)

**When:** Want better security and non-root access

**What:**
- Create admin user in configuration.nix
- Add SSH keys declaratively
- Disable root SSH login (force admin + sudo)
- Add fail2ban for brute force protection

**Learning:** NixOS user management, SSH security, declarative config

**Success:** No root login, admin user with sudo, failed login protection

---

### Enhancement 3: Cloudflare R2 Storage Backend (2 hours)

**When:** Want to separate compute/storage or run out of disk space

**What:**
- Add `cloudflare` provider to Terraform
- Create `cloudflare_r2_bucket` resource
- Generate R2 API credentials
- Update Attic config to use S3 backend
- Migrate existing NARs (optional)

**Learning:** Multi-cloud Terraform, S3 protocol, storage backends

**Success:** Attic using R2, local disk freed up, cost still <$8/month

---

### Enhancement 4: Private Networking (3 hours)

**When:** Want to learn networking concepts or add more servers

**What:**
- Create `hcloud_network` resource (10.0.0.0/16)
- Create `hcloud_network_subnet` (10.0.1.0/24)
- Attach server to private network
- Update firewall rules for private/public separation
- Learn CIDR notation and subnetting

**Learning:** CIDR planning, VPC concepts, network segmentation

**Success:** Server has both public and private IPs, understand networking

---

### Enhancement 5: CI Integration (2 hours)

**When:** Want faster GitHub Actions builds

**What:**
- Generate read-only token for CI
- Create `.github/workflows/ci.yml`
- Configure Nix to use cache in CI
- Measure build time improvements
- Add cache push workflow for main branch

**Learning:** CI/CD patterns, build optimization, GitHub Actions

**Success:** >50% faster CI builds, automated cache pushes

---

### Enhancement 6: Advanced Firewall & Security (2 hours)

**When:** Want production-grade security

**What:**
- Separate firewall rules for SSH vs HTTP traffic
- Add SSH rate limiting
- Restrict SSH to specific IPs (if possible)
- Add security.auditd for system monitoring
- Configure automatic security updates

**Learning:** Defense-in-depth, attack surface reduction, security auditing

**Success:** Hardened server, minimal attack surface, security monitoring

---

### Enhancement 7: Monitoring & Backups (3 hours)

**When:** Want production reliability

**What:**
- Configure database backups to R2
- Add Prometheus metrics export from Attic
- Set up Grafana dashboard (or Netdata)
- Add UptimeRobot for uptime monitoring
- Set up cost alerts in Hetzner

**Learning:** Observability, disaster recovery, SRE practices

**Success:** Automated backups, metrics visibility, uptime monitoring

---

### Enhancement 8: Switch to nixos-anywhere (3-4 hours)

**When:** Want fully declarative deployment or need advanced disk management

**What:**
- Learn disko for declarative disk configuration
- Create disk-config.nix (partitions, filesystems, mount points)
- Add nixos-anywhere to flake inputs
- Update Terraform to provision minimal Linux (or keep Ubuntu)
- Deploy using `nix run github:nix-community/nixos-anywhere -- --flake .#attic-server root@IP`
- Test rebuilding server from scratch

**Learning:** Advanced NixOS deployment, disko configuration, kexec, declarative partitioning

**Why this is valuable:**
- Fully reproducible deployments (can rebuild server identically)
- Learn industry-standard NixOS deployment tool
- Prepare for advanced setups (encryption, ZFS, LVM)
- Better for managing multiple servers
- Understand the difference between "conversion" (nixos-infect) vs "clean install" (nixos-anywhere)

**Success:** Can destroy and recreate server with single command, understand disko, fully declarative infrastructure

---

## Learning Objectives

### Terraform (Primary)

**Core Concepts:**
- Resource declarations and dependencies
- State management (what, where, why)
- Variables and outputs
- Provider configuration
- Plan → Apply workflow

**Questions to Answer:**
- What is Terraform state?
- How do resources reference each other?
- What happens during `terraform plan` vs `apply`?
- How do you manage secrets in Terraform?

### Nix (Primary)

**Core Concepts:**
- Flake structure (inputs, outputs, systems)
- The `follows` mechanism
- Building OCI images
- Configuration generation
- Evaluation vs build phases

**Questions to Answer:**
- What is a Nix derivation?
- Why use `follows` for inputs?
- How does Nix achieve reproducibility?
- What's the difference between evaluation and build time?

### Secondary Learning

**Binary Caches:**
- How substituters work
- Cache hit vs miss
- Signature verification
- Upload strategies

**JWT:**
- Token structure (header, payload, signature)
- HS256 vs RS256
- Claims and permissions
- Token lifecycle

**Infrastructure:**
- Container deployment
- Cloud costs and optimization
- Monitoring and logging
- Disaster recovery

---

## Security Checklist

- [ ] Never commit secrets to Git (.envrc in .gitignore)
- [ ] Use Fly.io secrets for runtime environment
- [ ] Use separate tokens for CI (read-only) vs admin (read-write)
- [ ] Set appropriate JWT expiration times
- [ ] Use HTTPS (Fly.io provides this automatically)
- [ ] Pin Terraform provider versions
- [ ] Review `terraform plan` before `apply`
- [ ] Keep Nix flake inputs pinned with lock file
- [ ] Monitor for Attic security advisories

---

## Resources

### Terraform + Hetzner
- [Hetzner Cloud Provider](https://registry.terraform.io/providers/hetznercloud/hcloud/latest/docs) - Official Terraform provider for Hetzner Cloud
- [Deploying NixOS using Terraform](https://nix.dev/tutorials/nixos/deploying-nixos-using-terraform.html) - Official nix.dev tutorial
- [Declarative Deployment Guide](https://jonascarpay.com/posts/2022-09-19-declarative-deployment.html) - Comprehensive Terraform + NixOS integration patterns

### NixOS on Hetzner
- [Install NixOS on Hetzner Cloud](https://wiki.nixos.org/wiki/Install_NixOS_on_Hetzner_Cloud) - Official NixOS wiki guide
- [nixos-infect](https://github.com/elitak/nixos-infect) - Script to convert Ubuntu to NixOS
- [NixOS Manual](https://nixos.org/manual/nixos/stable/) - Complete NixOS reference

### Attic Binary Cache
- [Attic Repository](https://github.com/zhaofengli/attic) - Source code and documentation
- [Attic Docs](https://docs.attic.rs/) - Official documentation
- [Deploying to NixOS](https://docs.attic.rs/admin-guide/deployment/nixos.html) - NixOS-specific deployment guide
- [Attic NixOS Module](https://github.com/zhaofengli/attic/blob/main/nixos/atticd.nix) - Source of the NixOS module

### Nix Flakes & Packaging
- [Nix Flakes Guide](https://nixos.wiki/wiki/Flakes) - Introduction to Nix flakes
- [Practical Nix Flake Anatomy](https://vtimofeenko.com/posts/practical-nix-flake-anatomy-a-guided-tour-of-flake.nix/) - Deep dive into flake structure
- [Nix Pills](https://nixos.org/guides/nix-pills/) - Learn Nix fundamentals

### GitHub Actions (for Enhancement 5)
- [attic-action](https://github.com/ryanccn/attic-action) - GitHub Action for Attic
- [install-nix-action](https://github.com/cachix/install-nix-action) - Install Nix in CI

### Cloudflare (for Enhancement 3)
- [Cloudflare Provider](https://registry.terraform.io/providers/cloudflare/cloudflare/latest/docs) - Terraform provider for Cloudflare
- [Cloudflare R2 Examples](https://developers.cloudflare.com/r2/examples/terraform/) - Terraform examples for R2

---

## Detailed Plan

See [plan file](/home/matei/.claude/plans/iridescent-popping-lovelace.md) for detailed implementation steps and architecture diagrams.
