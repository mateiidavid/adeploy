# Byte Conversion Reference for Disk Images

## Basic Size Units

| Unit Name | Symbol | Bytes (Decimal) | Bytes (Binary) | Notes |
|-----------|--------|-----------------|----------------|-------|
| Byte | B | 1 | 1 | Base unit |
| Kilobyte | KB | 1,000 | - | Decimal (rarely used for disk) |
| Kibibyte | KiB | - | 1,024 | Binary (2^10) |
| Megabyte | MB | 1,000,000 | - | Decimal |
| Mebibyte | MiB | - | 1,048,576 | Binary (2^20) |
| Gigabyte | GB | 1,000,000,000 | - | Decimal |
| Gibibyte | GiB | - | 1,073,741,824 | Binary (2^30) |

**Rule of thumb:** Disk tools usually use **binary (KiB/MiB/GiB)**. Marketing uses decimal (KB/MB/GB).

---

## Powers of 2 Quick Reference

Understanding the relationship between powers of 2 helps with quick conversions:

| Power | Value | Bytes | Unit | Memory Trick |
|-------|-------|-------|------|--------------|
| 2^10 | 1,024 | 1,024 B | 1 KiB | "Kilo" = thousand-ish |
| 2^20 | 1,048,576 | 1,048,576 B | 1 MiB | 2^10 × 2^10 = 1024 × 1024 |
| 2^30 | 1,073,741,824 | 1,073,741,824 B | 1 GiB | 2^10 × 2^10 × 2^10 = 1024³ |
| 2^40 | 1,099,511,627,776 | ~1.1 trillion B | 1 TiB | 2^10 × 2^10 × 2^10 × 2^10 = 1024⁴ |

### Quick Conversion Tips

**Pattern:** Each step up multiplies by 2^10 (1,024)

```
1 KiB = 2^10 bytes = 1,024 bytes
1 MiB = 2^20 bytes = 2^10 × 2^10 = 1,024 × 1,024 = 1,048,576 bytes
1 GiB = 2^30 bytes = 2^10 × 2^10 × 2^10 = 1,024 × 1,024 × 1,024 = 1,073,741,824 bytes
```

**Mental Math Shortcuts:**

1. **Bytes → KiB:** Divide by 1,024 (or divide by 1,000 for rough estimate)
   - 10,240 bytes ≈ 10 KiB
   - 512,000 bytes ≈ 500 KiB

2. **Bytes → MiB:** Divide by 1,048,576 (or divide by 1,000,000 for rough estimate)
   - 5,242,880 bytes = 5 MiB exactly (5 × 1024 × 1024)
   - 5,000,000 bytes ≈ 4.77 MiB

3. **Bytes → GiB:** Divide by 1,073,741,824 (or divide by 1,000,000,000 for rough estimate)
   - 2,147,483,648 bytes = 2 GiB exactly (2 × 1024³)
   - 2,000,000,000 bytes ≈ 1.86 GiB

**Why this matters for disk images:**
- When you see "offset 0x100000" (hex), that's 1,048,576 in decimal = 2^20 = 1 MiB
- When you see "2048 sectors" × 512 bytes/sector = 1,048,576 bytes = 1 MiB
- Powers of 2 are everywhere in disk structures because hardware works in binary

---

## Sector Sizes

| Type | Bytes | Hex | Notes |
|------|-------|-----|-------|
| Legacy sector | 512 | 0x200 | Traditional hard disk sector |
| Modern sector | 4,096 | 0x1000 | Advanced Format (4K native) |

**Important:** Most partition tools assume **512-byte sectors** even on 4K native disks.

---

## Common Disk Offsets (in bytes)

| Offset (Decimal) | Offset (Hex) | Sectors (512B) | Size | What Lives Here |
|------------------|--------------|----------------|------|-----------------|
| 0 | 0x000 | 0 | 512 B | MBR boot code + partition table |
| 446 | 0x1BE | - | 64 B | MBR partition entries (4 × 16 bytes) |
| 510 | 0x1FE | - | 2 B | Boot signature (0x55AA) |
| 512 | 0x200 | 1 | 512 B | GPT Header |
| 1,024 | 0x400 | 2 | 16,384 B | GPT Partition Entry Array (starts) |
| 17,408 | 0x4400 | 34 | - | First usable sector (GPT default) |
| 1,048,576 | 0x100000 | 2,048 | **1 MiB** | Common first partition start (aligned) |
| 2,097,152 | 0x200000 | 4,096 | **2 MiB** | Alternative alignment |

---

## Sector ↔ Byte Conversion

### 512-byte sectors (most common)

