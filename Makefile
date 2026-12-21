# FadeTorch — smooth flashlight fade tweak (iOS 15–17.3.1), rootless + roothide.
export THEOS_PACKAGE_DIR = build
ARCHS = arm64 arm64e
TARGET := iphone:clang:16.5:15.0

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = FadeTorch
FadeTorch_FILES = FadeTorch.m FTConfig.m
FadeTorch_CFLAGS = -fobjc-arc -O2 -Wno-deprecated-declarations
FadeTorch_FRAMEWORKS = Foundation QuartzCore CallKit
FadeTorch_LDFLAGS = -Wl,-fixup_chains -Wl,-undefined,dynamic_lookup -lm

include $(THEOS_MAKE_PATH)/tweak.mk

BUNDLE_NAME = FadeTorchPrefs
FadeTorchPrefs_BUNDLE_EXTENSION = bundle
FadeTorchPrefs_FILES = FTPrefs.m FTConfig.m
FadeTorchPrefs_RESOURCE_DIRS = PrefsResources
FadeTorchPrefs_CFLAGS = -fobjc-arc -O2 -Wno-deprecated-declarations
FadeTorchPrefs_FRAMEWORKS = UIKit Foundation QuartzCore
FadeTorchPrefs_INSTALL_PATH = /Library/PreferenceBundles
FadeTorchPrefs_LDFLAGS = -Wl,-fixup_chains -Wl,-undefined,dynamic_lookup

include $(THEOS_MAKE_PATH)/bundle.mk
