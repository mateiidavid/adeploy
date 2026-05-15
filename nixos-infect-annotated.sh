#! /usr/bin/env bash

# nixos-infect: Convert any Linux distribution into NixOS
# ========================================================
#
# HIGH-LEVEL OVERVIEW:
# This script performs a live conversion of a running Linux system (Ubuntu, Debian, etc.)
# into NixOS without reinstalling. It does this by:
#   1. Installing Nix package manager on the existing system
#   2. Generating NixOS configuration files (configuration.nix, hardware-configuration.nix)
#   3. Building a complete NixOS system using those configs
#   4. Replacing the bootloader to boot into NixOS
#   5. Using "lustration" to clean up the old system on next boot
#
# More info at: https://github.com/elitak/nixos-infect

# BASH: "set -e" means exit immediately if any command fails (non-zero exit code)
# BASH: "set -o pipefail" means a pipeline fails if ANY command in it fails (not just the last one)
# Example: "false | true" would succeed without pipefail, but fail with it
set -e -o pipefail

# ============================================================================
# PROVIDER DETECTION
# ============================================================================

autodetectProvider() {
  # Different cloud providers (Hetzner, DigitalOcean, AWS Lightsail, etc.) need
  # slightly different configurations (networking, boot params, etc.)
  # This function detects which provider we're running on

  if [ -e /etc/hetzner-build ]; then
    PROVIDER="hetznercloud"
  fi
  # Note: Other providers are detected via environment variables set by the user
}

# ============================================================================
# NIXOS CONFIGURATION GENERATION
# ============================================================================

