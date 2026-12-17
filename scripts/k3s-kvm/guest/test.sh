#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
source ./guest-resources.sh

root=$(mktemp -d)
trap 'rm -rf -- "$root"' EXIT

check() {
    local CPU_CORES=2 RAM_SIZE=2G
    configure_guest "$root"
    [[ "$CPU_CORES" == "$1" && "$RAM_SIZE" == "$2" ]] ||
        { echo "Expected $1/$2, got $CPU_CORES/$RAM_SIZE" >&2; exit 1; }
}

check 2 2G
echo 'max 100000' > "$root/cpu.max"
echo max > "$root/memory.max"
check 2 2G
echo '500000 100000' > "$root/cpu.max"
check 5 2G
echo 4294967296 > "$root/memory.max"
check 5 3072M
echo '80000 20000' > "$root/cpu.max"
echo 3221225472 > "$root/memory.max"
check 4 2048M
echo '150000 100000' > "$root/cpu.max"
check 1 2048M
echo '50000 100000' > "$root/cpu.max"
check 1 2048M
echo 'max 100000' > "$root/cpu.max"
check 2 2048M
echo 1073741824 > "$root/memory.max"
if configure_guest "$root" 2>/dev/null; then exit 1; fi
echo max > "$root/memory.max"
echo '50000 0' > "$root/cpu.max"
if configure_guest "$root" 2>/dev/null; then exit 1; fi
echo 'Guest sizing checks passed.'
