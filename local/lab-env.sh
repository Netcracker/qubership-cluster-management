#!/usr/bin/env bash
# Local lab environments on one Docker host (a VM, WSL 2, a CI runner), called by Taskfile.yml on the host.
# Each checkout (a worktree, a parallel session) leases its own numbered slot, so labs started from several checkouts
# at once never share a Compose project, a host port, a Docker network or a customer environment name.
# Bash, not Task: lease, admission and release are steps over the Docker state of the host that branch on what the
# previous one found (owners, slots, the queue), shared by several tasks.
#
# The lease is the slot's Docker network: a network name exists once per Docker host, so `docker network create`
# is the atomic step, and its labels qcm.lab.slot and qcm.lab.owner (the checkout path) say whose it is. The checkout
# keeps its slot in .local-runtime/lab.env, which Compose reads (--env-file) and the tools container gets as its
# environment. This file is the only place the slot's names and ports are defined.
#
# Slot 0 has the slot-0 layout: projects atmos-local and atmos-local-azure, network aws-local_default,
# environment names without a suffix and ports 4566, 80, 4500, 4577... The first checkout on a host gets it, and so
# does the checkout whose Compose containers use an existing unlabelled aws-local_default; a slot whose subnet is taken
# (a VPN, kind) is skipped, so LAB_NET_PREFIX, not the order of checkouts, decides who keeps slot 0. Slot N
# (1..QCM_LAB_MAX_SLOT, default and maximum 9: the ports end below slot 0's EC2 range 30000+):
#   projects qcm-lab-N, qcm-lab-N-azure; network qcm-lab-N (10.99.N.0/24); environment names <name>-sN;
#   host ports in 20000+1000*N .. +999.
# admit (after acquire) waits until the host has memory for the lab: see cmd_admit.
# Usage: local/lab-env.sh acquire | admit | check | show | list | stop-all | release | selftest
set -euo pipefail
cd "$(dirname "$0")/.."

ROOT=$PWD FILE=.local-runtime/lab.env LEGACY=aws-local_default
MAX=${QCM_LAB_MAX_SLOT:-9}
if ! { [[ $MAX =~ ^[0-9]+$ ]] && ((MAX <= 9)); }; then echo "QCM_LAB_MAX_SLOT must be 0..9, not $MAX." >&2; exit 1; fi
LAB_PROJECTS='^(atmos-local(-azure)?|qcm-lab-[0-9]+(-azure)?|qcm-registry-cache|qcm-artifact-cache)$'

die() { echo "$*" >&2; exit 1; }
network_of() { if (($1 == 0)); then echo "$LEGACY"; else echo "qcm-lab-$1"; fi; }
project_of() { if (($1 == 0)); then echo atmos-local; else echo "qcm-lab-$1"; fi; }
label_of() { docker network inspect -f "{{with index .Labels \"$2\"}}{{.}}{{end}}" "$1" 2>/dev/null; }
saved_slot() { sed -n 's/^QCM_LAB_SLOT=\([0-9][0-9]*\)$/\1/p' "$FILE" 2>/dev/null || true; }

# Whether this checkout owns the slot's network: by label, or for an unlabelled aws-local_default (a slot-0 lab created
# without lab-env.sh) by the Compose working directory of its floci container.
owns() {
    local net; net=$(network_of "$1")
    [[ $(label_of "$net" qcm.lab.owner) == "$ROOT" ]] && return 0
    (($1 == 0)) && [[ -z $(label_of "$net" qcm.lab.owner) ]] &&
        docker ps -a --filter "network=$LEGACY" --filter label=com.docker.compose.service=floci \
            --format '{{.Label "com.docker.compose.project.working_dir"}}' |
        grep -qxF "$ROOT/local"
}

