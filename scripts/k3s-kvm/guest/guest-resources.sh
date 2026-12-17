#!/usr/bin/env bash
# Run before the image entrypoint so its existing disk and networking setup still runs.
set -euo pipefail

configure_guest() {
    local root=$1 quota period bytes cores memory_mib
    if [[ -r "$root/cpu.max" ]]; then
        read -r quota period < "$root/cpu.max"
        if [[ "$quota" != max ]]; then
            [[ "$quota" =~ ^[1-9][0-9]*$ && "$period" =~ ^[1-9][0-9]*$ ]] ||
                { echo "Invalid cpu.max" >&2; return 1; }
            cores=$((quota / period))
            if ((cores < 1)); then cores=1; fi
            export CPU_CORES=$cores
        fi
    fi
    if [[ -r "$root/memory.max" ]]; then
        read -r bytes < "$root/memory.max"
        if [[ "$bytes" != max ]]; then
            [[ "$bytes" =~ ^[1-9][0-9]*$ ]] ||
                { echo "Invalid memory.max" >&2; return 1; }
            memory_mib=$((bytes / 1048576 - 1024))
            if ((memory_mib < 130)); then
                echo "Container memory too small for 1024 MiB overhead and 130 MiB minimum guest RAM" >&2
                return 1
            fi
            export RAM_SIZE="${memory_mib}M"
        fi
    fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    configure_guest /sys/fs/cgroup
    printf '[guest] CPU_CORES=%s RAM_SIZE=%s\n' "${CPU_CORES:-default}" "${RAM_SIZE:-default}"
    exec "$@"
fi
