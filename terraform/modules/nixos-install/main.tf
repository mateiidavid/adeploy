# Convert an existing server into a NixOS installation
# Copyright and credit: https://guillaumebogard.dev/posts/declarative-server-management-with-nix/#23-the-magic-of-nixos-infect

resource "null_resource" "nixos_install" {
  triggers = {
    attic_server_id = var.attic_server_id
  }

  connection {
    type = "ssh"
    user = var.ssh_user
    host = var.target_host
    timeout = var.ssh_timeout
    private_key = file(var.ssh_private_key_path)
  }

  provisioner "remote-exec" {
    inline = [
      # TODO: remove this when regression is fixed
      # "curl https://raw.githubusercontent.com/elitak/nixos-infect/master/nixos-infect | PROVIDER=hetznercloud NIX_CHANNEL=nixos-25.11 bash 2>&1 | tee /tmp/infect.log"
      # see: https://github.com/elitak/nixos-infect/issues/255
      "curl https://raw.githubusercontent.com/elitak/nixos-infect/36f48d8feb89ca508261d7390355144fc0048932/nixos-infect | PROVIDER=hetznercloud NIX_CHANNEL=nixos-25.11 bash 2>&1 | tee /tmp/infect.log"
    ]
  }
}

variable "target_host" {
  description = "IP address of server to infect"
  type = string
}

variable "ssh_user" {
  description = "SSH user (typically 'root' for fresh servers)"
  type = string
  default = "root"
}

variable "ssh_timeout" {
  description = "SSH connect timeout"
  type = string
  default = "10m"
}

variable "ssh_private_key_path" {
  description = "Path to SSH private key"
  sensitive = true
  type = string
}

variable "attic_server_id" {
  description = "Server ID to trigger reinstall on server recreation"
  type = string
}