# Takes slot N for this checkout or confirms it is ours; fails when another checkout has it or its subnet is taken.
claim() {
    local net subnet err; net=$(network_of "$1")
    if docker network inspect "$net" >/dev/null 2>&1; then owns "$1"; return; fi
    if (($1 == 0)); then subnet=${QCM_LAB_NET_PREFIX:-172.18}.0; else subnet=10.99.$1; fi
    # qcm.lab.mem_mib: the memory budget of the lab (QCM_LAB_MEM_MIB from lab:up), which admit adds up per host.
    err=$(docker network create --subnet "$subnet.0/$( (($1 == 0)) && echo 16 || echo 24)" --gateway "$subnet.1" \
        --label "qcm.lab.slot=$1" --label "qcm.lab.owner=$ROOT" --label "qcm.lab.mem_mib=${QCM_LAB_MEM_MIB:-0}" \
        "$net" 2>&1 >/dev/null) && return 0
    # Another checkout created it a moment ago: the slot is taken (or ours, if that was an earlier attempt of ours).
    [[ $err == *"already exists"* ]] && { owns "$1"; return; }
    # The subnet is used by another network (a VPN, kind...): say so and let acquire try the next slot.
    [[ $err == *[Pp]ool*overlap* ]] && { echo "Slot $1 skipped: subnet $subnet.0 is in use ($err)." >&2; return 1; }
    die "Cannot create the lab network $net: $err"
}

# Group id of the Docker socket as the containers see it (on Docker Desktop that is the VM, not the host file), read in
# a container of ALPINE_IMAGE of Taskfile.yml (QCM_ALPINE_IMAGE; Docker pulls it when it is missing).
docker_gid() {
    docker run --rm -v /var/run/docker.sock:/var/run/docker.sock "$QCM_ALPINE_IMAGE" \
        stat -c %g /var/run/docker.sock
}