| Sectors | Bytes | KiB | MiB | Common Use |
|---------|-------|-----|-----|------------|
| 1 | 512 | 0.5 | - | One sector |
| 2 | 1,024 | 1 | - | 1 KiB |
| 2,048 | 1,048,576 | 1,024 | **1** | **1 MiB** (common alignment) |
| 4,096 | 2,097,152 | 2,048 | **2** | **2 MiB** (optimal for SSDs) |
| 34 | 17,408 | 17 | - | GPT overhead (MBR + header + entries) |
| 64 | 32,768 | 32 | - | Old alignment boundary |

**Formula:**
- Bytes = Sectors × 512
- Sectors = Bytes ÷ 512

---

## GPT Structure in Detail

| Byte Range | Size | Sectors | What |
|------------|------|---------|------|
| 0 - 511 | 512 B | 0 | Protective MBR |
| 512 - 1,023 | 512 B | 1 | GPT Header (Primary) |
| 1,024 - 17,407 | 16 KiB | 2-33 | Partition Entry Array (128 entries × 128 bytes) |
| 17,408+ | varies | 34+ | First usable data sector |

**At end of disk (backup):**
| Position | Size | What |
|----------|------|------|
| Last sector | 512 B | GPT Header (Backup) |
| Before backup header | 16 KiB | Partition Entry Array (Backup) |

---

## MBR Structure in Detail

| Byte Offset | Size | Field | Values |
|-------------|------|-------|--------|
| 0 - 445 | 446 B | Boot code | x86 assembly (optional) |
| 446 - 461 | 16 B | Partition entry 1 | See below |
| 462 - 477 | 16 B | Partition entry 2 | See below |
| 478 - 493 | 16 B | Partition entry 3 | See below |
| 494 - 509 | 16 B | Partition entry 4 | See below |
| 510 - 511 | 2 B | Boot signature | `0x55 0xAA` (little-endian) |

### MBR Partition Entry (16 bytes each)

| Offset | Size | Field |
|--------|------|-------|
| +0 | 1 B | Boot flag (0x80 = bootable, 0x00 = not) |
| +1 - +3 | 3 B | CHS start address (obsolete) |
| +4 | 1 B | Partition type (0x83 = Linux, 0xEE = GPT) |
| +5 - +7 | 3 B | CHS end address (obsolete) |
| +8 - +11 | 4 B | LBA start sector (little-endian) |
| +12 - +15 | 4 B | Number of sectors (little-endian) |

---

## Hexadecimal Quick Reference

| Decimal | Hex | Binary | Note |
|---------|-----|--------|------|
| 0 | 0x00 | 0000 0000 | |
| 255 | 0xFF | 1111 1111 | Max byte value |
| 512 | 0x200 | - | One sector |
| 446 | 0x1BE | - | MBR partition table start |
| 510 | 0x1FE | - | Boot signature location |
| 1,024 | 0x400 | - | 1 KiB |
| 1,048,576 | 0x100000 | - | 1 MiB |

---

## Practical Examples

### Example 1: Understanding "offset 2048"
```
offset 2048 (sectors) = 2048 × 512 bytes = 1,048,576 bytes = 1 MiB
```

### Example 2: GPT takes how much space?
```
Protective MBR: 512 bytes (sector 0)
GPT Header:     512 bytes (sector 1)
Partition Array: 16,384 bytes (sectors 2-33)
Total:          17,408 bytes = 34 sectors ≈ 17 KiB
```

### Example 3: Reading boot signature
```bash
# Extract bytes 510-511 from a disk image
dd if=disk.img bs=1 skip=510 count=2 2>/dev/null | hexdump -C
# Should show: 00000000  55 aa                                             |U.|
```

### Example 4: Where does partition 1 actually start?
```bash
# Check partition table
fdisk -l disk.img

# You might see:
# Device      Start    End Sectors  Size Type
# disk.img1    2048 204799  202752   99M Linux filesystem

# Start = 2048 sectors = 2048 × 512 = 1,048,576 bytes = 1 MiB offset
```

---

## dd Command Offset Cheat Sheet

| What you want | dd parameters |
|---------------|---------------|
| Skip first 512 bytes | `skip=1 bs=512` or `skip=512 bs=1` |
| Skip first 1 MiB | `skip=2048 bs=512` or `skip=1M bs=1` |
| Read MBR only | `count=1 bs=512` |
| Read GPT header only | `skip=1 count=1 bs=512` |
| Read from sector N | `skip=N bs=512` |

**Remember:** `bs=` sets block size, `skip=` is in blocks, `count=` is in blocks.

---

## Why 1 MiB Alignment?

Modern disks align partitions to **1 MiB (2048 sectors)** because:

1. **SSD erase blocks** are typically 512 KiB - 4 MiB → 1 MiB is safe middle ground
2. **RAID stripe sizes** are often 64 KiB - 1 MiB → alignment prevents read-modify-write
3. **4K sector disks** need 4096-byte alignment → 1 MiB is divisible by 4096
4. **GPT overhead** is 34 sectors → 1 MiB leaves room with plenty to spare

**TL;DR:** 1 MiB alignment = good performance on all modern storage.
