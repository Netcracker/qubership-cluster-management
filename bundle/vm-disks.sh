#!/bin/bash
# Runs as root on a cluster node before Kubemarine (task -d local vms:disks pipes it over SSH through the jump host).
# Arguments: pairs of <device> <mount path> from the `disks` output of the node VM group. A blank data disk gets XFS
# with the label qcm-data, a line in /etc/fstab by UUID and is mounted; a second run changes nothing. Every disk is
# checked before any is formatted, and the script stops without changes when a device is not provably a blank disk or
# a data disk this script formatted. A disk with the label qcm-data but without a line of this script in /etc/fstab
# (for example a data volume that survived the replacement of its VM) is mounted read-only first; when it holds
# files the script stops, unless VM_DISKS_REUSE=1 says to mount it as it is.
# Not Task: it runs on the node, which has no Task.
set -euo pipefail
# Without it a failing command inside $(...) is ignored by `set -e` (die inside a function in a substitution).
shopt -s inherit_errexit

FSTAB=/etc/fstab
LABEL=qcm-data
# The mount waits for its disk at boot; containerd and kubelet do not start without it (no silent writes to the OS
# disk), while the node itself still boots and stays reachable (nofail). With required-by alone the fstab generator
# links the mount only to containerd and kubelet; wanted-by=local-fs.target mounts it at boot like any other entry.
OPTIONS=defaults,nofail,x-systemd.device-timeout=30,x-systemd.wanted-by=local-fs.target
OPTIONS+=,x-systemd.before=containerd.service,x-systemd.before=kubelet.service
OPTIONS+=,x-systemd.required-by=containerd.service,x-systemd.required-by=kubelet.service

die() { echo "vm-disks: $*" >&2; exit 1; }

# The temporary read-only mount of reuse_check; the EXIT trap removes it on every way out.
PROBE_DIR=''
probe_cleanup() {
    [[ -n $PROBE_DIR ]] || return 0
    if mountpoint -q "$PROBE_DIR" 2>/dev/null; then umount "$PROBE_DIR" || umount -l "$PROBE_DIR" || true; fi
    rmdir "$PROBE_DIR" 2>/dev/null || true
    PROBE_DIR=''
}
trap probe_cleanup EXIT

