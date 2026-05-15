terraform {
  required_providers {
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "~> 5"
    }

    hcloud = {
      source = "hetznercloud/hcloud"
      version = "~> 1.58"
    }

    duckdns = {
      source  = "registry.terraform.io/articulate/duckdns"
      version = "~> 0.1"
    }
  }
}

module "nixos_install" {
  source = "./modules/nixos-install"
  target_host = hcloud_server.attic_server.ipv4_address
  ssh_private_key_path = var.ssh_private_key_path
  attic_server_id = hcloud_server.attic_server.id
}


# === Hetzner ===
provider "hcloud" {
  token = var.hcloud_api_token
}

resource "hcloud_ssh_key" "hetzner_root_rewot" {
  name       = "hetzner_root_rewot"
  public_key = file("~/.ssh/hetzner_root.pub")
}

# Firewall to protect the server
# Allow SSH (22), HTTP (80), and HTTPS (443)
resource "hcloud_firewall" "attic_server" {
  name = "attic-server-firewall"

  # SSH access - required for management
  rule {
    direction = "in"
    protocol  = "tcp"
    port      = "22"
    source_ips = [
      "0.0.0.0/0",
      "::/0"
    ]
  }

  # HTTP - for cache access (will upgrade to HTTPS later)
  rule {
    direction = "in"
    protocol  = "tcp"
    port      = "80"
    source_ips = [
      "0.0.0.0/0",
      "::/0"
    ]
  }

  # HTTPS - for secure cache access
  rule {
    direction = "in"
    protocol  = "tcp"
    port      = "443"
    source_ips = [
      "0.0.0.0/0",
      "::/0"
    ]
  }
}

resource "hcloud_primary_ip" "attic_server_pub" {
  name = "attic_server_pub"
  type = "ipv4"
  assignee_type = "server"
  location = "nbg1"
  auto_delete = false
}

resource "hcloud_server" "attic_server" {
  name = "rewot-attic-server"
  image = "ubuntu-24.04"
  server_type = "cx23"
  location = "nbg1"
  public_net {
    ipv4_enabled = true
    ipv6_enabled = true
    ipv4 = hcloud_primary_ip.attic_server_pub.id
  }
  labels = {
    "env": "staging"
  }

  # Attach firewall to server
  firewall_ids = [hcloud_firewall.attic_server.id]
  ssh_keys = [hcloud_ssh_key.hetzner_root_rewot.id]
}

variable "hcloud_api_token" {
  description = "Token for Hetzner API"
  type = string
  sensitive = true
}

# === Cloudflare ===

provider "cloudflare" {
  api_token = var.cloudflare_api_token
}

variable "cloudflare_api_token" {
  description = "Token for R2 Edit"
  type = string
  sensitive = true
}

variable "cloudflare_zone_id" {
  description = "CloudFlare Zone ID"
  type = string
  sensitive = true
}

variable "cloudflare_account_id" {
  description = "CloudFlare Account ID"
  type = string
  sensitive = true
}

resource "cloudflare_r2_bucket" "attic_primary_cache" {
  account_id = var.cloudflare_account_id
  name = "attic-cache-0"
  location = "weur"
}


variable "ssh_private_key_path" {
  description = "Path to SSH private key"
  sensitive = true
  type = string
}

# === DuckDNS ===
provider "duckdns" {
  token = var.duckdns_token
}

resource "duckdns_domain" "attic" {
  domain = "rewot-attic" # -> rewot-attic.duckdns.org
  ip = hcloud_server.attic_server.ipv4_address
}

variable "duckdns_token" {
  description = "Token for duckdns.org"
  type = string
  sensitive = true
}

# === Outputs ===

output "r2_bucket_name" {
  description = "Name of the R2 bucket"
  value = cloudflare_r2_bucket.attic_primary_cache.name
}

output "server_primary_ip" {
  description = "Primary IP Address for Attic"
  value = hcloud_server.attic_server.ipv4_address
}
