#
# Fetch the lineage-24.0-6.6 dependencies of marble.
# Sourced by build/envsetup.sh. Existing directories are never touched.
#

marble_fetch_deps() {
    local top="${ANDROID_BUILD_TOP:-$(gettop 2>/dev/null)}"
    top="${top:-$PWD}"
    local me="${MARBLE_GIT_BASE:-https://github.com/dhanush281}"
    local los="https://github.com/LineageOS"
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

    while read -r dest url branch; do
        [ -e "$top/$dest" ] && continue
        echo "marble: cloning $dest ($branch)"
        git clone -b "$branch" "$url" "$top/$dest" || failed=1
    done <<LIST
device/xiaomi/sm8450-common $me/android_device_xiaomi_sm8450-common $br
vendor/xiaomi/marble $me/proprietary_vendor_xiaomi_marble $br
vendor/xiaomi/sm8450-common $me/proprietary_vendor_xiaomi_sm8450-common $br
$kernel/vendor/xiaomi/sm8450-kernel $me/android_kernel_xiaomi_sm8450-6.6 $br
$kernel/vendor/xiaomi/sm8450-build $me/android_kernel_xiaomi_sm8450-build-6.6 $br
$kernel/vendor/xiaomi/sm8450-devicetrees $me/android_kernel_xiaomi_sm8450-devicetrees-6.6 $br
$kernel/vendor/xiaomi/sm8450-modules $me/android_kernel_xiaomi_sm8450-modules-6.6 $br
hardware/xiaomi $los/android_hardware_xiaomi lineage-24.0
LIST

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
unset -f marble_fetch_deps