write_env() {
    local slot=$1 net base sfx aws ui alb api az azapi eks aks ssh app b gid
    net=$(network_of "$slot")
    # Before the heredoc: a failed query there would leave the value empty and still write the file.
    gid=$(docker_gid)
    # The first three octets come from the network itself: a slot-0 network may predate QCM_LAB_NET_PREFIX.
    base=$(docker network inspect -f '{{range .IPAM.Config}}{{.Subnet}} {{end}}' "$net")
    [[ $base =~ ^([0-9]+\.[0-9]+\.[0-9]+)\.0/ ]] || die "Unexpected subnet '$base' of network $net."
    base=${BASH_REMATCH[1]}
    if ((slot == 0)); then
        sfx='' aws=4566 ui=4500 alb=80 api=4590 az=4577 azapi=4591 eks=6500 aks=6600 ssh=2200 app=30000
    else
        b=$((20000 + 1000 * slot)) sfx=-s$slot
        aws=$((b + 566)) ui=$((b + 500)) alb=$((b + 80)) api=$((b + 590)) az=$((b + 577)) azapi=$((b + 591))
        eks=$((b + 600)) aks=$((b + 700)) ssh=$((b + 200)) app=$((b + 800))
    fi
    mkdir -p .local-runtime
    cat >"$FILE.tmp" <<EOF
# Lab environment of this checkout, written by local/lab-env.sh acquire; read by Compose (--env-file).
QCM_LAB_SLOT=$slot
QCM_LAB_SUFFIX=$sfx
QCM_LAB_PROJECT=$(project_of "$slot")
QCM_LAB_AZURE_PROJECT=$(project_of "$slot")-azure
QCM_LAB_NETWORK=$net
QCM_LAB_FLOCI_IP=$base.2
QCM_LAB_UI_IP=$base.3
QCM_LAB_AWS_PORT=$aws
QCM_LAB_UI_PORT=$ui
QCM_LAB_ALB_PORT=$alb
QCM_LAB_API_PORT=$api
QCM_LAB_AZURE_PORT=$az
QCM_LAB_AZURE_API_PORT=$azapi
QCM_LAB_EKS_PORT_MIN=$eks
QCM_LAB_EKS_PORT_MAX=$((eks + 99))
QCM_LAB_AKS_PORT_MIN=$aks
QCM_LAB_AKS_PORT_MAX=$((aks + 99))
QCM_LAB_SSH_PORT_MIN=$ssh
QCM_LAB_SSH_PORT_MAX=$((ssh + 99))
QCM_LAB_APP_PORT_MIN=$app
QCM_LAB_APP_PORT_MAX=$((app + $( ((slot == 0)) && echo 999 || echo 199)))
QCM_LAB_NAMESPACE=${sfx#-}
# The Nexus archive for the lab machines (task lab:nexus-cache); empty: they download it from the Internet.
QCM_LAB_NEXUS_MIRROR=$([[ ${QCM_NEXUS_CACHE:-} == false ]] || echo "http://$base.249:8000/nexus")
# The lab sidecar runs as this user (reads the 0600 token) with the group of the Docker socket.
QCM_LAB_UID=$(id -u)
QCM_LAB_GID=$(id -g)
QCM_LAB_DOCKER_GID=$gid
EOF
    mv "$FILE.tmp" "$FILE"
}

# The helper image of the Docker queries (docker_gid, mem_available): ALPINE_IMAGE of Taskfile.yml, which lab:up passes.
alpine_required() {
    [[ -n ${QCM_ALPINE_IMAGE:-} ]] || die 'QCM_ALPINE_IMAGE is not set: run task lab:up (it passes ALPINE_IMAGE of Taskfile.yml).'
}

cmd_acquire() {
    alpine_required
    local slot; slot=$(saved_slot)
    if [[ -n $slot ]]; then
        # A checkout keeps its slot: its OpenTofu state and Floci data refer to the names of that slot.
        claim "$slot" || die "Lab environment $slot of this checkout ($(network_of "$slot")) belongs to" \
            "$(label_of "$(network_of "$slot")" qcm.lab.owner) now. Destroy what this checkout deployed," \
            "remove $FILE and run task lab:up again for a new one."
    else
        for ((slot = 0; slot <= MAX; slot++)); do claim "$slot" && break; done
        ((slot <= MAX)) || die "All lab environments 0..$MAX of this Docker host are taken (task lab:list):" \
            "release one (task lab:release in its checkout)."
    fi
    write_env "$slot"
    echo "Lab environment $slot ($(network_of "$slot")) for $ROOT; settings in $FILE." >&2
}

# Whether a Compose service of slot N runs (AWS or Azure project).
running() {
    [[ -n $(docker ps -q --filter "label=com.docker.compose.project=$(project_of "$1")") ]] ||
        [[ -n $(docker ps -q --filter "label=com.docker.compose.project=$(project_of "$1")-azure") ]]
}

# MemAvailable of the Docker host in MiB (a container reads the kernel's /proc/meminfo; same image as docker_gid).
mem_available() {
    docker run --rm "$QCM_ALPINE_IMAGE" \
        awk '/^MemAvailable:/ {print int($2 / 1024)}' /proc/meminfo
}

# When the lease of network NET was taken, in UTC as sortable_time writes it. Docker's own .Created is in the local
# time zone with an offset ("2026-12-03 15:12:11.4 +0530 IST"), which does not sort against UTC; an unexpected form
# stops the admission instead of leaving a lease out of the count.
lease_time() {
    local t
    t=$(docker network inspect -f '{{.Created.UTC.Format "2006-01-02T15:04:05.000000000"}}' "$1")
    [[ $t =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{9}$ ]] ||
        die "Unexpected creation time of network $1: '$t'."
    echo "$t"
}

# A Docker timestamp in a form that sorts as text: Go trims trailing zeros of the fraction (…50.4028Z, …50.40281658Z).
sortable_time() {
    local t=${1%Z} f=
    [[ $t == *.* ]] && f=${t#*.} t=${t%%.*}
    f=${f}000000000
    echo "$t.${f:0:9}"
}

# UTC time SECONDS ago, as sortable_time (GNU date, then BSD date).
time_ago() {
    local e=$(($(date +%s) - $1))
    sortable_time "$(date -u -d "@$e" +%Y-%m-%dT%H:%M:%S 2>/dev/null || date -u -r "$e" +%Y-%m-%dT%H:%M:%S)"
}

# Budgets (MiB) of the leases that count against a new lab, one "slot budget" line each; arguments: own SLOT, own
# lease time CREATED (sortable_time), DEFAULT budget, SINCE. Every other lab that runs counts. One that does not run
# counts when it was leased before CREATED and after SINCE: it waits or starts ahead of this one (the queue). A stopped
# lab or a lease that gave up waiting holds no memory and does not count. A lease without the label (made before
# admit existed) counts DEFAULT.
leases_counted() {
    local net slot created budget
    for net in $(docker network ls --format '{{.Name}}' | grep -E "^($LEGACY|qcm-lab-[0-9]+)$"); do
        slot=${net#qcm-lab-}; [[ $net == "$LEGACY" ]] && slot=0
        ((slot != $1)) || continue
        created=$(lease_time "$net")
        budget=$(docker network inspect -f '{{index .Labels "qcm.lab.mem_mib"}}' "$net")
        running "$slot" || { [[ $created < $2 && $created > $4 ]] || continue; }
        [[ $budget =~ ^[1-9][0-9]*$ ]] || budget=$3
        echo "$slot $budget"
    done
}

# Memory of the Docker host in MiB and where it comes from: MemTotal, or the memory.max of the host's root cgroup when
# that is lower (a VM whose limit is set by cgroup, such as an OrbStack machine limit; "max" means none). Read in a
# container that sees the host's cgroup namespace (same image as docker_gid).
mem_total() {
    local total limit
    total=$(($(docker info -f '{{.MemTotal}}') / 1048576))
    limit=$(docker run --rm --cgroupns host "$QCM_ALPINE_IMAGE" cat /sys/fs/cgroup/memory.max 2>/dev/null || true)
    if [[ $limit =~ ^[0-9]+$ ]] && ((limit / 1048576 < total)); then
        echo "$((limit / 1048576)) cgroup memory.max"
    else
        echo "$total MemTotal"
    fi
}

# Admission of a new lab on a shared Docker host: waits (up to QCM_LAB_ADMIT_WAIT seconds, default 1800) until the
# budgets of the other labs (leases_counted) plus its own (QCM_LAB_MEM_MIB) fit the host memory less
# QCM_LAB_MEM_RESERVE_MIB (default 8192 as LAB_MEM_RESERVE_MIB in Taskfile.yml: ~3.3 GB base plus a 5 GB floor;
# QCM_LAB_MEM_CAPACITY_MIB sets the capacity directly; host memory: mem_total), and the host has QCM_LAB_MEM_MIB
# available now (other workloads of the host). Leases are served in the order they were taken, so
# parallel lab:up calls queue instead of all starting and running out of memory together. Budgets are peaks: a lab
# grows to its peak only during the deployment, which is why free memory at the start says little.
# A lab of this checkout that already runs, and QCM_LAB_MEM_MIB=0, skip the check.
cmd_admit() {
    local slot budget=${QCM_LAB_MEM_MIB:-0} wait=${QCM_LAB_ADMIT_WAIT:-1800} reserve=${QCM_LAB_MEM_RESERVE_MIB:-8192}
    local default=${QCM_LAB_MEM_DEFAULT_MIB:-5120} cap mine earlier sum avail said='' total
    [[ $budget =~ ^[0-9]+$ && $wait =~ ^[0-9]+$ && $reserve =~ ^[0-9]+$ ]] ||
        die "QCM_LAB_MEM_MIB, QCM_LAB_ADMIT_WAIT and QCM_LAB_MEM_RESERVE_MIB must be numbers."
    ((budget > 0)) || return 0
    alpine_required
    slot=$(saved_slot)
    [[ -n $slot ]] || die "This checkout has no lab environment yet ($FILE): run task lab:up first."
    running "$slot" && return 0
    if [[ -n ${QCM_LAB_MEM_CAPACITY_MIB:-} ]]; then
        cap=$QCM_LAB_MEM_CAPACITY_MIB
    else
        total=$(mem_total)
        cap=$((${total%% *} - reserve))
        echo "Lab memory: host ${total%% *} MiB (${total#* }) less the reserve ${reserve} MiB = capacity ${cap} MiB." >&2
    fi
    mine=$(lease_time "$(network_of "$slot")")
    SECONDS=0
    while :; do
        earlier=$(leases_counted "$slot" "$mine" "$default" "$(time_ago $((wait + 600)))")
        sum=$(awk '{s += $2} END {print s + 0}' <<<"$earlier")
        avail=$(mem_available)
        if ((sum + budget <= cap && avail >= budget)); then
            echo "Lab memory: ${budget} MiB admitted (other labs ${sum} MiB of ${cap} MiB, ${avail} MiB available)." >&2
            return 0
        fi
        ((SECONDS < wait)) || die "No memory for this lab after ${wait} s: it needs ${budget} MiB; other labs" \
            "(slot budget: $(tr '\n' ' ' <<<"$earlier")) hold ${sum} MiB of ${cap} MiB, ${avail} MiB available." \
            "Release labs you do not need (task lab:list), or set LAB_MEM_MIB=0 to skip the check."
        [[ -n $said ]] || echo "Waiting for memory: this lab needs ${budget} MiB, other labs hold ${sum} MiB of" \
            "${cap} MiB, ${avail} MiB available (up to ${wait} s; task lab:list shows the labs)." >&2
        said=1
        sleep 30
    done
}

cmd_list() {
    local net slot owner running
    printf '%-5s %-18s %-8s %s\n' SLOT NETWORK RUNNING OWNER
    for net in $(docker network ls --format '{{.Name}}' | grep -E "^($LEGACY|qcm-lab-[0-9]+)$" | sort -V); do
        slot=${net#qcm-lab-} owner=$(label_of "$net" qcm.lab.owner)
        [[ $net == "$LEGACY" ]] && slot=0
        running=$(docker ps -q --filter "label=com.docker.compose.project=$(project_of "$slot")" | grep -c . || true)
        running=$((running + $(docker ps -q --filter "label=com.docker.compose.project=$(project_of "$slot")-azure" | grep -c . || true)))
        if [[ -z $owner ]]; then owner='(slot-0 lab, no owner label)'; elif [[ ! -d $owner ]]; then owner+=' (checkout removed)'; fi
        printf '%-5s %-18s %-8s %s\n' "$slot" "$net" "$running" "$owner"
    done
    echo "Image cache qcm-registry-cache (all slots): $(docker inspect -f '{{.State.Status}}' qcm-registry-cache 2>/dev/null || echo 'not created')"
}

# Stops every lab on this Docker host: the Compose services of all lab projects and the shared image cache, then the
# containers Floci started for them (k3s nodes, EC2 instances, port forwards, registries: label io.floci, or names
# floci-* of older Floci).
# Data, volumes and networks are kept; task lab:up starts a lab again, and prepare restarts its stopped nodes.
cmd_stop_all() {
    local p ids any=
    for p in $(docker ps --format '{{.Label "com.docker.compose.project"}}' | grep -E "$LAB_PROJECTS" | sort -u); do
        echo "Stopping lab $p"
        # shellcheck disable=SC2046
        docker stop -t 30 $(docker ps -q --filter "label=com.docker.compose.project=$p") >/dev/null; any=1
    done
    ids=$({ docker ps -q --filter label=io.floci; docker ps -q --filter 'name=^floci-'; } | sort -u)
    if [[ -n $ids ]]; then
        echo "Stopping $(grep -c . <<<"$ids") Floci containers (k3s nodes, EC2 instances, forwards, registries)"
        # shellcheck disable=SC2086
        docker stop -t 30 $ids >/dev/null; any=1
    fi
    [[ -n $any ]] || echo 'No running lab on this Docker host.'
}

# Fails unless lab.env names a slot this checkout holds (or whose network is gone): every task that acts on the lab of
# this checkout runs it first, so a stale lab.env never stops or removes the lab of another checkout.
cmd_check() {
    local slot; slot=$(saved_slot)
    [[ -n $slot ]] || die "This checkout has no lab environment yet ($FILE): run task lab:up first."
    ! docker network inspect "$(network_of "$slot")" >/dev/null 2>&1 || owns "$slot" ||
        die "Lab environment $slot ($(network_of "$slot")) belongs to $(label_of "$(network_of "$slot")" qcm.lab.owner) now," \
            "not to this checkout: remove $FILE and run task lab:up for a new one."
}

# Removes the lab of this checkout and gives the slot back: the Compose services (after the shared image cache is
# detached from their networks), what Floci started and outlived Compose (the ECR registry...), the network lease and
# lab.env. Only for a slot this checkout holds; a stale lab.env of a slot another checkout holds is just removed.
cmd_release() {
    local slot net n ids f nodes=; slot=$(saved_slot)
    [[ -n $slot ]] || { echo 'This checkout holds no lab environment.'; return; }
    net=$(network_of "$slot")
    docker network inspect "$net" >/dev/null 2>&1 && ! owns "$slot" && {
        rm -f "$FILE"; echo "Lab environment $slot belongs to another checkout now; only $FILE removed."; return; }
    for n in "$net" "$(project_of "$slot")-azure_default"; do
        docker network disconnect -f "$n" qcm-registry-cache >/dev/null 2>&1 || true
        docker network disconnect -f "$n" qcm-artifact-cache >/dev/null 2>&1 || true
    done
    for f in local/compose.yml local/compose.azure.yml; do
        docker compose --env-file "$FILE" -f "$f" down >/dev/null 2>&1 || true
    done
    for n in "$net" "$(project_of "$slot")-azure_default"; do
        docker network inspect "$n" >/dev/null 2>&1 || continue
        ids=$(docker ps -aq --filter "network=$n" --filter label=io.floci)
        [[ -n $ids ]] || continue
        # The volumes of slot 0 that carry no namespace: the k3s data of its nodes (floci-aws-eks-<cluster>) and the
        # ECR registry data (floci-aws-ecr-registry-data), by the exact names its own containers on this lab network
        # mount. Azure node volumes go with lab:node-volumes once their nodes are removed here.
        # shellcheck disable=SC2086
        nodes+=" $(docker inspect -f '{{range .Mounts}}{{.Name}} {{end}}' $ids | tr ' ' '\n' |
            grep -E '^floci-aws-(eks-|ecr-registry-data$)' || true)"
        # -v: a k3s node has anonymous volumes (VOLUME of its image) that nothing could attribute to a slot later.
        # shellcheck disable=SC2086
        docker rm -f -v $ids >/dev/null
    done
    # A volume that is still in use (another container mounts it) stays.
    for n in $nodes; do docker volume rm "$n" >/dev/null 2>&1 || true; done
    docker network rm "$(project_of "$slot")-azure_default" >/dev/null 2>&1 || true
    # The tools container of this checkout (task tools:up starts it again): it would outlive a removed checkout.
    ids=$(docker ps -aq --filter "label=com.docker.compose.project.working_dir=$ROOT" --filter label=com.docker.compose.service=tools)
    # shellcheck disable=SC2086
    [[ -z $ids ]] || docker rm -f $ids >/dev/null
    # What Floci made for this slot (namespace sN: containers, VPC networks floci-aws-sN-vpc-*, ECR registry data, EC2
    # volume store...): a later owner of the slot starts empty. Slot 0 has no namespace, so nothing tells its other
    # objects (VPC networks, EC2 volume store) from ones of an older lab; they stay. Its k3s data and registry data
    # volumes are removed above, by the names its containers mounted.
    if ((slot > 0)); then
        ids=$(docker ps -aq --filter "label=floci_namespace=s$slot")
        # shellcheck disable=SC2086
        [[ -z $ids ]] || docker rm -f -v $ids >/dev/null
        ids=$(docker network ls -q --filter "label=floci_namespace=s$slot")
        # shellcheck disable=SC2086
        [[ -z $ids ]] || docker network rm $ids >/dev/null
        # By label, and by the name prefix for the k3s data volumes floci-aws-sN-eks-<cluster>, which carry no label.
        ids=$({ docker volume ls -q --filter "label=floci_namespace=s$slot"; docker volume ls -q | grep -E "^floci-aws-s$slot-" || true; } | sort -u)
        # shellcheck disable=SC2086
        [[ -z $ids ]] || docker volume rm $ids >/dev/null
    fi
    if docker network inspect "$net" >/dev/null 2>&1 && owns "$slot"; then
        docker network rm "$net" >/dev/null ||
            die "Network $net is still in use (docker network inspect $net): remove its containers first."
    fi
    rm -f "$FILE"
    echo "Lab environment $slot released."
}

# Self-check of the lease times admit compares (task test): two networks created one after the other must sort in that
# order and after the UTC time a minute ago, as two labs started together are.
cmd_selftest() {
    local a=qcm-admit-selftest-a b=qcm-admit-selftest-b ta tb since
    trap 'docker network rm "$a" "$b" >/dev/null 2>&1 || true' RETURN
    since=$(time_ago 60)
    docker network create "$a" >/dev/null && docker network create "$b" >/dev/null
    ta=$(lease_time "$a") tb=$(lease_time "$b")
    [[ $since < $ta && $ta < $tb ]] ||
        die "Lease times do not sort: a minute ago $since, first $ta, second $tb."
    echo "Lease times sort: a minute ago $since < first $ta < second $tb."
}

case ${1:-} in
    acquire) cmd_acquire ;;
    admit) cmd_admit ;;
    check) cmd_check ;;
    show) [[ -s $FILE ]] || die 'This checkout has no lab environment yet: run task lab:up.'; grep -v '^#' "$FILE" ;;
    list) cmd_list ;;
    stop-all) cmd_stop_all ;;
    release) cmd_release ;;
    selftest) cmd_selftest ;;
    *) sed -n '2,19s/^# \{0,1\}//p' "$0" >&2; exit 2 ;;
esac
