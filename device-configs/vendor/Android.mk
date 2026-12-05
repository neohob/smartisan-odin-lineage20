LOCAL_PATH := $(call my-dir)

ifeq ($(TARGET_DEVICE),odin)
include $(CLEAR_VARS)
LOCAL_MODULE := OdinHomeWakeOverlay
LOCAL_MODULE_OWNER := smartisan
LOCAL_SRC_FILES := proprietary/vendor/overlay/OdinHomeWakeOverlay.apk
LOCAL_CERTIFICATE := PRESIGNED
LOCAL_MODULE_TAGS := optional
LOCAL_MODULE_CLASS := APPS
LOCAL_MODULE_SUFFIX := $(COMMON_ANDROID_PACKAGE_SUFFIX)
LOCAL_VENDOR_MODULE := true
LOCAL_MODULE_PATH := $(TARGET_OUT_VENDOR)/overlay
LOCAL_DEX_PREOPT := false
LOCAL_ENFORCE_USES_LIBRARIES := false
include $(BUILD_PREBUILT)
# Private GApps makefile. Missing from the public tree, so do not fail the build.
-include $(LOCAL_PATH)/gapps-prebuilt/Android.mk
endif
