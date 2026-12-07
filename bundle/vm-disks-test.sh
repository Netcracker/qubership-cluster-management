#!/bin/bash
# Test of bundle/vm-disks.sh, run by `task test:vm-disks` in a throwaway privileged Ubuntu container: loop devices
# stand in for the data disks behind GCP-style /dev/disk/by-id/google-<key> links. A blank disk is formatted, mounted
# and written to fstab; a re-run changes nothing; a labelled disk that holds data is refused unless VM_DISKS_REUSE=1;
# every refusal exits non-zero without formatting anything.
# Loop devices belong to the host kernel: a container killed with SIGKILL leaves them attached. Clean up on the host
# with `losetup -a | grep qcm-` and `losetup -d <device>` for each line.
# Not Task: it runs inside the container, as root, on loop devices.
set -euo pipefail
shopt -s inherit_errexit

script=$(dirname "$0")/vm-disks.sh
export VM_DISKS_WAIT=4
OPTIONS=defaults,nofail,x-systemd.device-timeout=30,x-systemd.wanted-by=local-fs.target
OPTIONS+=,x-systemd.before=containerd.service,x-systemd.before=kubelet.service
OPTIONS+=,x-systemd.required-by=containerd.service,x-systemd.required-by=kubelet.service
apt-get -qq update >/dev/null
DEBIAN_FRONTEND=noninteractive apt-get -qq install -y --no-install-recommends \
    xfsprogs fdisk e2fsprogs util-linux >/dev/null

