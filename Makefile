APP_NAME := Guarana
BUILD_DIR := build
APP_DIR := $(BUILD_DIR)/$(APP_NAME).app
CONTENTS_DIR := $(APP_DIR)/Contents
MACOS_DIR := $(CONTENTS_DIR)/MacOS
RESOURCES_DIR := $(CONTENTS_DIR)/Resources
MODULE_CACHE_DIR := $(BUILD_DIR)/ModuleCache

MIN_MACOS := 13.0
ARCHS ?= arm64 x86_64
# "-" is an ad-hoc signature; pass a "Developer ID Application: ..." identity for distribution.
CODESIGN_IDENTITY ?= -
VERSION ?=

# "dev" outside a git checkout; "-dirty" when there are uncommitted or untracked changes.
GIT_COMMIT := $(shell git rev-parse --short HEAD 2>/dev/null || echo dev)$(shell git status --porcelain 2>/dev/null | grep -q . && echo -dirty)
BUILD_DATE = $(shell date -u +%Y-%m-%dT%H:%M:%SZ)
BUILD_ID := $(GIT_COMMIT) $(VERSION)

SOURCES := $(wildcard Sources/Guarana/*.swift)
SWIFTFLAGS := -O -wmo -swift-version 6
ARCH_BINARIES := $(foreach arch,$(ARCHS),$(BUILD_DIR)/$(arch)/$(APP_NAME))
BUILD_ID_FILE := $(BUILD_DIR)/build-id
ICON_GENERATOR := $(BUILD_DIR)/generate-icon
ZIP := $(BUILD_DIR)/$(APP_NAME).zip

.PHONY: all app sign dist icon test run clean FORCE

all: app

app: $(MACOS_DIR)/$(APP_NAME) $(CONTENTS_DIR)/Info.plist $(RESOURCES_DIR)/AppIcon.icns

$(BUILD_DIR)/%/$(APP_NAME): $(SOURCES)
	mkdir -p $(@D) $(MODULE_CACHE_DIR)
	swiftc $(SWIFTFLAGS) -target $*-apple-macos$(MIN_MACOS) -module-cache-path $(MODULE_CACHE_DIR) \
		-o $@ $^

$(MACOS_DIR)/$(APP_NAME): $(ARCH_BINARIES)
	mkdir -p $(@D)
	lipo -create -output $@ $^

# Rewritten only when the commit or version changes, so that the Info.plist is restamped
# after a commit even if no source file changed.
$(BUILD_ID_FILE): FORCE
	@mkdir -p $(@D)
	@echo '$(BUILD_ID)' | cmp -s - $@ || echo '$(BUILD_ID)' > $@

# Depends on the binary too, so the build date tracks each rebuild.
$(CONTENTS_DIR)/Info.plist: Info.plist $(MACOS_DIR)/$(APP_NAME) $(BUILD_ID_FILE)
	mkdir -p $(@D)
	cp $< $@
	/usr/libexec/PlistBuddy -c 'Add :GuaranaGitCommit string "$(GIT_COMMIT)"' \
		-c 'Add :GuaranaBuildDate string "$(BUILD_DATE)"' $@
ifneq ($(VERSION),)
	/usr/libexec/PlistBuddy -c 'Set :CFBundleShortVersionString "$(VERSION)"' $@
endif

$(RESOURCES_DIR)/AppIcon.icns: Resources/AppIcon.icns
	mkdir -p $(@D)
	cp $< $@

# Regenerate Resources/AppIcon.{icns,png}. The generator shares the glyph geometry with
# the menu bar icon.
icon:
	mkdir -p $(BUILD_DIR) $(MODULE_CACHE_DIR)
	swiftc -O -parse-as-library -module-cache-path $(MODULE_CACHE_DIR) -o $(ICON_GENERATOR) \
		Sources/Guarana/GuaranaGlyph.swift scripts/generate-icon.swift
	$(ICON_GENERATOR) Resources

sign: app
	codesign --force --options runtime --timestamp$(if $(filter -,$(CODESIGN_IDENTITY)),=none,) \
		--sign "$(CODESIGN_IDENTITY)" $(APP_DIR)
	codesign --verify --strict --verbose=2 $(APP_DIR)

dist: sign
	rm -f $(ZIP)
	ditto -c -k --norsrc --noextattr --keepParent $(APP_DIR) $(ZIP)

test:
	swift test

run: app
	open $(APP_DIR)

clean:
	rm -rf $(BUILD_DIR) .build