makeConf() {
  # Generates the main NixOS configuration file: /etc/nixos/configuration.nix
  # This is the declarative config that defines your entire system

  # Skip if config already exists (don't overwrite user's config)
  [[ -e /etc/nixos/configuration.nix ]] && return 0

  # AWS Lightsail needs special handling (uses Amazon's pre-made NixOS config)
  if [ "$PROVIDER" = "lightsail" ]; then
    makeLightsailConf
    return 0
  fi

  # BASH PATTERN: Heredocs
  # The script uses "heredocs" extensively: <<EOF ... EOF
  # - "<<EOF" (unquoted): Variables like $foo are expanded (interpolated)
  # - "<<"EOF" (quoted): Variables are NOT expanded, taken literally
  # - The EOF marker must be on its own line with no leading spaces

  mkdir -p /etc/nixos

  # -------------------------------------------------------------------------
  # SSH KEY EXTRACTION: Find and copy SSH authorized_keys
  # -------------------------------------------------------------------------
  # BASH: "local IFS=$'\n'" sets the Internal Field Separator to newline only
  # This means splitting on newlines, not spaces - important for paths with spaces
  local IFS=$'\n'

  # Try multiple locations where SSH keys might be stored
  for trypath in /root/.ssh/authorized_keys /home/$SUDO_USER/.ssh/authorized_keys $HOME/.ssh/authorized_keys; do
      # BASH: [[ -r "$trypath" ]] tests if file exists AND is readable
      [[ -r "$trypath" ]] \
      # BASH: sed -E uses extended regex. This complex regex extracts SSH public keys:
      # It removes comment-only lines and extracts the key type + key + optional comment
      && keys=$(sed -E 's/^[^#].*[[:space:]]((sk-ssh|sk-ecdsa|ssh|ecdsa)-[^[:space:]]+)[[:space:]]+([^[:space:]]+)([[:space:]]*.*)$/\1 \3\4/' "$trypath") \
      # BASH: [[ ! -z "$keys" ]] checks if $keys is NOT empty
      && [[ ! -z "$keys" ]] \
      && break  # Stop at first valid key file found
  done

  local network_import=""

  # -------------------------------------------------------------------------
  # PROVIDER-SPECIFIC BOOT PARAMETERS
  # -------------------------------------------------------------------------
  # Some providers (like Hostinger) require specific kernel parameters for their
  # serial console to work properly. These params tell the kernel to output to
  # both the VGA console (tty1) and serial port (ttyS0)
  if [ "$PROVIDER" = "hostinger" ]; then
    # BASH HEREDOC: Note the indentation is preserved in the output
    kernel_params=$(cat << EOF
      boot.kernelParams = [
        "console=tty1"
        "console=ttyS0,115200"
      ];
EOF
    )
  else
    kernel_params=""
    fi

  # If the provider needs custom networking config, reference it in imports
  [[ -n "$doNetConf" ]] && network_import="./networking.nix # generated at runtime by nixos-infect"

  # -------------------------------------------------------------------------
  # GENERATE MAIN CONFIGURATION.NIX
  # -------------------------------------------------------------------------
  # NIXOS CONCEPT: configuration.nix is the declarative system configuration
  # It imports other configs, enables services, sets users, etc.
  # NixOS reads this file and builds a complete system from it

  # BASH: "cat > file <<EOF" writes everything until EOF into the file
  # Variables like $network_import will be expanded because EOF is unquoted
  cat > /etc/nixos/configuration.nix << EOF
{ ... }: {
  # NIXOS: imports list pulls in other config modules
  # - hardware-configuration.nix: Auto-detected hardware settings
  # - networking.nix: Static network config (for some providers)
  # - NIXOS_IMPORT: Optional user-provided config from env var
  imports = [
    ./hardware-configuration.nix
    $network_import
    $NIXOS_IMPORT
  ];

  # Workaround for Nix issue #8502 (logrotate config check fails on some systems)
  services.logrotate.checkConfig = false;

  # NIXOS: Boot config
  boot.tmp.cleanOnBoot = true;  # Clean /tmp on every boot

  # NIXOS: zramSwap creates compressed RAM-based swap (useful for low-memory VMs)
  # The ${zramswap} variable will be "true" or "false" based on existing swap detection
  zramSwap.enable = ${zramswap};

  # NIXOS: Networking config
  # BASH: $(hostname -s) is command substitution - runs the command and inserts output
  networking.hostName = "$(hostname -s)";  # Short hostname (without domain)
  networking.domain = "$(hostname -d)";    # Domain name

  # NIXOS: Enable SSH server (critical - without this you'd be locked out!)
  services.openssh.enable = true;

  # NIXOS: Set root's authorized SSH keys
  # BASH: Complex while-read loop processes the SSH keys:
  users.users.root.openssh.authorizedKeys.keys = [$(while read -r line; do
    # Remove Windows carriage returns (\r) that might be in the file
    line=$(echo -n "$line" | sed 's/\r//g')
    # Trim leading/trailing whitespace using xargs (clever trick!)
    trimmed_line=$(echo -n "$line" | xargs)
    # NIXOS: Each key wrapped in '' (Nix multi-line string syntax)
    echo -n "''$trimmed_line'' "
  done <<< "$keys")];  # BASH: <<< is a "here-string" - feeds $keys to while loop's stdin

  # NIXOS: stateVersion pins the NixOS release for compatibility
  # This prevents breaking changes when upgrading - doesn't pin packages, just system behavior
  system.stateVersion = "23.11";

  $kernel_params
}
EOF

  # -------------------------------------------------------------------------
  # BOOTLOADER CONFIGURATION
  # -------------------------------------------------------------------------
  # NIXOS BOOTLOADER CONCEPTS:
  # - GRUB: Traditional bootloader, works with both BIOS and EFI
  # - EFI: Modern firmware interface (replaced BIOS on newer systems)
  # - ESP: EFI System Partition - special FAT32 partition for EFI bootloader files
  #
  # NixOS needs to know:
  # 1. Are we using EFI or legacy BIOS?
  # 2. Where is the boot partition mounted?
  # 3. Which disk to install the bootloader on?

  if isEFI; then
    # EFI SYSTEM DETECTED
    # Check where the ESP (EFI System Partition) is mounted
    if [[ $bootFs == /boot ]]; then
      # ESP mounted directly at /boot (common setup)
      bootcfg=$(cat << EOF
  boot.loader.grub = {
    efiSupport = true;                # Enable EFI support in GRUB
    efiInstallAsRemovable = true;     # Install to fallback location (works on more systems)
    device = "nodev";                 # "nodev" = don't install to MBR (EFI doesn't use MBR)
  };
  # NIXOS: fileSystems defines mount points
  # ESP must be mounted as vfat (FAT32) filesystem
  fileSystems."$bootFs" = { device = "$esp"; fsType = "vfat"; };
EOF
)
    else
      # ESP mounted at /boot/efi (another common setup)
      bootcfg=$(cat << EOF
  boot.loader = {
    efi.efiSysMountPoint = "/boot/efi";  # Tell NixOS where ESP is mounted
    grub = {
      efiSupport = true;
      efiInstallAsRemovable = true;
      device = "nodev";
    };
  };
  fileSystems."$bootFs" = { device = "$esp"; fsType = "vfat"; };
EOF
)
    fi
  else
    # LEGACY BIOS SYSTEM
    # Install GRUB to the MBR of the disk (e.g., /dev/sda)
    bootcfg=$(cat << EOF
  boot.loader.grub.device = "$grubdev";
EOF
)
  fi

  # -------------------------------------------------------------------------
  # KERNEL MODULES FOR VIRTUALIZED ENVIRONMENTS
  # -------------------------------------------------------------------------
  # Most VPS/cloud systems run on virtual hardware (KVM, Xen, VMware)
  # These kernel modules provide drivers for virtual disks and devices

  # BASH: Parentheses create an array in bash
  availableKernelModules=('"ata_piix"' '"uhci_hcd"' '"xen_blkfront"')
  if isX86_64; then
    # BASH: += appends to array
    availableKernelModules+=('"vmw_pvscsi"')  # VMware paravirtual SCSI driver
  fi

  # -------------------------------------------------------------------------
  # GENERATE HARDWARE-CONFIGURATION.NIX
  # -------------------------------------------------------------------------
  # NIXOS CONCEPT: hardware-configuration.nix contains hardware-specific settings
  # It's usually auto-generated by nixos-generate-config
  # This script manually creates it based on the detected system

  cat > /etc/nixos/hardware-configuration.nix << EOF
{ modulesPath, ... }:
{
  # NIXOS: Import the QEMU guest profile (optimizations for VMs)
  imports = [ (modulesPath + "/profiles/qemu-guest.nix") ];

  # Insert bootloader config generated above
$bootcfg

  # NIXOS: Boot process concepts:
  # - initrd (initial ramdisk): Temporary root filesystem loaded before real root
  # - availableKernelModules: Modules compiled into initrd for boot
  # - kernelModules: Additional modules to load during boot
  boot.initrd.availableKernelModules = [ ${availableKernelModules[@]} ];
  boot.initrd.kernelModules = [ "nvme" ];  # NVMe support for modern SSDs

  # NIXOS: Define the root filesystem
  # rootfsdev: Block device (e.g., /dev/sda1)
  # rootfstype: Filesystem type (ext4, xfs, etc.)
  fileSystems."/" = { device = "$rootfsdev"; fsType = "$rootfstype"; };

  # Swap config (if any detected)
  $swapcfg
}
EOF

  # Generate networking.nix if needed (for providers with static network config)
  [[ -n "$doNetConf" ]] && makeNetworkingConf || true
}

