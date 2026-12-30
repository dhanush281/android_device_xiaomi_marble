#
# Fetch the lineage-24.0-6.6 dependencies of marble.
# Sourced by build/envsetup.sh. Checkouts from other remotes are moved to
# .marble-old/ and replaced with ours, unless they hold local changes or commits.
#

# marble_replace <source top> <path> <clone url> <branch>
marble_replace() {
    local top="$1" rel="$2" url="$3" branch="$4"
    local dir="$1/$2" name="${3##*/}" tmp="$1/.marble-old/new/$2" old

    if [ -e "$dir" ]; then
        # Already cloned from our account
        if git -C "$dir" remote -v 2>/dev/null | grep -qE "[:/]dhanush281/${name}(\.git)?[[:space:]]"; then
            [ "$(git -C "$dir" rev-parse --abbrev-ref HEAD)" = "$branch" ] ||
                echo "marble: warning: $rel is not on $branch"
            return 0
        fi
        if [ ! -e "$dir/.git" ] || [ -n "$(git -C "$dir" status --porcelain)" ] ||
                [ -n "$(git -C "$dir" rev-list -n 1 HEAD --branches --not --remotes)" ]; then
            echo "marble: keeping $rel, it has local changes or is not a git checkout"
            return 1
        fi
    fi

    # Clone first, so a failed clone leaves the old checkout in place
    echo "marble: cloning $name ($branch)"
    # .out-dir keeps the build system from scanning the moved checkouts
    mkdir -p "${tmp%/*}" "${dir%/*}" && : > "$top/.marble-old/.out-dir" || return 1
    git clone -b "$branch" "$url" "$tmp" || return 1
    if [ -e "$dir" ]; then
        old="$top/.marble-old/$(date +%Y%m%d-%H%M%S)/$rel"
        mkdir -p "${old%/*}" && mv "$dir" "$old" || return 1
    fi
    mv "$tmp" "$dir"
}

marble_fetch_deps() {
    local top="${ANDROID_BUILD_TOP:-$(gettop 2>/dev/null)}"
    top="${top:-$PWD}"
    local me="${MARBLE_GIT_BASE:-https://github.com/dhanush281}"
    local br="lineage-24.0-6.6"
    local kernel="kernel/platform/kernel-6.6"
    local snippet="manifests/snippets/kernel-6.6.xml"
    local dest url branch failed=0

    # Kernel platform (Kleaf, common kernel, prebuilts) from the LineageOS manifest
    if [ ! -d "$top/$kernel/common" ]; then
        if [ -f "$top/.repo/$snippet" ]; then
            echo "marble: syncing the 6.6 kernel platform"
            if ! grep -rqs "$snippet" "$top/.repo/local_manifests" "$top/.repo/manifests/default.xml"; then
                mkdir -p "$top/.repo/local_manifests"
                printf '<?xml version="1.0" encoding="UTF-8"?>\n<manifest>\n  <include name="%s" />\n</manifest>\n' \
                    "$snippet" > "$top/.repo/local_manifests/marble_kernel.xml"
            fi
            (cd "$top" && sed -n 's/.*<project path="\([^"]*\)".*/\1/p' ".repo/$snippet" |
                xargs repo sync -c --no-tags) || failed=1
        else
            echo "marble: .repo/$snippet not found, is this a lineage-24.0 source?"
            failed=1
        fi
    fi

    local caf="hardware/qcom-caf/sm8450-6.6"
    local cafbr="lineage-24.0-caf-sm8450-6.6"

    while read -r dest url branch; do
        marble_replace "$top" "$dest" "$url" "$branch" < /dev/null || failed=1
    done <<LIST
device/xiaomi/sm8450-common $me/android_device_xiaomi_sm8450-common $br
vendor/xiaomi/marble $me/proprietary_vendor_xiaomi_marble $br
vendor/xiaomi/sm8450-common $me/proprietary_vendor_xiaomi_sm8450-common $br
$kernel/vendor/xiaomi/sm8450-kernel $me/android_kernel_xiaomi_sm8450-6.6 $br
$kernel/vendor/xiaomi/sm8450-build $me/android_kernel_xiaomi_sm8450-build-6.6 $br
$kernel/vendor/xiaomi/sm8450-devicetrees $me/android_kernel_xiaomi_sm8450-devicetrees-6.6 $br
$kernel/vendor/xiaomi/sm8450-modules $me/android_kernel_xiaomi_sm8450-modules-6.6 $br
hardware/xiaomi $me/hardware_xiaomi $br
$caf/audio/agm $me/android_vendor_qcom_opensource_agm $br
$caf/audio/graphservices $me/android_vendor_qcom_opensource_audioreach-graphservices $br
$caf/audio/pal $me/android_vendor_qcom_opensource_arpal-lx $br
$caf/audio/primary-hal $me/android_hardware_qcom_audio $br
$caf/display/hal $me/android_hardware_qcom_display $br
$caf/display/core $me/android_vendor_qcom_opensource_display-core $cafbr
$caf/display/intf $me/android_vendor_qcom_opensource_display-intf $cafbr
$caf/data-ipa-cfg-mgr $me/android_vendor_qcom_opensource_data-ipa-cfg-mgr $cafbr
$caf/dataipa $me/android_vendor_qcom_opensource_dataipa $cafbr
LIST

    # Signing keys: only cloned when missing, existing keys are never replaced
    if [ ! -e "$top/vendor/lunaris-priv/keys" ]; then
        echo "marble: cloning vendor_lunaris-priv_keys"
        git clone https://github.com/Lunaris-AOSP/vendor_lunaris-priv_keys \
            "$top/vendor/lunaris-priv/keys" || failed=1
    fi

    # Firmware images are stored in Git LFS
    if [ -d "$top/vendor/xiaomi/marble/radio" ]; then
        if git lfs version >/dev/null 2>&1; then
            git -C "$top/vendor/xiaomi/marble" lfs pull || failed=1
        else
            echo "marble: install git-lfs, firmware images are missing"
            failed=1
        fi
    fi

    [ "$failed" = 0 ] || echo "marble: some dependencies failed, fix the errors above and source build/envsetup.sh again"
}

marble_fetch_deps
unset -f marble_fetch_deps marble_replace
