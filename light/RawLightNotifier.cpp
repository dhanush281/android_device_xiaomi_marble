/*
 * Copyright (C) 2024 The LineageOS Project
 *
 * SPDX-License-Identifier: Apache-2.0
 */

#define LOG_TAG "RawLightNotifier"

#include "RawLightNotifier.h"

#include <android-base/logging.h>
#include <android-base/unique_fd.h>
#include <cerrno>
#include <fcntl.h>
#include <poll.h>

#include "SensorNotifierUtils.h"
#include "SscCalApi.h"

static constexpr char kPanelPowerState[] =
        "/sys/devices/platform/soc/soc:qcom,dsi-display-primary/panel_power_state";
static constexpr int kPanelOn = 0;  // SDE_MODE_DPMS_ON

// sensor: xiaomi.sensor.ambientlight.raw
static const uint32_t kSensorTypeAmbientlightRaw = 33171111;

using android::hardware::Return;
using android::hardware::Void;
using android::hardware::sensors::V1_0::Event;

namespace {

class RawLightSensorCallback : public IEventQueueCallback {
  public:
    Return<void> onEvent(const Event& e) override {
        _oem_msg msg{};
        msg.notifyType = REPORT_VALUE;
        msg.value = e.u.vec4.y;
        msg.notifyTypeFloat = msg.notifyType;
        msg.unknown1 = 2;
        msg.unknown2 = 5;
        msg.sensorType = kSensorTypeAmbientlightRaw;

        SscCalApiWrapper::getInstance().processMsg(&msg);

        return Void();
    }
};

}  // namespace

RawLightNotifier::RawLightNotifier(sp<ISensorManager> manager) : SensorNotifier(manager) {
    if (initializeSensorQueue("xiaomi.sensor.ambientlight.factory", false,
                              new RawLightSensorCallback()) != Result::OK) {
        mQueue = nullptr;
    }
}

RawLightNotifier::~RawLightNotifier() {
    deactivate();
}

void RawLightNotifier::notify() {
    if (mQueue == nullptr) {
        LOG(ERROR) << "failed to initialize raw light sensor queue";
        return;
    }

    android::base::unique_fd fd(open(kPanelPowerState, O_RDONLY | O_CLOEXEC));
    if (fd.get() < 0) {
        PLOG(ERROR) << "failed to open " << kPanelPowerState;
        return;
    }

    auto setEnabled = [this](bool enable) {
        auto status = enable ? mQueue->enableSensor(mSensorHandle, 20000 /* sample period */, 0)
                             : mQueue->disableSensor(mSensorHandle);
        if (!status.isOk() || static_cast<Result>(status) != Result::OK) {
            LOG(ERROR) << "failed to " << (enable ? "enable" : "disable") << " raw light sensor";
            return false;
        }
        return true;
    };

    // Read the initial state before waiting for sysfs notifications.
    pollfd panel{fd.get(), POLLPRI, 0};
    bool enabled = false;
    bool refresh = true;
    while (mActive) {
        if (refresh) {
            int power;
            if (!readInt(fd.get(), &power)) {
                break;
            }

            const bool shouldEnable = power == kPanelOn;
            if (shouldEnable != enabled && setEnabled(shouldEnable)) {
                enabled = shouldEnable;
            }
            // Retry a failed queue operation on timeout, rechecking the panel first.
            refresh = shouldEnable != enabled;
        }

        // Bound the wait so deactivate() can join the worker even with the panel off.
        int rc = poll(&panel, 1, 500);
        if (rc < 0) {
            if (errno == EINTR) continue;
            PLOG(ERROR) << "failed to poll " << kPanelPowerState;
            break;
        }
        if (rc == 0) continue;
        if (panel.revents & (POLLHUP | POLLNVAL)) {
            LOG(ERROR) << "lost " << kPanelPowerState;
            break;
        }
        refresh = true;
    }

    // On normal shutdown the base class disables the sensor after joining us.
    if (mActive && enabled) {
        setEnabled(false);
    }
}