# Stable guest paths only (no /dev/sd* guessing): AWS NVMe by volume ID, Azure by LUN (waagent or azure-vm-utils
# rules), GCP by device name.
device_ok() {
    [[ $1 =~ ^/dev/disk/by-id/nvme-Amazon_Elastic_Block_Store_vol([0-9a-f]{8}|[0-9a-f]{17})$ ||
        $1 =~ ^/dev/disk/azure/scsi1/lun([0-9]|10)$ ||
        $1 =~ ^/dev/disk/azure/data/by-lun/([0-9]|10)$ ||
        $1 =~ ^/dev/disk/by-id/google-[a-z][a-z0-9-]{0,30}$ ]]
}
# An absolute path of plain components without symlinks, not a system directory and not under one.
mount_path_ok() {
    local p=$1
    [[ $p =~ ^(/[A-Za-z0-9_][A-Za-z0-9._-]*)+$ && ! $p =~ /\.\.?(/|$) ]] || return 1
    [[ $(realpath -m "$p") == "$p" ]] || return 1
    case $p in
        /bin | /boot | /dev | /etc | /home | /lib | /lib64 | /opt | /proc | /root | /run | /sbin | /srv | /sys | /tmp | \
            /usr | /var | /var/lib | /var/log | /boot/* | /dev/* | /etc/* | /proc/* | /run/* | /sys/* | /usr/*) return 1 ;;
    esac
}
# The paths a device may appear under: Azure has two rule sets for the same LUN.
candidates() {
    case $1 in
        /dev/disk/azure/scsi1/lun*) echo "$1 /dev/disk/azure/data/by-lun/${1##*lun}" ;;
        /dev/disk/azure/data/by-lun/*) echo "/dev/disk/azure/scsi1/lun${1##*/} $1" ;;
        *) echo "$1" ;;
    esac
}
# The block device behind a stable path; waits for the attachment, fails when the candidates disagree.
resolve() {
    local path found deadline=$((SECONDS + WAIT)) real=''
    while :; do
        found=''
        for path in $(candidates "$1"); do
            [[ -e $path ]] || continue
            [[ -z $found || $(readlink -f "$path") == "$found" ]] ||
                die "$1: $(candidates "$1") point to different devices."
            found=$(readlink -f "$path")
        done
        [[ -n $found ]] && { real=$found; break; }
        ((SECONDS < deadline)) || die "$1: no such device after ${WAIT}s (tried: $(candidates "$1"))."
        sleep 2
    done
    [[ -b $real ]] || die "$1 -> $real is not a block device."
    echo "$real"
}
# Every block device that holds a mounted file system or active swap, with all devices below it (partition -> disk,
# LVM or RAID -> members): a data disk must not be one of them, unless it is mounted exactly where it belongs.
# --nofsroot: a bind or subvolume mount shows the device without its [/subdir].
busy_devices() {
    local mounts swaps source
    # Own assignments: a failing findmnt must stop the run, not read as "nothing is mounted".
    mounts=$(findmnt -rno SOURCE --nofsroot) || die 'findmnt failed; cannot tell which devices are in use.'
    swaps=$(tail -n +2 /proc/swaps | cut -d' ' -f1) || die 'Cannot read /proc/swaps.'
    while read -r source; do
        [[ $source == /dev/* && -b $source ]] || continue
        lsblk -nrso NAME "$(readlink -f "$source")"
    done <<<"$mounts"$'\n'"$swaps" | sort -u
}
# The first and the last MiB must read: signatures also live at 64 KiB and at the end of a disk (GPT backup, RAID).
readable() {
    local size
    size=$(blockdev --getsize64 "$1") || return 1
    [[ $size =~ ^[0-9]+$ ]] || return 1
    dd if="$1" of=/dev/null bs=1M count=1 status=none || return 1
    if ((size > 1048576)); then
        dd if="$1" of=/dev/null bs=1M count=1 iflag=skip_bytes skip=$((size - 1048576)) status=none || return 1
    fi
}
# Signatures of a device: TYPE, PTTYPE, UUID, LABEL. Only "nothing found" (exit 2 without a message) means blank:
# blkid also exits 2 when it cannot open or read the device, and then it says so on stderr.
probe() {
    local out rc=0 key value errfile err
    fstype='' pttype='' uuid='' label=''
    errfile=$(mktemp) || die 'Cannot create a temporary file.'
    out=$(blkid -p -o export "$1" 2>"$errfile") || rc=$?
    err=$(<"$errfile")
    rm -f "$errfile"
    case $rc in
        0) while IFS='=' read -r key value; do
               case $key in TYPE) fstype=$value ;; PTTYPE) pttype=$value ;; UUID) uuid=$value ;; LABEL) label=$value ;; esac
           done <<<"$out" ;;
        2) [[ -z $err ]] || die "$1: blkid failed: $err; not touched." ;;
        *) die "$1: blkid cannot tell what it holds (exit $rc); not touched." ;;
    esac
}
# The device fields of the non-comment fstab lines that mount at $1 (a trailing slash ignored), and the mount fields of
# the lines for UUID $2.
fstab_sources() { awk -v p="$1" '$1 !~ /^#/ {t = $2; sub(/\/$/, "", t); if (t == p) print $1}' "$FSTAB"; }
# The options field of the line that mounts UUID $2 at $1.
fstab_options() {
    awk -v p="$1" -v u="UUID=$2" '$1 !~ /^#/ {t = $2; sub(/\/$/, "", t); if (t == p && $1 == u) print $4}' "$FSTAB"
}
# Stops unless the XFS file system on $1 is empty. Read-only, but with log recovery (as any mount does): without it a
# disk cut off mid-write could look empty and pass.
reuse_check() { # device, path (for the messages)
    local listing
    PROBE_DIR=$(mktemp -d /run/vm-disks-probe.XXXXXX) || die 'Cannot create a temporary directory under /run.'
    mount -t xfs -o ro,nouuid "$1" "$PROBE_DIR" || {
        probe_cleanup
        die "$2 -> $1: cannot mount it read-only to look at it; not touched."
    }
    listing=$(find "$PROBE_DIR" -mindepth 1 -maxdepth 1 -print -quit) || {
        probe_cleanup
        die "$2 -> $1: cannot read it; not touched."
    }
    probe_cleanup
    [[ -z $listing ]] ||
        die "$2 -> $1 holds data from an earlier install; not touched. Set VM_DISKS_REUSE=1 to mount it as it is."
}
fstab_targets() { awk -v u="UUID=$1" '$1 !~ /^#/ && $1 == u {print $2}' "$FSTAB"; }

main() {
    local path mp dev name sigs sources targets action i other busy type parts opts svc unit req tool tmp backup=''
    local -a devs=() paths=() actions=() srcs=()
    local now
    (($# > 0 && $# % 2 == 0)) || die 'Usage: vm-disks.sh <device> <mount path> [<device> <mount path> ...]'
    WAIT=${VM_DISKS_WAIT:-60}
    [[ $WAIT =~ ^[0-9]+$ ]] || die 'VM_DISKS_WAIT must be a number of seconds.'
    REUSE=${VM_DISKS_REUSE:-}
    [[ -z $REUSE || $REUSE == 1 ]] || die 'VM_DISKS_REUSE must be empty or 1.'
    for tool in blkid blockdev findmnt flock lsblk mkfs.xfs mktemp mount mountpoint realpath umount wipefs; do
        command -v "$tool" >/dev/null || die "$tool is missing."
    done
    [[ -f $FSTAB ]] || die "$FSTAB is missing."
    exec 9>/run/vm-disks.lock
    flock -n 9 || die 'Another run of vm-disks is in progress on this node.'
    # First boot: cloud-init (user data) may still be setting up disks. Exit 2 = done with recoverable errors.
    if command -v cloud-init >/dev/null; then
        local rc=0
        timeout 900 cloud-init status --wait >/dev/null 2>&1 || rc=$?
        ((rc == 0 || rc == 2)) || die "cloud-init has not finished (exit $rc)."
    fi

    busy=$(busy_devices)
    while (($#)); do
        path=$1 mp=$2; shift 2
        device_ok "$path" || die "$path is not a stable data disk path of AWS, Azure or GCP."
        mount_path_ok "$mp" || die "$mp is not an allowed mount path (absolute, no symlinks, not a system directory)."
        for other in "${paths[@]}"; do
            [[ $other != "$mp" ]] || die "$mp is given twice."
            [[ $mp/ != "$other"/* && $other/ != "$mp"/* ]] || die "$mp and $other are nested."
        done
        dev=$(resolve "$path")
        name=${dev#/dev/}
        for other in "${devs[@]}"; do [[ $other != "$dev" ]] || die "$path: $dev is given twice."; done

        # Own assignments: a failing lsblk must stop the run, not read as "no partitions".
        type=$(lsblk -dno TYPE "$dev") || die "$path -> $dev: lsblk failed."
        [[ $type =~ ^(disk|loop)$ ]] || die "$path -> $dev is not a whole disk."
        parts=$(lsblk -nro NAME "$dev") || die "$path -> $dev: lsblk failed."
        [[ -z $(tail -n +2 <<<"$parts") ]] || die "$path -> $dev has partitions or holders; not touched."
        readable "$dev" || die "$path -> $dev: cannot read the start and the end of the device."
        probe "$dev"
        if [[ -z $fstype && -z $pttype ]]; then
            # blkid -p found nothing here. wipefs -n (no change) also reports what blkid skips, such as a signature
            # with a bad checksum or a GPT without its protective MBR. Never mkfs.xfs -f: it would overwrite them.
            sigs=$(wipefs -n "$dev" 2>&1) || die "$path -> $dev: wipefs failed: $sigs; not touched."
            [[ -z $sigs ]] || die "$path -> $dev has signatures blkid -p did not report: $sigs; not touched."
        fi
        [[ -z $pttype ]] || die "$path -> $dev has a $pttype partition table; not touched."
        [[ -z $fstype || $fstype == xfs ]] || die "$path -> $dev holds a $fstype file system; not touched."
        sources=$(fstab_sources "$mp") targets=''
        [[ -z $uuid ]] || targets=$(fstab_targets "$uuid")
        if [[ -n $uuid && $sources == "UUID=$uuid" ]]; then
            # Our line must carry the options this script writes: the start order of containerd and kubelet needs them.
            opts=$(fstab_options "$mp" "$uuid")
            [[ $opts == "$OPTIONS" ]] ||
                die "$FSTAB mounts $dev at $mp with options '$opts'; replace the options of that line with: $OPTIONS"
        fi

        if grep -qxF "$name" <<<"$busy"; then
            # Already in use: fine only when this disk alone is mounted at this path and fstab says so.
            [[ $(findmnt -rno TARGET -S "$dev") == "$mp" && $sources == "UUID=$uuid" ]] ||
                die "$path -> $dev holds a mounted file system or swap (or the root disk); not touched."
            devs+=("$dev") paths+=("$mp") actions+=(unchanged) srcs+=("$path")
            continue
        fi
        [[ -z $sources || ($sources == "UUID=$uuid" && -n $uuid) ]] ||
            die "$FSTAB already mounts another file system at $mp; not touched."
        [[ -z $targets || $targets == "$mp" ]] || die "$FSTAB mounts $dev (UUID $uuid) elsewhere: $targets."
        # An XFS disk is ours only with our label or our fstab line: a disk of another system is never mounted.
        [[ -z $fstype || $label == "$LABEL" || -n $sources ]] ||
            die "$path -> $dev holds an XFS file system that this step did not create (label '$label'); not touched."
        ! mountpoint -q "$mp" 2>/dev/null || die "$mp is a mount point of another file system."
        if [[ -e $mp ]]; then
            [[ -d $mp && ! -L $mp ]] || die "$mp exists and is not a directory."
            [[ -z $(find "$mp" -mindepth 1 -maxdepth 1 -print -quit) ]] ||
                die "$mp is not empty; move its data away first (docs/vm-installation.md)."
        fi
        action=mount
        [[ -n $fstype ]] || action=format
        # Labelled, but not by this node's fstab: a volume that outlived another VM may hold its data (etcd members).
        [[ $action != mount || -n $sources || $REUSE == 1 ]] || reuse_check "$dev" "$path"
        devs+=("$dev") paths+=("$mp") actions+=("$action") srcs+=("$path")
    done

    # The checks above may have waited for devices: nothing may have been mounted on the chosen disks meanwhile.
    busy=$(busy_devices)
    for i in "${!devs[@]}"; do
        [[ ${actions[$i]} == unchanged ]] || ! grep -qxF "${devs[$i]#/dev/}" <<<"$busy" ||
            die "${devs[$i]} came into use during the checks; not touched."
    done

    # One backup of fstab per run, made before the first change and only when a line will be added.
    for i in "${!devs[@]}"; do
        [[ ${actions[$i]} != unchanged && -z $(fstab_sources "${paths[$i]}") ]] || continue
        backup=$FSTAB.vm-disks.$(date -u +%Y%m%dT%H%M%SZ).bak
        cp -p "$FSTAB" "$backup"
        echo "vm-disks: previous $FSTAB saved as $backup"
        break
    done

    # All checks passed: change the disks.
    for i in "${!devs[@]}"; do
        dev=${devs[$i]} mp=${paths[$i]}
        if [[ ${actions[$i]} == unchanged ]]; then echo "vm-disks: $dev at $mp: unchanged"; continue; fi
        # The kernel name can change between the checks and here (a disk detached and attached again): mkfs and the
        # fstab line must get the disk that was checked.
        now=$(resolve "${srcs[$i]}")
        [[ $now == "$dev" ]] || die "${srcs[$i]} now points to $now, not $dev; not touched."
        if [[ ${actions[$i]} == format ]]; then
            # No -f: mkfs.xfs itself refuses a device with a signature it knows.
            mkfs.xfs -q -L "$LABEL" "$dev"
            echo "vm-disks: $dev: formatted (xfs, label $LABEL)"
        fi
        probe "$dev"
        [[ -n $uuid ]] || die "$dev: no UUID after formatting."
        if [[ -z $(fstab_sources "$mp") ]]; then
            # The new file is written next to the old one and moved over it: a cut-off run never leaves half a file.
            tmp=$(mktemp "$FSTAB.vm-disks.XXXXXX") || die "Cannot create a temporary file next to $FSTAB."
            cp -p "$FSTAB" "$tmp"
            # A last line without a newline would swallow the new entry.
            [[ -z $(tail -c1 "$tmp") ]] || echo >>"$tmp"
            printf 'UUID=%s %s xfs %s 0 2\n' "$uuid" "$mp" "$OPTIONS" >>"$tmp"
            [[ $(findmnt --fstab -F "$tmp" -rno SOURCE --mountpoint "$mp") == "UUID=$uuid" ]] || {
                rm -f "$tmp"
                die "$FSTAB would not parse with the new line for $mp; left the file as it was."
            }
            mv -f "$tmp" "$FSTAB"
        fi
    done
    # systemd regenerates the mount units from the new fstab before anything is mounted.
    # Harmless when nothing changed, and the units must be current for the RequiredBy check below.
    if [[ -d /run/systemd/system ]]; then systemctl daemon-reload; fi
    for i in "${!devs[@]}"; do
        [[ ${actions[$i]} != unchanged ]] || continue
        mkdir -p "${paths[$i]}"
        mount "${paths[$i]}"
        echo "vm-disks: ${devs[$i]} at ${paths[$i]}: mounted"
    done
    # Without these dependencies containerd and kubelet would start with the disk missing and write to the OS disk.
    # Not covered by task test:vm-disks (no systemd in the container); checked on a node.
    [[ -d /run/systemd/system ]] || return 0
    # The step runs before Kubemarine installs containerd and kubelet, so their units may not exist yet and systemctl
    # shows no reverse dependency: check the links the fstab generator wrote for them instead.
    for i in "${!devs[@]}"; do
        unit=$(systemd-escape -p --suffix=mount "${paths[$i]}") || die "Cannot name the mount unit of ${paths[$i]}."
        for svc in containerd kubelet; do
            req=/run/systemd/generator/$svc.service.requires/$unit
            [[ -L $req ]] || die "$unit is not required by $svc.service (no $req); check the options of its $FSTAB line."
        done
        # Mounted at boot, not only when containerd or kubelet starts.
        req=/run/systemd/generator/local-fs.target.wants/$unit
        [[ -L $req ]] || die "$unit is not wanted by local-fs.target (no $req); check the options of its $FSTAB line."
    done
}

# One call at the end: a transfer cut short (the script is piped to bash -s) runs nothing.
main "$@"
