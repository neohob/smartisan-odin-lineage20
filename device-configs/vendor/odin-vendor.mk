# Copyright — vendor blobs from live MoKee 9 (OD105) + MoKee proprietary-files lists
PRODUCT_COPY_FILES += $(filter-out %.apk,$(call find-copy-subdir-files,*,vendor/smartisan/odin/proprietary/vendor,$(TARGET_COPY_OUT_VENDOR)))

# Some entries land under proprietary/etc or proprietary/lib — fold into vendor
PRODUCT_COPY_FILES += $(filter-out %.apk,$(call find-copy-subdir-files,*,vendor/smartisan/odin/proprietary/etc,$(TARGET_COPY_OUT_VENDOR)/etc))

PRODUCT_PACKAGES += \
    OdinHomeWakeOverlay
