#!/bin/bash

# ==============================================================================
# INTERACTIVE SMART USB CLONER
# ==============================================================================

SOURCE_DEV="/dev/sdb"
TARGET_DEV="/dev/sdc"
BLOCK_SIZE=512

# Colors for nice output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BOLD='\033[1m'
NC='\033[0m' # No Color

# 1. ROOT CHECK
if [[ $EUID -ne 0 ]]; then
   echo -e "${RED}Error: This script must be run as root (sudo).${NC}" 
   exit 1
fi

clear
echo -e "${BOLD}STEP 1: ANALYZING SOURCE DRIVE ($SOURCE_DEV)${NC}"
echo "--------------------------------------------------------"

# Check if Source exists
if [ ! -b "$SOURCE_DEV" ]; then
    echo -e "${RED}Error: Source ($SOURCE_DEV) is not plugged in.${NC}"
    exit 1
fi

# Show Source Data
lsblk -o NAME,SIZE,FSTYPE,LABEL,MODEL "$SOURCE_DEV"
echo ""

# Calculate Source Data Usage immediately
echo -e "${YELLOW}Calculating data size to copy...${NC}"
LAST_SECTOR=$(parted -ms "$SOURCE_DEV" unit s print | grep "^[0-9]" | cut -d: -f3 | tr -d 's' | sort -rn | head -1)

if [[ -z "$LAST_SECTOR" ]]; then
    echo -e "${RED}Error: Source appears empty or invalid partition table.${NC}"
    exit 1
fi

REQUIRED_SECTORS=$((LAST_SECTOR + 1 + 2048)) # Add 1MB Safety Buffer
REQUIRED_BYTES=$((REQUIRED_SECTORS * 512))
REQUIRED_GB=$(awk "BEGIN {printf \"%.2f\", $REQUIRED_BYTES/1024/1024/1024}")

echo -e "Data ends at sector: ${BOLD}$LAST_SECTOR${NC}"
echo -e "Total payload size:  ${BOLD}$REQUIRED_GB GB${NC}"
echo "--------------------------------------------------------"
echo ""

# 2. ASK FOR TARGET
echo -e "${BOLD}STEP 2: CONNECT TARGET DRIVE${NC}"
echo "Please plug in your Target USB stick now."
echo "Waiting for $TARGET_DEV to appear..."

# 3. DETECT TARGET
# Loop until sdc appears
while [ ! -b "$TARGET_DEV" ]; do
    sleep 1
done

echo ""
echo -e "${GREEN}SUCCESS: Target detected at $TARGET_DEV!${NC}"
sleep 1
echo "Analyzing Target capacity..."

# Get Target Size
TARGET_BYTES=$(lsblk -b -n -o SIZE -d "$TARGET_DEV")
TARGET_GB=$(awk "BEGIN {printf \"%.2f\", $TARGET_BYTES/1024/1024/1024}")

echo -e "Target Size: ${BOLD}$TARGET_GB GB${NC}"

# Check if it fits
if [[ "$REQUIRED_BYTES" -gt "$TARGET_BYTES" ]]; then
    echo -e "${RED}CRITICAL ERROR: TARGET TOO SMALL${NC}"
    echo "Need: $REQUIRED_GB GB | Have: $TARGET_GB GB"
    exit 1
else
    echo -e "${GREEN}[OK] Target is large enough.${NC}"
fi

# 4. FINAL CONFIRMATION
echo ""
echo "--------------------------------------------------------"
echo -e "${BOLD}FINAL SUMMARY${NC}"
echo "--------------------------------------------------------"
echo -e "Source: ${GREEN}$SOURCE_DEV${NC} (Copying partitions only: $REQUIRED_GB GB)"
echo -e "Target: ${RED}$TARGET_DEV${NC} (Capacity: $TARGET_GB GB)"
echo -e "${RED}${BOLD}WARNING: ALL DATA ON $TARGET_DEV WILL BE DESTROYED.${NC}"
echo ""

read -p "Type 'START' to begin the backup: " confirm

if [[ "$confirm" != "START" ]]; then
    echo "Aborting."
    exit 1
fi

# 5. EXECUTION
echo ""
echo -e "${YELLOW}Starting Byte-Level Clone...${NC}"

dd if="$SOURCE_DEV" of="$TARGET_DEV" bs="$BLOCK_SIZE" count="$REQUIRED_SECTORS" status=progress conv=fsync

# 6. POST-CLONE CHECK (MBR vs GPT)
echo ""
echo "Checking partition table type..."
DISK_LABEL=$(parted -ms "$SOURCE_DEV" print | grep "^$SOURCE_DEV" | cut -d: -f6)

if [[ "$DISK_LABEL" == "gpt" ]]; then
    echo -e "${YELLOW}GPT detected. Fixing backup header...${NC}"
    if command -v sgdisk &> /dev/null; then
        sgdisk -e "$TARGET_DEV"
        echo "Fixed."
    else
        echo -e "${RED}Warning: 'sgdisk' command not found. Install 'gdisk' package.${NC}"
    fi
else
    echo -e "${GREEN}MSDOS/MBR detected. No repairs needed.${NC}"
fi

 sync
 echo ""
 echo -e "${GREEN}${BOLD}BACKUP COMPLETE.${NC}"
