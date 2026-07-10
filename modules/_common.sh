#!/bin/bash
# _common.sh — shared helpers for modules/*.sh. Not meant to be sourced by
# users directly; each modules/<app>.sh sources it itself.

# System auto-detection (hostname-based), same logic set.env used to have
# inline. Respects SYSTEM if the caller already exported it.
_tvbs_detect_system() {
    [[ -n "${SYSTEM:-}" ]] && return 0
    local hn
    hn=$(hostname -f 2>/dev/null || hostname)
    if   echo "$hn" | grep -qi frontera;  then SYSTEM=frontera
    elif echo "$hn" | grep -qi ls6;       then SYSTEM=ls6
    elif echo "$hn" | grep -qi stampede3; then SYSTEM=stampede3
    elif echo "$hn" | grep -qi vista;     then SYSTEM=vista
    else
        echo "[modules] ERROR: cannot detect TACC system from hostname ($hn)"
        echo "          Export SYSTEM=<frontera|ls6|stampede3|vista> and re-source."
        return 1
    fi
}

# Prepend <dir>/bin onto PATH and <dir>/lib (or lib64) onto LD_LIBRARY_PATH.
_tvbs_add_install() {
    local label="$1" dir="$2" found=0
    if [[ -d "$dir/bin" ]]; then
        export PATH="$dir/bin:$PATH"
        found=1
    fi
    if [[ -d "$dir/lib" ]]; then
        export LD_LIBRARY_PATH="$dir/lib:$LD_LIBRARY_PATH"
        found=1
    elif [[ -d "$dir/lib64" ]]; then
        export LD_LIBRARY_PATH="$dir/lib64:$LD_LIBRARY_PATH"
        found=1
    fi
    if [[ "$found" -eq 1 ]]; then
        echo "[modules] Added: $label ($dir)"
    else
        echo "[modules] WARNING: $label not built yet at $dir"
    fi
}

# Prepend a single lib dir straight onto LD_LIBRARY_PATH — used for the
# rpm2cpio-extracted deps/usr/lib64 trees, which have no bin/ of their own.
_tvbs_add_libdir() {
    local label="$1" dir="$2"
    if [[ -d "$dir" ]]; then
        export LD_LIBRARY_PATH="$dir:$LD_LIBRARY_PATH"
        echo "[modules] Added: $label ($dir)"
    fi
}

# Every project's rpm2cpio RPM extraction (see setup_deps.sh) always lands
# at <project>/sources/$SYSTEM/deps/usr/lib64. Not every project/system
# combination has one (e.g. VTK/frontera needs no extraction at all) —
# _tvbs_add_libdir silently no-ops when it's missing.
_tvbs_add_rpm_deps() {
    local label="$1" project_dir="$2"
    _tvbs_add_libdir "$label rpm2cpio deps" "$project_dir/sources/$SYSTEM/deps/usr/lib64"
}
