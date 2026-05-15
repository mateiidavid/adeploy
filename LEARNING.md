# Learning Notes

Practical deep-dives into topics adjacent to this project. Use the checklists to track what you've done.

**Reference files:**
- `rfcs/JWT-RFC7519.md` — JWT spec summary (already read)
- `rfcs/OIDC-CORE-1.0.md` — OIDC spec summary (already read)
- `nixos-infect-annotated.sh` — line-by-line annotated version of nixos-infect

---

## 1. Disk Images and Boot

### The core insight

A disk image (`*.img`) is just a file containing the raw bytes of a disk. `hexdump` doesn't know or care what a file "is" — it just shows you bytes. A JPEG, a text file, and a disk image are all the same to `hexdump`.

```
Physical disk → dd if=/dev/sda of=disk.img → disk.img (identical bytes)
                                                       ↓
                                                hexdump -C disk.img
                                                (shows same bytes)
```

### MBR (Master Boot Record)

The old boot standard. Everything fits in the first 512 bytes of a disk.

```
Offset  Size   What's there
──────────────────────────────
0x000   446    Boot code (executable)
0x1BE   16     Partition entry 1
0x1CE   16     Partition entry 2
0x1DE   16     Partition entry 3
0x1EE   16     Partition entry 4
0x1FE   2      Boot signature: 0x55 0xAA  ← magic bytes, required
```

Each partition entry (16 bytes):

```
Offset  Size  Field
0       1     Boot flag (0x80 = bootable)
1       3     CHS start (legacy, mostly ignored)
4       1     Partition type (0x83 = Linux, 0xEE = GPT protective)
5       3     CHS end (legacy)
8       4     LBA start sector (little-endian!)
12      4     Sector count (little-endian!)
```

**Little-endian:** x86 stores numbers backwards. `00 08 00 00` means 0x00000800 = 2048, not 8.

### GPT (GUID Partition Table)

The modern standard. Supports >2TB disks, up to 128 partitions, and has a backup copy at the end of the disk.

```
LBA 0:    Protective MBR (type 0xEE — tells old tools "don't touch")
LBA 1:    GPT header (magic: "EFI PART" = 45 46 49 20 50 41 52 54)
LBA 2-33: Partition entries (128 bytes each)
...
LBA -33:  Backup partition entries
LBA -1:   Backup GPT header
```

**Analogy:** GPT is like a book with a table of contents at the front AND an index at the back. If one gets damaged, you can recover from the other.

### The bootloader

A valid MBR disk needs `0x55 0xAA` at bytes 510-511 — the BIOS magic number. Without it, the BIOS won't try to boot the disk.

```
# Minimal x86 bootloader that prints "Hi" and halts
b4 0e   = mov ah, 0x0E   (BIOS: print character)
b0 48   = mov al, 0x48   (ASCII 'H')
cd 10   = int 0x10        (call BIOS)
b0 69   = mov al, 0x69   (ASCII 'i')
cd 10   = int 0x10
f4      = hlt             (halt CPU)
```

**Analogy:** The boot signature is like a secret handshake. BIOS checks for `55 AA` and says "OK, this disk has boot instructions I can trust."

### Hands-on checklist

- [ ] Create a blank 10MB MBR image: `dd if=/dev/zero of=mbr-disk.img bs=1M count=10`
- [ ] Partition it: `echo -e "o\nn\np\n1\n2048\n+5M\nw" | fdisk mbr-disk.img`
- [ ] Inspect the MBR: `hexdump -C mbr-disk.img -n 512`
- [ ] Find the boot signature at offset 510: `hexdump -C mbr-disk.img -s 510 -n 2`
- [ ] Decode the partition entry at offset 446: `hexdump -C mbr-disk.img -s 446 -n 16`
- [ ] Create a GPT image: `dd if=/dev/zero of=gpt-disk.img bs=1M count=50`
- [ ] Partition it GPT: `echo -e "g\nn\n1\n2048\n+20M\nw" | fdisk gpt-disk.img`
- [ ] Find the GPT signature at LBA 1 (byte 512): `hexdump -C gpt-disk.img -s 512 -n 8`
- [ ] Confirm protective MBR type: `hexdump -C gpt-disk.img -s 450 -n 1` (should be `ee`)
- [ ] Write a tiny bootloader and test with QEMU (see commands below)

```bash
# Tiny bootloader
printf '\xb4\x0e\xb0\x48\xcd\x10\xb0\x69\xcd\x10\xf4' > bootcode.bin
dd if=/dev/zero bs=1 count=510 > boot.img
dd if=bootcode.bin of=boot.img conv=notrunc
printf '\x55\xaa' >> boot.img

# Test it
qemu-system-x86_64 -drive format=raw,file=boot.img
# Should print "Hi" on screen
```

### Hexdump quick reference

```bash
hexdump -C file              # Canonical: hex + ASCII side by side
hexdump -C -n 512 file       # First 512 bytes only
hexdump -C -s 446 file       # Start reading from byte 446
hexdump -C -s 446 -n 16 file # 16 bytes starting at offset 446
hexdump -s 0 -n 4 -e '1/4 "%u\n"' file  # Read 4 bytes as uint32
xxd file                     # Alternative (often cleaner output)
xxd -r -p                    # Reverse: hex text back to binary
```

### Common MBR partition types