# ============================================================================
# AWS LIGHTSAIL CONFIGURATION
# ============================================================================

makeLightsailConf() {
  # AWS Lightsail uses Amazon's pre-built NixOS image config
  # We just need to override the boot device

  mkdir -p /etc/nixos
  cat > /etc/nixos/configuration.nix << EOF
{ config, pkgs, modulesPath, lib, ... }:
{
  # NIXOS: Import Amazon's NixOS image config (has all AWS-specific settings)
  imports = [ "\${modulesPath}/virtualisation/amazon-image.nix" ];

  # NIXOS: lib.mkForce overrides the default value with high priority
  # Lightsail uses NVMe drives, not the default /dev/xvda
  boot.loader.grub.device = lib.mkForce "/dev/nvme0n1";
}
EOF
    [[ -n "$doNetConf" ]] && makeNetworkingConf || true
}

# ============================================================================
# NETWORK CONFIGURATION GENERATION
# ============================================================================

makeNetworkingConf() {
  # NETWORKING CONCEPT:
  # Some cloud providers use static IP config instead of DHCP
  # This function extracts current network settings and writes them to networking.nix
  # so NixOS boots with the same IP configuration

  # BASH: local IFS=$'\n' - see earlier explanation
  local IFS=$'\n'

  # -------------------------------------------------------------------------
  # DETECT PRIMARY NETWORK INTERFACE (eth0)
  # -------------------------------------------------------------------------
  # BASH: Pipe chain explanation:
  # - "ip address show": List all network interfaces
  # - "grep '^2:'": Find line starting with "2:" (usually first real interface after loopback)
  # - "awk -F': '": Split on ": " delimiter and print second field (interface name)
  eth0_name=$(ip address show | grep '^2:' | awk -F': ' '{print $2}')

  # Extract IPv4 addresses
  # BASH: sed -r uses extended regex
  # This regex parses "inet 10.0.0.5/24" and converts to Nix format:
  # { address="10.0.0.5"; prefixLength=24; }
  eth0_ip4s=$(ip address show dev "$eth0_name" | grep 'inet ' | sed -r 's|.*inet ([0-9.]+)/([0-9]+).*|{ address="\1"; prefixLength=\2; }|')

  # Extract IPv6 addresses (same pattern)
  eth0_ip6s=$(ip address show dev "$eth0_name" | grep 'inet6 ' | sed -r 's|.*inet6 ([0-9a-f:]+)/([0-9]+).*|{ address="\1"; prefixLength=\2; }|' || '')

  # Extract default gateway for IPv4
  gateway=$(ip route show dev "$eth0_name" | grep default | sed -r 's|default via ([0-9.]+).*|\1|')

  # Extract default gateway for IPv6
  gateway6=$(ip -6 route show dev "$eth0_name" | grep default | sed -r 's|default via ([0-9a-f:]+).*|\1|' || true)

  # Extract MAC address (used for udev rules to ensure consistent interface naming)
  ether0=$(ip address show dev "$eth0_name" | grep link/ether | sed -r 's|.*link/ether ([0-9a-f:]+) .*|\1|')

  # -------------------------------------------------------------------------
  # DETECT SECONDARY NETWORK INTERFACE (eth1) IF PRESENT
  # -------------------------------------------------------------------------
  eth1_name=$(ip address show | grep '^3:' | awk -F': ' '{print $2}')||true
  if [ -n "$eth1_name" ];then
    # Same extraction process as eth0
    eth1_ip4s=$(ip address show dev "$eth1_name" | grep 'inet ' | sed -r 's|.*inet ([0-9.]+)/([0-9]+).*|{ address="\1"; prefixLength=\2; }|')
    eth1_ip6s=$(ip address show dev "$eth1_name" | grep 'inet6 ' | sed -r 's|.*inet6 ([0-9a-f:]+)/([0-9]+).*|{ address="\1"; prefixLength=\2; }|' || '')
    ether1=$(ip address show dev "$eth1_name" | grep link/ether | sed -r 's|.*link/ether ([0-9a-f:]+) .*|\1|')

    # Generate Nix config fragment for eth1
    interfaces1=$(cat << EOF
      $eth1_name = {
        ipv4.addresses = [$(for a in "${eth1_ip4s[@]}"; do echo -n "
          $a"; done)
        ];
        ipv6.addresses = [$(for a in "${eth1_ip6s[@]}"; do echo -n "
          $a"; done)
        ];
        };
EOF
)
    # UDEV RULE: Match interface by MAC address and assign consistent name
    extraRules1="ATTR{address}==\"${ether1}\", NAME=\"${eth1_name}\""
  else
    interfaces1=""
    extraRules1=""
  fi

  # -------------------------------------------------------------------------
  # EXTRACT DNS NAMESERVERS
  # -------------------------------------------------------------------------
  # BASH: "readarray" reads lines into an array
  # Parse /etc/resolv.conf to extract nameserver IPs
  # Replace localhost addresses (127.x.x.x, ::1) with Google DNS (8.8.8.8)
  readarray nameservers < <(grep ^nameserver /etc/resolv.conf | sed -r \
    -e 's/^nameserver[[:space:]]+([0-9.a-fA-F:]+).*/"\1"/' \
    -e 's/127[0-9.]+/8.8.8.8/' \
    -e 's/::1/8.8.8.8/' )

  # -------------------------------------------------------------------------
  # PREDICTABLE INTERFACE NAMES
  # -------------------------------------------------------------------------
  # NETWORKING CONCEPT: systemd can use "predictable" names (enp0s3) or classic (eth0)
  # If current interface uses eth*, disable predictable naming to keep it
  if [[ "$eth0_name" = eth* ]]; then
    predictable_inames="usePredictableInterfaceNames = lib.mkForce false;"
  else
    predictable_inames="usePredictableInterfaceNames = lib.mkForce true;"
  fi

  # -------------------------------------------------------------------------
  # WRITE NETWORKING.NIX
  # -------------------------------------------------------------------------
  cat > /etc/nixos/networking.nix << EOF
{ lib, ... }: {
  # This file was populated at runtime with the networking
  # details gathered from the active system.
  networking = {
    nameservers = [ ${nameservers[@]} ];
    defaultGateway = "${gateway}";
    defaultGateway6 = {
      address = "${gateway6}";
      interface = "${eth0_name}";
    };
    # NIXOS: Disable DHCP - we're using static configuration
    dhcpcd.enable = false;
    $predictable_inames
    interfaces = {
      $eth0_name = {
        ipv4.addresses = [$(for a in "${eth0_ip4s[@]}"; do echo -n "
          $a"; done)
        ];
        ipv6.addresses = [$(for a in "${eth0_ip6s[@]}"; do echo -n "
          $a"; done)
        ];
        # Add explicit routes to the gateway (needed on some providers)
        ipv4.routes = [ { address = "${gateway}"; prefixLength = 32; } ];
        ipv6.routes = [ { address = "${gateway6}"; prefixLength = 128; } ];
      };
      $interfaces1
    };
  };
  # UDEV: Ensure network interfaces get consistent names based on MAC address
  services.udev.extraRules = ''
    ATTR{address}=="${ether0}", NAME="${eth0_name}"
    $extraRules1
  '';
}
EOF
}

# ============================================================================
# SWAP DETECTION AND MANAGEMENT
# ============================================================================

checkExistingSwap() {
  # Check if system already has swap configured
  # BASH: swapon --show lists active swap with format: NAME TYPE SIZE USED PRIO
  SWAPSHOW=$(swapon --show --noheadings --raw)

  # Default: enable zram swap (compressed RAM-based swap)
  zramswap=true
  swapcfg=""

  if [[ -n "$SWAPSHOW" ]]; then
    # Extract swap device name (first column)
    # BASH: ${SWAPSHOW%% *} removes everything after first space (gets first field)
    SWAP_DEVICE="${SWAPSHOW%% *}"

    # If swap is a real device (not a file), configure it in NixOS
    if [[ "$SWAP_DEVICE" == "/dev/"* ]]; then
      zramswap=false  # Disable zram if we have real swap
      swapcfg="swapDevices = [ { device = \"${SWAP_DEVICE}\"; } ];"
      NO_SWAP=true    # Don't create temporary swap during installation
    fi
  fi
}

makeSwap() {
  # SWAP CONCEPT: Why create temporary swap?
  # Building NixOS can use a lot of memory. Small VMs (512MB) might run out.
  # This creates a 1GB temporary swap file to prevent OOM (out of memory) errors.

  # Create temp file with unique name
  swapFile=$(mktemp /tmp/nixos-infect.XXXXX.swp)

  # BASH: dd copies data in blocks
  # if=/dev/zero: Input = infinite zeros
  # of=$swapFile: Output = our swap file
  # bs=1M: Block size = 1 megabyte
  # count=1024: Copy 1024 blocks = 1024 MB = 1 GB
  dd if=/dev/zero "of=$swapFile" bs=1M count=$((1*1024))

  # Swap files must be read/write by root only (security)
  chmod 0600 "$swapFile"

  # Format file as swap space
  mkswap "$swapFile"

  # Activate the swap
  swapon -v "$swapFile"
}

removeSwap() {
  # Clean up temporary swap after installation
  swapoff -a  # Deactivate all swap
  rm -vf /tmp/nixos-infect.*.swp  # Remove temp swap files
}

# ============================================================================
# SYSTEM DETECTION FUNCTIONS
# ============================================================================

isX86_64() {
  # Check CPU architecture
  # BASH: uname -m returns machine hardware name (x86_64, aarch64, etc.)
  [[ "$(uname -m)" == "x86_64" ]]
}

isEFI() {
  # EFI DETECTION:
  # If system booted with EFI, kernel exposes EFI variables at /sys/firmware/efi
  # If this directory exists, we're using EFI. Otherwise, legacy BIOS.
  [ -d /sys/firmware/efi ]
}

findESP() {
  # Find the EFI System Partition (ESP)
  # ESP is a special FAT32 partition that holds EFI bootloader files

  esp=""
  # Check common ESP mount points
  for d in /boot/EFI /boot/efi /boot; do
    [[ ! -d "$d" ]] && continue  # Skip if directory doesn't exist

    # BASH: Check if this directory is a mount point
    # df "$d" --output=target lists mount point of filesystem containing $d
    # sed 1d deletes first line (header)
    # If mount point exactly matches $d, it's mounted there
    [[ "$d" == "$(df "$d" --output=target | sed 1d)" ]] \
      # Get the device name (e.g., /dev/sda1)
      && esp="$(df "$d" --output=source | sed 1d)" \
      && break
  done

  [[ -z "$esp" ]] && { echo "WARNING: No ESP mount point found"; return 1; }

  # Convert device name to UUID symlink
  # NIXOS: Using UUIDs is more reliable than device names (/dev/sda1 can change)
  for uuid in /dev/disk/by-uuid/*; do
    # BASH: readlink -f follows symlink to real device
    [[ $(readlink -f "$uuid") == "$esp" ]] && echo $uuid && return 0
  done
}

# ============================================================================
# ENVIRONMENT PREPARATION
# ============================================================================

prepareEnv() {
  # Detect and set variables needed for configuration generation

  # $esp and $grubdev are used in makeConf() to configure bootloader
  if isEFI; then
    # Find ESP device
    esp="$(findESP)"

    # Detect where ESP is mounted
    if mount | grep -q /boot/efi; then
      bootFs=/boot/efi
    elif mount | grep -q /boot/EFI; then
      bootFs=/boot/EFI
    else
      bootFs=/boot
    fi
  else
    # LEGACY BIOS: Find the boot disk
    # Try common device names in order, use first one that exists
    for grubdev in /dev/vda /dev/sda /dev/xvda /dev/nvme0n1 ; do [[ -e $grubdev ]] && break; done
  fi

  # -------------------------------------------------------------------------
  # DETECT ROOT FILESYSTEM
  # -------------------------------------------------------------------------
  # BASH: Parse mount output to find root filesystem
  # mount output looks like: "/dev/sda1 on / type ext4 (rw,relatime)"
  rootfsdev=$(mount | grep "on / type" | awk '{print $1;}')  # Extract device name
  rootfstype=$(df $rootfsdev --output=fstype | sed 1d)       # Extract filesystem type

  # Set environment variables (DigitalOcean doesn't set these)
  export USER="root"
  export HOME="/root"

  # Create /nix directory with proper permissions
  # NIXOS: /nix is where all Nix packages live (like /usr/local but better)
  # shellcheck disable=SC2174
  mkdir -p -m 0755 /nix
}

# ============================================================================
# CURL FALLBACK USING WGET
# ============================================================================

fakeCurlUsingWget() {
  # Some minimal Linux systems don't have curl installed
  # This creates a fake "curl" function that translates curl args to wget

  which wget && { \
    curl() {
      # BASH: eval evaluates a string as a shell command
      eval "wget $(
        # BASH: This is a complex subshell that translates curl args to wget args
        (local isStdout=1
        for arg in "$@"; do
          case "$arg" in
            "-o")
              echo "-O";      # curl -o = wget -O (output file)
              isStdout=0
              ;;
            "-O")
              isStdout=0
              ;;
            "-L")             # curl -L (follow redirects) - wget does this by default
              ;;
            *)
              echo "$arg"     # Pass other args through
              ;;
          esac
        done;
        # If no output file specified, output to stdout
        [[ $isStdout -eq 1 ]] && echo "-O-"
        )| tr '\n' ' '        # Convert newlines to spaces
      )"
    }; export -f curl; }      # BASH: export -f exports function to subshells
}

# ============================================================================
# DEPENDENCY CHECKING
# ============================================================================

req() {
  # Check if a command exists
  # BASH: "type" is a bash builtin, "which" is an external command
  # Try both for compatibility
  type "$1" > /dev/null 2>&1 || which "$1" > /dev/null 2>&1
}

checkEnv() {
  # Verify we have everything needed to run the script

  # Must run as root (need to modify system files, install bootloader, etc.)
  [[ "$(whoami)" == "root" ]] || { echo "ERROR: Must run as root"; return 1; }

  # -------------------------------------------------------------------------
  # INSTALL MISSING DEPENDENCIES
  # -------------------------------------------------------------------------
  # Try to install required tools using the system's package manager
  # || true prevents failure if package manager isn't available

  (which dnf && dnf install -y perl-Digest-SHA) || true # Fedora 24

  # Install bzip2 (needed to decompress Nix packages)
  which bzcat || (which yum && yum install -y bzip2) \
              || (which apt-get && apt-get update && apt-get install -y bzip2) \
              || true

  # Install xz-utils (newer compression format for Nix packages)
  which xzcat || (which yum && yum install -y xz) \
              || (which apt-get && apt-get update && apt-get install -y xz-utils) \
              || true

  # Install curl (or set up wget fallback)
  which curl  || fakeCurlUsingWget \
              || (which apt-get && apt-get update && apt-get install -y curl) \
              || true

  # Install tar (needed to extract Nix)
  which tar || (which yum && yum install -y tar) \
            || (which apt-get && apt-get update && apt-get install -y tar) \
            || true

  # -------------------------------------------------------------------------
  # VERIFY REQUIRED COMMANDS ARE AVAILABLE
  # -------------------------------------------------------------------------
  req curl || req wget || { echo "ERROR: Missing both curl and wget";  return 1; }
  req bzcat            || { echo "ERROR: Missing bzcat";               return 1; }
  req xzcat            || { echo "ERROR: Missing xzcat";               return 1; }
  req groupadd         || { echo "ERROR: Missing groupadd";            return 1; }
  req useradd          || { echo "ERROR: Missing useradd";             return 1; }
  req ip               || { echo "ERROR: Missing ip";                  return 1; }
  req awk              || { echo "ERROR: Missing awk";                 return 1; }
  req cut || req df    || { echo "ERROR: Missing coreutils (cut, df)"; return 1; }
  req tar              || { echo "ERROR: Missing tar";                 return 1; }

  # -------------------------------------------------------------------------
  # FIX SSH HOST KEY PERMISSIONS
  # -------------------------------------------------------------------------
  # SSH SECURITY: Host keys must be readable only by root
  # Some Oracle Linux versions have wrong permissions, breaking SSH on NixOS boot
  chmod 600 /etc/ssh/ssh_host_*_key
}

# ============================================================================
# THE MAIN EVENT: NIXOS INFECTION
# ============================================================================

infect() {
  # This is where the magic happens!
  # Transform the running system into NixOS

  # -------------------------------------------------------------------------
  # 1. CREATE NIX BUILD USERS
  # -------------------------------------------------------------------------
  # NIXOS CONCEPT: Nix uses separate build users for security isolation
  # Each build runs as a different user (nixbld1, nixbld2, etc.)
  # This prevents builds from interfering with each other

  groupadd nixbld -g 30000 || true
  for i in {1..10}; do
    # BASH: {1..10} expands to: 1 2 3 4 5 6 7 8 9 10
    useradd -c "Nix build user $i" \
            -d /var/empty \          # Home directory (doesn't exist - can't login)
            -g nixbld \              # Primary group
            -G nixbld \              # Supplementary groups
            -M \                     # Don't create home directory
            -N \                     # Don't create user private group
            -r \                     # System account
            -s "$(which nologin)" \  # Shell = nologin (can't login)
            "nixbld$i" || true
  done

  # -------------------------------------------------------------------------
  # 2. INSTALL NIX PACKAGE MANAGER
  # -------------------------------------------------------------------------
  # NIXOS CONCEPT: Even though we're installing NixOS, we first install Nix
  # package manager on the existing system. We use Nix to build NixOS!

  NIX_INSTALL_URL="${NIX_INSTALL_URL:-https://nixos.org/nix/install}"
  # Download and run Nix installer
  # --no-channel-add: Don't set up channels (we'll do it next with NixOS channels)
  curl -L "${NIX_INSTALL_URL}" | sh -s -- --no-channel-add

  # -------------------------------------------------------------------------
  # 3. LOAD NIX INTO CURRENT SHELL
  # -------------------------------------------------------------------------
  # BASH: source (or .) executes a script in the current shell (not a subshell)
  # This sets up PATH and environment variables for Nix
  # shellcheck disable=SC1090
  source ~/.nix-profile/etc/profile.d/nix.sh

  # -------------------------------------------------------------------------
  # 4. SET UP NIXOS CHANNEL
  # -------------------------------------------------------------------------
  # NIXOS CONCEPT: Channels are like package repositories
  # "nixos-25.11" is a NixOS release channel (stable version from Nov 2025)
  # Channels determine which package versions you get

  [[ -z "$NIX_CHANNEL" ]] && NIX_CHANNEL="nixos-25.11"
  nix-channel --remove nixpkgs    # Remove default "nixpkgs" channel
  nix-channel --add "https://nixos.org/channels/$NIX_CHANNEL" nixos  # Add NixOS channel
  nix-channel --update            # Download channel (package list)

  # -------------------------------------------------------------------------
  # 5. FETCH CUSTOM CONFIGURATION (IF PROVIDED)
  # -------------------------------------------------------------------------
  # User can provide NIXOS_CONFIG as a URL to download custom config
  if [[ $NIXOS_CONFIG = http* ]]
  then
    curl -L $NIXOS_CONFIG -o /etc/nixos/configuration.nix
    unset NIXOS_CONFIG
  fi

  export NIXOS_CONFIG="${NIXOS_CONFIG:-/etc/nixos/configuration.nix}"

  # -------------------------------------------------------------------------
  # 6. BUILD THE NIXOS SYSTEM
  # -------------------------------------------------------------------------
  # NIXOS BUILD CONCEPT: This is the crucial step!
  # - nix-env: Nix environment manager
  # - --set: Install and set as active profile
  # - -I nixpkgs=...: Use nixos channel we just downloaded
  # - -f '<nixpkgs/nixos>': Build from NixOS expression
  # - -p /nix/var/nix/profiles/system: Install to system profile
  # - -A system: Build the "system" attribute (complete NixOS system)
  #
  # This builds a COMPLETE NixOS system in /nix/store based on configuration.nix
  # The system profile symlinks to it at /nix/var/nix/profiles/system

  nix-env --set \
    -I nixpkgs=$(realpath $HOME/.nix-defexpr/channels/nixos) \
    -f '<nixpkgs/nixos>' \
    -p /nix/var/nix/profiles/system \
    -A system

  # -------------------------------------------------------------------------
  # 7. CLEAN UP NIX USER INSTALLATION
  # -------------------------------------------------------------------------
  # We installed Nix as a user, but NixOS manages Nix system-wide
  # Remove the user installation (no longer needed)
  rm -fv /nix/var/nix/profiles/default*
  /nix/var/nix/profiles/system/sw/bin/nix-collect-garbage

  # -------------------------------------------------------------------------
  # 8. FIX RESOLV.CONF
  # -------------------------------------------------------------------------
  # NIXOS: NixOS manages /etc/resolv.conf itself
  # If it's currently a symlink, convert it to a regular file
  # "Reify" = make concrete (turn symlink into actual file)
  [[ -L /etc/resolv.conf ]] && mv -v /etc/resolv.conf /etc/resolv.conf.lnk && cat /etc/resolv.conf.lnk > /etc/resolv.conf

  # -------------------------------------------------------------------------
  # 9. SET FILESYSTEM LABEL (IF REQUESTED)
  # -------------------------------------------------------------------------
  if [ -n "$newrootfslabel" ]; then
    echo "Setting label of $rootfsdev to $newrootfslabel"
    e2label "$rootfsdev" "$newrootfslabel"
  fi

  # -------------------------------------------------------------------------
  # 10. STAGE THE NIX COUP D'ÉTAT (LUSTRATION)
  # -------------------------------------------------------------------------
  # LUSTRATION CONCEPT: This is the clever part!
  # NixOS has a boot process that looks for /etc/NIXOS_LUSTRATE
  # If found, it DELETES everything in / EXCEPT what's listed in /etc/NIXOS_LUSTRATE
  # This cleanly removes the old Ubuntu/Debian/etc system on first boot
  #
  # Think of it as a "safe self-destruct" for the old system

  touch /etc/NIXOS  # Signal: This will become a NixOS system

  # List files to PRESERVE (everything else gets deleted on first boot)
  echo etc/nixos                  >> /etc/NIXOS_LUSTRATE  # Keep our configs!
  echo etc/resolv.conf            >> /etc/NIXOS_LUSTRATE  # Keep DNS settings
  echo root/.nix-defexpr/channels >> /etc/NIXOS_LUSTRATE  # Keep Nix channels
  (cd / && ls etc/ssh/ssh_host_*_key* || true) >> /etc/NIXOS_LUSTRATE  # Keep SSH host keys!

  # -------------------------------------------------------------------------
  # 11. BACKUP AND REPLACE BOOT PARTITION
  # -------------------------------------------------------------------------
  # We need to replace the bootloader (GRUB/systemd-boot) with NixOS's version
  # Backup the old boot partition first (in case something goes wrong)

  rm -rf $bootFs.bak  # Remove any old backup
  isEFI && umount "$esp"  # Unmount ESP if using EFI

  # Try to move boot partition, or copy and clear it
  mv -v $bootFs $bootFs.bak || { cp -a $bootFs $bootFs.bak ; rm -rf $bootFs/* ; umount $bootFs ; }

  if isEFI; then
    mkdir -p $bootFs
    mount "$esp" $bootFs
    # Clear ESP (but keep mount point)
    find $bootFs -depth ! -path $bootFs -exec rm -rf {} +
  fi

  # -------------------------------------------------------------------------
  # 12. INSTALL NIXOS BOOTLOADER AND ACTIVATE SYSTEM
  # -------------------------------------------------------------------------
  # NIXOS ACTIVATION: This is the final step!
  # switch-to-configuration is a NixOS script that:
  # - Installs the bootloader (GRUB or systemd-boot)
  # - Sets up boot configuration
  # - Makes NixOS the default boot option
  #
  # "boot" mode: Just configure bootloader, don't activate system yet
  # (We'll reboot into the new system instead)
  /nix/var/nix/profiles/system/bin/switch-to-configuration boot
}

# ============================================================================
# MAIN EXECUTION
# ============================================================================

# Detect cloud provider (if not already set)
if [ ! -v $PROVIDER ]; then
  autodetectProvider
fi

# Set provider-specific variables
[ "$PROVIDER" = "lightsail" ] && newrootfslabel="nixos"

# These providers need static network configuration (no DHCP)
if [[ "$PROVIDER" = "digitalocean" ]] || [[ "$PROVIDER" = "servarica" ]] || [[ "$PROVIDER" = "hetznercloud" ]] || [[ "$PROVIDER" = "webdock" ]] || [[ "$PROVIDER" = "layer7" ]] || [[ "$PROVIDER" = "hostinger" ]]; then
	doNetConf=y
fi

# -------------------------------------------------------------------------
# EXECUTION SEQUENCE
# -------------------------------------------------------------------------
# The script runs these steps in order:

checkEnv              # 1. Verify we can run (root, dependencies available)
prepareEnv            # 2. Detect system (boot method, filesystems, etc.)
checkExistingSwap     # 3. Check if swap exists

# 4. Create temporary swap if needed (small VMs need this)
if [[ -z "$NO_SWAP" ]]; then
    makeSwap
fi

makeConf              # 5. Generate NixOS configuration files

# 6. Install Nix and build NixOS (the main event!)
if [[ -z "$NO_INFECT" ]]; then
    infect
fi

# 7. Clean up temporary swap
if [[ -z "$NO_SWAP" ]]; then
    removeSwap
fi

# -------------------------------------------------------------------------
# REBOOT INTO NIXOS
# -------------------------------------------------------------------------
# NIXOS: After reboot, the system will:
# 1. Boot using the new NixOS bootloader
# 2. Detect /etc/NIXOS_LUSTRATE
# 3. Delete the old system files (keeping only what's in NIXOS_LUSTRATE)
# 4. Boot fully into NixOS
#
# When you login, you'll have a pure NixOS system!

if [[ -z "$NO_REBOOT" ]]; then
  reboot
fi