work=$(realpath "$(mktemp -d)") failed=0
cleanup() {
    findmnt -rno TARGET | grep -E '^/(var/lib/qcm-|mnt/qcm-)' | sort -r | xargs -r umount -l || true
    # The loop devices of this test, found by their image files (disk runs in a subshell: no array survives it).
    local image loop
    for image in "$work"/*.img; do
        for loop in $(losetup -nO NAME -j "$image"); do losetup -d "$loop" || true; done
    done
    rm -rf "$work"
}
trap cleanup EXIT
mkdir -p /dev/disk/by-id

# The container's /dev is not devtmpfs: a block node the host made after the container started is missing here.
node() { # device name (loop3, loop3p1)
    local sys=/sys/block/$1 want
    [[ $1 != loop*p* ]] || sys=/sys/block/${1%p*}/$1
    # A partition appears in sysfs shortly after the partition table is written; a loop device may not be there yet.
    for _ in 1 2 3 4 5; do [[ -f $sys/dev ]] && break; sleep 1; done
    [[ -f $sys/dev ]] || return 1
    want=$(<"$sys/dev")
    # An existing node may be a stale copy from the host: partition majors are dynamic. Keep it only when it matches.
    [[ ! -b /dev/$1 || $(stat -c '%Hr:%Lr' "/dev/$1") != "${want//[[:space:]]/}" ]] || return 0
    rm -f "/dev/$1"
    mknod "/dev/$1" b "${want%%:*}" "${want##*:}"
}
# Fails unless the loop device is backed by our image: other labs on the host use loop devices too.
own() { # loop device, image
    [[ $(losetup -nO BACK-FILE "$1") == "$2" ]] || { echo "FAIL $1 is not backed by $2" >&2; exit 1; }
}
# A blank 512 MiB disk (XFS needs 300 MiB) linked as /dev/disk/by-id/google-<key>; -P scans its partitions. losetup
# picks and binds a free device in one step; a free device seen a moment earlier may be taken by another lab.
disk() { # key, [-P]
    local key=$1 img loop=''
    img=$work/$1.img
    truncate -s 512M "$img"
    for _ in 1 2 3 4 5; do
        node "$(basename "$(losetup -f)")" || true
        loop=$(losetup -f --show ${2:+"$2"} "$img" 2>/dev/null) && break
        loop=''
    done
    [[ -n $loop ]] || { echo "FAIL no free loop device for $key" >&2; exit 1; }
    own "$loop" "$img"
    ln -sfn "$loop" "/dev/disk/by-id/google-$key"
    echo "$loop"
}
fstype() { blkid -p -o value -s TYPE "$1" 2>/dev/null || true; }
fstab_sum() { cksum </etc/fstab; }
pass() { echo "ok   $*"; }
fail() { echo "FAIL $*"; failed=1; }

# Expect a refusal: non-zero, the message, no new file system on the given blank devices, fstab unchanged.
refuses() { # name, expected message, blank devices (space separated), script arguments...
    local name=$1 message=$2 blanks=$3 before out dev; shift 3
    before=$(fstab_sum)
    if out=$(bash "$script" "$@" 2>&1); then fail "$name: accepted: $out"; return; fi
    grep -qF -- "$message" <<<"$out" || { fail "$name: unexpected message: $out"; return; }
    for dev in $blanks; do [[ -z $(fstype "$dev") ]] || { fail "$name: $dev was formatted"; return; }; done
    [[ $(fstab_sum) == "$before" ]] || { fail "$name: fstab changed"; return; }
    pass "$name"
}

# --- Happy path: blank -> formatted and mounted -> re-run unchanged -> unmounted (reboot) -> mounted again -------
etcd=$(disk qcm-etcd)
containerd=$(disk qcm-containerd)
cp /etc/fstab "$work/fstab-original"
args=(/dev/disk/by-id/google-qcm-etcd /var/lib/qcm-etcd /dev/disk/by-id/google-qcm-containerd /var/lib/qcm-containerd)
out=$(bash "$script" "${args[@]}") || { echo "$out"; fail 'first run failed'; }
if [[ $(fstype "$etcd") == xfs && $(fstype "$containerd") == xfs &&
    $(blkid -p -o value -s LABEL "$etcd") == qcm-data &&
    $(findmnt -rno SOURCE /var/lib/qcm-etcd) == "$etcd" && $(findmnt -rno SOURCE /var/lib/qcm-containerd) == "$containerd" ]] &&
    grep -qxF "UUID=$(blkid -p -o value -s UUID "$etcd") /var/lib/qcm-etcd xfs $OPTIONS 0 2" /etc/fstab
then pass 'blank disks formatted (label qcm-data), mounted and in fstab by UUID'; else fail "first run: $out"; fi
backups=(/etc/fstab.vm-disks.*.bak)
if [[ ${#backups[@]} == 1 && -f ${backups[0]} ]] && cmp -s "${backups[0]}" "$work/fstab-original"; then
    pass 'one fstab backup per run, with the original content'
else fail "fstab backups: ${backups[*]}"; fi
sum=$(fstab_sum) uuid=$(blkid -p -o value -s UUID "$etcd")
out=$(bash "$script" "${args[@]}") || fail "re-run failed: $out"
if [[ $(grep -c ': unchanged$' <<<"$out") == 2 && $(fstab_sum) == "$sum" ]]; then pass 're-run changes nothing'
else fail "re-run: $out"; fi
umount /var/lib/qcm-etcd
out=$(bash "$script" "${args[@]}") || fail "remount failed: $out"
if [[ $(findmnt -rno SOURCE /var/lib/qcm-etcd) == "$etcd" && $(blkid -p -o value -s UUID "$etcd") == "$uuid" &&
    $(fstab_sum) == "$sum" ]]; then pass 'an unmounted formatted disk is mounted again, not reformatted'
else fail "remount: $out"; fi

# An XFS disk of ours (label) that is not mounted and has no fstab line: mounted, not reformatted.
lab=$(disk qcm-lab)
own "$lab" "$work/qcm-lab.img" && mkfs.xfs -q -L qcm-data "$lab"
labuuid=$(blkid -p -o value -s UUID "$lab")
out=$(bash "$script" /dev/disk/by-id/google-qcm-lab /var/lib/qcm-lab) || fail "labelled disk: run failed: $out"
if [[ $(blkid -p -o value -s UUID "$lab") == "$labuuid" && $(findmnt -rno SOURCE /var/lib/qcm-lab) == "$lab" ]] &&
    grep -qxF "UUID=$labuuid /var/lib/qcm-lab xfs $OPTIONS 0 2" /etc/fstab
then pass 'XFS labelled qcm-data without an fstab line is mounted, not reformatted'
else fail "labelled disk: $out"; fi

# A labelled disk that holds files and has no fstab line (a data volume that outlived its VM): refused, not mounted,
# fstab unchanged, no probe mount left behind; with VM_DISKS_REUSE=1 it is mounted as it is.
old=$(disk qcm-old)
own "$old" "$work/qcm-old.img" && mkfs.xfs -q -L qcm-data "$old"
mkdir -p /mnt/qcm-old && mount "$old" /mnt/qcm-old && echo member >/mnt/qcm-old/data && umount /mnt/qcm-old
refuses 'labelled disk with data and no fstab line' 'holds data from an earlier install' '' \
    /dev/disk/by-id/google-qcm-old /var/lib/qcm-old
if [[ -z $(findmnt -rno TARGET -S "$old") && -z $(compgen -G '/run/vm-disks-probe.*' || true) ]]
then pass 'refused disk is not mounted and leaves no temporary mount'
else fail 'refused disk is still mounted or a probe mount is left'; fi
out=$(VM_DISKS_REUSE=1 bash "$script" /dev/disk/by-id/google-qcm-old /var/lib/qcm-old) || fail "reuse: run failed: $out"
if [[ $(findmnt -rno SOURCE /var/lib/qcm-old) == "$old" && -f /var/lib/qcm-old/data ]]
then pass 'VM_DISKS_REUSE=1 mounts a labelled disk with data as it is'
else fail "reuse: $out"; fi

# fstab recovery: an XFS disk without our label but with our fstab line (label lost or never written).
cp /etc/fstab "$work/fstab"
rec=$(disk qcm-rec)
own "$rec" "$work/qcm-rec.img" && mkfs.xfs -q "$rec"
recuuid=$(blkid -p -o value -s UUID "$rec")
echo "UUID=$recuuid /var/lib/qcm-rec xfs $OPTIONS 0 2" >>/etc/fstab
sum=$(fstab_sum)
out=$(bash "$script" /dev/disk/by-id/google-qcm-rec /var/lib/qcm-rec) || fail "fstab recovery: run failed: $out"
if [[ $(findmnt -rno SOURCE /var/lib/qcm-rec) == "$rec" && $(blkid -p -o value -s UUID "$rec") == "$recuuid" &&
    $(fstab_sum) == "$sum" ]]; then pass 'XFS without label but with its fstab line is mounted (fstab recovery)'
else fail "fstab recovery: $out"; fi
cp "$work/fstab" /etc/fstab

# Our fstab line with other options would not order containerd and kubelet after the disk: refused.
opt=$(disk qcm-opt)
own "$opt" "$work/qcm-opt.img" && mkfs.xfs -q "$opt"
echo "UUID=$(blkid -p -o value -s UUID "$opt") /var/lib/qcm-opt xfs defaults 0 2" >>/etc/fstab
refuses 'existing fstab line with other options' 'replace the options of that line' '' \
    /dev/disk/by-id/google-qcm-opt /var/lib/qcm-opt
if ! mountpoint -q /var/lib/qcm-opt; then pass 'disk with the wrong fstab options is not mounted'
else fail 'disk with the wrong fstab options was mounted'; fi
cp "$work/fstab" /etc/fstab

# --- Refusals ----------------------------------------------------------------------------------------------------
refuses 'device path that is not a stable cloud path' 'not a stable data disk path' '' /dev/sdb /var/lib/qcm-x
refuses 'system mount path' 'not an allowed mount path' '' /dev/disk/by-id/google-qcm-etcd /etc
refuses 'relative mount path' 'not an allowed mount path' '' /dev/disk/by-id/google-qcm-etcd var/lib/qcm-x
refuses 'device missing' 'no such device' '' /dev/disk/by-id/google-qcm-missing /var/lib/qcm-missing

ext=$(disk qcm-ext)
own "$ext" "$work/qcm-ext.img" && mkfs.ext4 -q -F "$ext"
refuses 'foreign file system' 'holds a ext4 file system' '' /dev/disk/by-id/google-qcm-ext /var/lib/qcm-ext
if [[ $(fstype "$ext") == ext4 ]]; then pass 'foreign file system kept'; else fail 'foreign file system changed'; fi

xfs=$(disk qcm-xfs)
own "$xfs" "$work/qcm-xfs.img" && mkfs.xfs -q -L other "$xfs"
refuses 'XFS of another system (no qcm-data label, no fstab line)' 'did not create' '' \
    /dev/disk/by-id/google-qcm-xfs /var/lib/qcm-xfs

part=$(disk qcm-part)
own "$part" "$work/qcm-part.img" && echo 'type=83' | sfdisk -q "$part" >/dev/null 2>&1
refuses 'partition table' 'partition table' '' /dev/disk/by-id/google-qcm-part /var/lib/qcm-part

# A disk whose partition holds a mounted file system, as the root disk does (the root disk of the host is never used).
rootlike=$(disk qcm-rootlike -P)
own "$rootlike" "$work/qcm-rootlike.img" && echo 'type=83' | sfdisk -q "$rootlike" >/dev/null 2>&1
node "$(basename "$rootlike")p1" || { echo "FAIL no partition node for $rootlike" >&2; exit 1; }
own "$rootlike" "$work/qcm-rootlike.img" && mkfs.xfs -q "${rootlike}p1"
mkdir -p /mnt/qcm-root && mount "${rootlike}p1" /mnt/qcm-root
refuses 'disk of a mounted partition (root disk)' 'has partitions or holders' '' \
    /dev/disk/by-id/google-qcm-rootlike /var/lib/qcm-rootlike

mounted=$(disk qcm-mounted)
own "$mounted" "$work/qcm-mounted.img" && mkfs.xfs -q -L qcm-data "$mounted"
mkdir -p /mnt/qcm-mounted && mount "$mounted" /mnt/qcm-mounted
refuses 'disk mounted elsewhere' 'holds a mounted file system' '' /dev/disk/by-id/google-qcm-mounted /var/lib/qcm-m
refuses 'mounted disk, already its path' 'holds a mounted file system' '' /dev/disk/by-id/google-qcm-mounted /mnt/qcm-mounted

blank=$(disk qcm-blank)
mkdir -p /var/lib/qcm-full && touch /var/lib/qcm-full/data
refuses 'non-empty mount path' 'is not empty' "$blank" /dev/disk/by-id/google-qcm-blank /var/lib/qcm-full
cp /etc/fstab "$work/fstab"
echo 'UUID=00000000-0000-0000-0000-000000000000 /var/lib/qcm-other xfs defaults 0 2' >>/etc/fstab
refuses 'fstab line with another UUID' 'already mounts another file system' "$blank" \
    /dev/disk/by-id/google-qcm-blank /var/lib/qcm-other
cp "$work/fstab" /etc/fstab
refuses 'one bad disk stops all (nothing formatted)' 'holds a ext4 file system' "$blank" \
    /dev/disk/by-id/google-qcm-blank /var/lib/qcm-blank /dev/disk/by-id/google-qcm-ext /var/lib/qcm-ext
refuses 'same mount path twice' 'given twice' "$blank" \
    /dev/disk/by-id/google-qcm-blank /var/lib/qcm-blank /dev/disk/by-id/google-qcm-ext /var/lib/qcm-blank
refuses 'nested mount paths' 'are nested' "$blank" \
    /dev/disk/by-id/google-qcm-blank /var/lib/qcm-blank /dev/disk/by-id/google-qcm-ext /var/lib/qcm-blank/sub

if ((failed == 0)); then echo 'test:vm-disks: ok'; else echo 'test:vm-disks: FAILED'; exit 1; fi