| Hex  | Type |
|------|------|
| 0x00 | Empty |
| 0x07 | NTFS |
| 0x0B | FAT32 |
| 0x82 | Linux swap |
| 0x83 | Linux |
| 0xEE | GPT protective |
| 0xEF | EFI system partition |

---

## 2. nixos-infect Deep Dive

`nixos-infect` converts a running Linux system (Ubuntu, Debian, etc.) into NixOS without reinstalling. You're running the script on the target machine while it's live.

**Analogy:** Renovating a house while still living in it. You label everything you want to keep, then a cleanup crew throws away everything without a label. Reboot = wake up in the new house.

### The five phases

```
1. CHECK ENVIRONMENT
   - Running as root?
   - Required tools present? (curl, tar, etc.)
   - Install missing deps

2. DETECT SYSTEM
   - EFI or BIOS?
   - Where is the boot partition?
   - What is the root filesystem?
   - What are the current network settings?

3. GENERATE NIXOS CONFIGS
   - /etc/nixos/configuration.nix
   - /etc/nixos/hardware-configuration.nix
   - /etc/nixos/networking.nix (some providers)

4. BUILD NIXOS
   - Install the Nix package manager
   - Add nixos channel
   - Build the entire NixOS system into /nix/store
   - Install bootloader (GRUB or systemd-boot)

5. LUSTRATE AND REBOOT
   - Write /etc/NIXOS_LUSTRATE (list of things to keep)
   - Reboot → NixOS init deletes everything NOT in that list
   - Pure NixOS remains
```

### The Lustration mechanism (the clever bit)

"Lustration" is Latin for purification ritual. On first boot after nixos-infect:

1. NixOS init checks for `/etc/NIXOS_LUSTRATE`
2. If present, it **deletes everything on the root filesystem except** what's listed
3. Old Ubuntu/Debian files are gone; NixOS takes over

What gets preserved:
- `/etc/nixos` — your NixOS configuration
- `/etc/resolv.conf` — DNS (so networking works immediately)
- `/root/.nix-defexpr/channels` — Nix package channels
- `/etc/ssh/ssh_host_*` — **SSH host keys** (critical!)

**Why preserve SSH host keys?** If they change, clients get the alarming `WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED!` message — SSH's way of detecting man-in-the-middle attacks. Preserving them prevents false alarms.

### EFI vs BIOS

```bash
# The script detects this with:
if [ -d /sys/firmware/efi ]; then
    # EFI: bootloader goes to the ESP (EFI System Partition)
else
    # BIOS: bootloader gets written to the MBR of /dev/sda
fi
```

**Analogy:**
- BIOS = front door lock (fixed location on the door frame, always in the same place)
- EFI = smart lock with an app (needs to be installed in a specific partition)

### Why temporary swap?

Building NixOS compiles packages and needs RAM. Small VMs (512MB) crash without it.

```bash
dd if=/dev/zero of=/tmp/swap.swp bs=1M count=1024
mkswap /tmp/swap.swp
swapon /tmp/swap.swp
# ... build NixOS ...
swapoff -a && rm /tmp/swap.swp
```

**Analogy:** Swap = overflow parking. Main lot (RAM) full → use the nearby lot (disk). Slower, but no crashes.

### What happens on reboot

```
BIOS/EFI loads bootloader
        ↓
Bootloader finds NixOS entry → /nix/store/xxxxx-nixos-system/init
        ↓
NixOS init: does /etc/NIXOS_LUSTRATE exist?
        ↓ yes
Delete everything NOT in the list (old Ubuntu/Debian gone)
        ↓
Boot NixOS normally: load kernel, mount filesystems, start services
        ↓
Pure NixOS
```

### Key bash patterns used in the script

**Heredoc** — multi-line string with variable substitution:
```bash
cat > /etc/nixos/configuration.nix <<EOF
{ config, pkgs, ... }: {
  networking.hostName = "$HOSTNAME";
}
EOF
```

**Parameter expansion:**
```bash
${var}            # Simple
${var:-default}   # Use default if unset
${var%% *}        # Remove everything from the first space onward (get first word)
${var#* }         # Remove up to and including the first space
```

**Arrays:**
```bash
arr=(item1 item2)
arr+=(item3)          # Append
echo "${arr[@]}"      # Expand all elements
readarray arr < <(cmd)  # Read command output into array
```

### Hands-on checklist

- [ ] Read `nixos-infect-annotated.sh` — focus on `makeConf()` (lines ~13-127) and `infect()` (lines ~363-428)
- [ ] Find the lustration section: `grep -n LUSTRATE nixos-infect-annotated.sh`
- [ ] Check if your system uses EFI: `[ -d /sys/firmware/efi ] && echo "EFI" || echo "BIOS"`
- [ ] Explore `/nix/store` on the server: `ls /nix/store | head -20` — note the hash-name format
- [ ] Inspect current NixOS generation: `readlink /run/current-system`
- [ ] List all NixOS generations: `nixos-rebuild list-generations` (on server)
- [ ] See the hardware config that nixos-infect generated: `cat /etc/nixos/hardware-configuration.nix`

### Key questions to be able to answer

- What is the Nix store and why are paths hashed?
- What happens if you run `nixos-rebuild switch` with a broken config?
- Why does nixos-infect preserve SSH host keys?
- What is the difference between nixos-infect (conversion) and nixos-anywhere (clean install)?
