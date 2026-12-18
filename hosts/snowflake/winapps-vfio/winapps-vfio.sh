set -euo pipefail
shopt -s nullglob

state=${RUNTIME_DIRECTORY:?}
pci=/sys/bus/pci/devices
compose=$vm_home/.config/winapps/compose.yaml
vm_uid=$(id -u "$vm_user")
vm_runtime=/run/user/$vm_uid

fail() {
    echo "$*" >&2
    exit 1
}

as_user() {
    env HOME="$vm_home" USER="$vm_user" LOGNAME="$vm_user" PATH="/run/wrappers/bin:$PATH" \
        XDG_RUNTIME_DIR="$vm_runtime" DBUS_SESSION_BUS_ADDRESS="unix:path=$vm_runtime/bus" \
        setpriv --reuid "$vm_uid" --regid "$(id -g "$vm_user")" --init-groups -- "$@"
}

driver() {
    local link
    link=$(readlink "$pci/$1/driver") || return 0
    printf '%s\n' "${link##*/}"
}

isolated_group() {
    local address=$1 member class members=("$pci/$1"/iommu_group/devices/*)
    ((${#members[@]})) || fail "No IOMMU group for $address."
    for member in "${members[@]}"; do
        case "${member##*/}" in
        "$gpu" | "$audio") ;;
        *)
            class=$(<"$member/class")
            case "$class" in
            0x0600* | 0x0604*) ;;
            *) fail "IOMMU group for $address also contains non-bridge device ${member##*/} (class $class)." ;;
            esac
            ;;
        esac
    done
    basename "$(readlink "$pci/$address/iommu_group")"
}

check_vm_stopped() {
    local running
    running=$(as_user podman ps --all --filter volume=winapps_data --filter status=running \
        --filter status=paused --format '{{.Names}}')
    [[ -z $running ]] || fail "Shut down the container using winapps_data before starting Windows: $running"
}

prepare() {
    local groups group node mountpoint
    [[ -S $vm_runtime/bus ]] || fail "Log in as $vm_user before starting Windows."
    as_user test -r "$compose" || fail "The WinApps Compose file is missing. Apply Home Manager first."
    as_user test -r "$vm_home/.config/winapps/windows.env" || fail "The WinApps environment file is missing."
    as_user test -w /dev/kvm || fail "The WinApps user needs access to /dev/kvm."
    as_user test -w /dev/net/tun || fail "The WinApps user needs access to /dev/net/tun."
    check_vm_stopped
    mountpoint=$(as_user podman volume inspect --format '{{.Mountpoint}}' winapps_data)
    as_user test -f "$mountpoint/windows.boot" || fail "Finish installing Windows in normal WinApps mode first."
    as_user podman image exists ghcr.io/dockur/windows:latest || fail "Load the WinApps image in normal mode first."
    # Rootless Podman maps QEMU's container UID 0 to the desktop user.
    install -d -m 0700 -o "$vm_user" "$state/looking-glass"

    [[ -r $pci/$gpu/device && $(<"$pci/$gpu/vendor") == 0x1002 && $(<"$pci/$gpu/device") == "$gpu_id" ]] ||
        fail "Expected Radeon 1002:${gpu_id#0x} at $gpu."
    [[ -r $pci/$audio/device && $(<"$pci/$audio/vendor") == 0x1002 && $(<"$pci/$audio/device") == "$audio_id" ]] ||
        fail "Expected Radeon audio 1002:${audio_id#0x} at $audio."
    [[ $gpu != "$host_gpu" && $(driver "$host_gpu") == amdgpu ]] ||
        fail "Linux needs the other Radeon at $host_gpu for Looking Glass."
    [[ $(driver "$gpu") == vfio-pci && $(driver "$audio") == vfio-pci ]] ||
        fail "Early binding failed. Both $gpu and $audio must already use vfio-pci."
    groups[0]=$(isolated_group "$gpu")
    groups[1]=$(isolated_group "$audio")
    [[ ${groups[0]} =~ ^[0-9]+$ && ${groups[1]} =~ ^[0-9]+$ ]] || fail "Invalid IOMMU groups."
    as_user test -w /dev/vfio/vfio || fail "The WinApps user needs access to /dev/vfio/vfio."

    # The nodes persist between launches. Save the original ACL even on a partial start.
    for group in "${groups[@]}"; do
        node=/dev/vfio/$group
        [[ -c $node ]] || fail "VFIO device $node is missing."
        [[ ! -e $state/acl-$group ]] || continue
        getfacl -cpn "$node" >"$state/acl.tmp"
        mv "$state/acl.tmp" "$state/acl-$group"
        setfacl -m "u:$vm_user:rw" "$node"
    done
    printf '%s\n' "${groups[@]}" >"$state/groups"
    echo "Using boot-reserved Radeon $gpu and HDMI audio $audio."
}

restore() {
    local saved failed=0
    for saved in "$state"/acl-*; do
        setfacl --set-file="$saved" "/dev/vfio/${saved##*-}" || failed=1
    done
    ((failed == 0)) || fail "Could not restore the original VFIO permissions."
}

case "$1" in
prepare) prepare ;;
start)
    check_vm_stopped
    mapfile -t groups <"$state/groups"
    export GPU_GROUP=${groups[0]} AUDIO_GROUP=${groups[1]}
    compose_override=$split_groups_override
    if [[ $GPU_GROUP == "$AUDIO_GROUP" ]]; then
        compose_override=$shared_group_override
    fi
    as_user podman-compose --in-pod=false -p winapps-vfio -f "$compose" -f "$compose_override" \
        run --rm --service-ports -T --name WinApps-VFIO windows
    ;;
stop) as_user podman stop --ignore --time 120 WinApps-VFIO ;;
restore) restore ;;
*) fail "Unknown WinApps VFIO action: $1" ;;
esac
