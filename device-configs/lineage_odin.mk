$(call inherit-product, $(SRC_TARGET_DIR)/product/core_64_bit.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/full_base_telephony.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/non_ab_device.mk)

# Inherit from odin device (mido-forked)
$(call inherit-product, device/smartisan/odin/device.mk)

# Inherit some common Lineage stuff.
$(call inherit-product, vendor/lineage/config/common_full_phone.mk)

PRODUCT_DEVICE := odin
PRODUCT_NAME := lineage_odin
PRODUCT_BRAND := SMARTISAN
PRODUCT_MODEL := OD105
PRODUCT_MANUFACTURER := smartisan

PRODUCT_GMS_CLIENTID_BASE := android-smartisan

PRODUCT_BUILD_PROP_OVERRIDES += \
    PRIVATE_BUILD_DESC="odin-user 9 PQ3A.190801.002 release-keys"

BUILD_FINGERPRINT := SMARTISAN/odin/odin:9/PQ3A.190801.002/release-keys

# Verified Boot v1 (required by Smartisan OD105 LK)
PRODUCT_SUPPORTS_BOOT_SIGNER := true
PRODUCT_VERITY_SIGNING_KEY := build/make/target/product/security/verity
