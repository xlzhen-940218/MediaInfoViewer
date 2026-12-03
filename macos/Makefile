# MediaInfoViewer - native macOS build
#
#   make                 Build build/MediaInfoViewer.app (native architecture)
#   make run             Run from the command line (scans the current folder)
#   make test            Unit tests + real-ffprobe CLI integration test
#   make universal       Build a universal (arm64 + x86_64) app bundle
#   make dmg             Package dist/MediaInfoViewer-<version>.dmg
#   make open            Open the built app
#   make clean
#
# The Windows and Linux ports are completely independent of this Makefile.

SHELL := /bin/bash

APP_NAME       := MediaInfoViewer
DISPLAY_NAME   := Media Info Viewer
VERSION        ?= 1.0.0
BUILD_DIR      := build
APP            := $(BUILD_DIR)/$(APP_NAME).app
CONTENTS       := $(APP)/Contents
MACOS_BIN_DIR  := $(CONTENTS)/MacOS
RESOURCES_DIR  := $(CONTENTS)/Resources
NATIVE_BIN     := .build/release/$(APP_NAME)
ICON           := AppIcon.icns
PLIST          := Info.plist
DMG            := ../dist/$(APP_NAME)-$(VERSION).dmg
STAGING_DIR    := $(BUILD_DIR)/dmg

SWIFT          ?= swift
CODESIGN       ?= codesign
SIGN_IDENTITY  ?= -
# Optional: bundle an ffprobe binary into Contents/Resources at build time.
#   make app BUNDLE_FFPROBE=/opt/homebrew/bin/ffprobe
BUNDLE_FFPROBE ?=

.PHONY: all app bundle release universal run open test dmg icon clean help

all: app

help:
	@echo "Targets:"
	@echo "  make             build build/$(APP_NAME).app (native)"
	@echo "  make universal   build a universal arm64 + x86_64 app"
	@echo "  make run         run the debug binary from this folder"
	@echo "  make test        run unit and integration tests"
	@echo "  make dmg         package ../dist/$(APP_NAME)-$(VERSION).dmg"
	@echo "  make open        open the built app"
	@echo "  make icon        regenerate AppIcon.icns from the shared SVG"
	@echo "  make clean       remove build products"

release:
	$(SWIFT) build -c release

app: release $(ICON) $(PLIST)
	@$(MAKE) --no-print-directory bundle BINARY="$(NATIVE_BIN)"

universal: $(ICON) $(PLIST)
	@$(SWIFT) build -c release --arch arm64 --arch x86_64
	@BIN_DIR="$$($(SWIFT) build -c release --arch arm64 --arch x86_64 --show-bin-path)"; \
	$(MAKE) --no-print-directory bundle BINARY="$$BIN_DIR/$(APP_NAME)"

bundle:
	@test -n "$(BINARY)" || { echo "error: BINARY is required" >&2; exit 2; }
	@test -x "$(BINARY)" || { echo "error: binary not found: $(BINARY)" >&2; exit 2; }
	@rm -rf "$(APP)"
	@mkdir -p "$(MACOS_BIN_DIR)" "$(RESOURCES_DIR)"
	@cp "$(BINARY)" "$(MACOS_BIN_DIR)/$(APP_NAME)"
	@chmod 755 "$(MACOS_BIN_DIR)/$(APP_NAME)"
	@cp "$(PLIST)" "$(CONTENTS)/Info.plist"
	@/usr/bin/plutil -replace CFBundleShortVersionString -string "$(VERSION)" "$(CONTENTS)/Info.plist"
	@cp "$(ICON)" "$(RESOURCES_DIR)/$(ICON)"
	@if [ -n "$(BUNDLE_FFPROBE)" ]; then \
		test -x "$(BUNDLE_FFPROBE)" || { echo "error: BUNDLE_FFPROBE is not executable" >&2; exit 2; }; \
		cp "$(BUNDLE_FFPROBE)" "$(RESOURCES_DIR)/ffprobe"; \
		chmod 755 "$(RESOURCES_DIR)/ffprobe"; \
		echo "Bundled ffprobe: $(BUNDLE_FFPROBE)"; \
	fi
	@if [ -f "$(RESOURCES_DIR)/ffprobe" ]; then \
		if [ "$(SIGN_IDENTITY)" = "-" ]; then \
			$(CODESIGN) --force --sign - --timestamp=none "$(RESOURCES_DIR)/ffprobe" >/dev/null 2>&1 || true; \
		else \
			$(CODESIGN) --force --options runtime --timestamp --sign "$(SIGN_IDENTITY)" "$(RESOURCES_DIR)/ffprobe"; \
		fi; \
	fi
	@if [ "$(SIGN_IDENTITY)" = "-" ]; then \
		$(CODESIGN) --force --sign - --timestamp=none "$(APP)" >/dev/null 2>&1 || \
		echo "warning: ad-hoc code signing failed (the app still runs locally)"; \
	else \
		$(CODESIGN) --force --options runtime --timestamp --sign "$(SIGN_IDENTITY)" "$(APP)"; \
	fi
	@echo "Built $(APP)"

run:
	@$(SWIFT) run $(APP_NAME) --gui "$(if $(DIR),$(DIR),.)"

open: app
	@open "$(APP)"

test: release
	@$(SWIFT) test
	@MIV_BINARY="$(NATIVE_BIN)" ./scripts/integration-test.sh

dmg: universal
	@test -d "$(APP)" || { echo "error: app bundle missing" >&2; exit 2; }
	@mkdir -p ../dist
	@rm -rf "$(STAGING_DIR)"
	@mkdir -p "$(STAGING_DIR)"
	@ditto "$(APP)" "$(STAGING_DIR)/$(APP_NAME).app"
	@ln -s /Applications "$(STAGING_DIR)/Applications"
	@rm -f "$(DMG)"
	@if /usr/sbin/diskutil image create from --help >/dev/null 2>&1; then \
		/usr/sbin/diskutil image create from \
			--format UDZO \
			--volumeName "$(DISPLAY_NAME) $(VERSION)" \
			"$(STAGING_DIR)" "$(DMG)"; \
	else \
		hdiutil create \
			-volname "$(DISPLAY_NAME) $(VERSION)" \
			-srcfolder "$(STAGING_DIR)" \
			-ov -format UDZO \
			"$(DMG)" >/dev/null; \
	fi
	@rm -rf "$(STAGING_DIR)"
	@echo "Built $(DMG)"

icon:
	@./scripts/make-icon.sh

$(ICON): ../MediaInfoViewer/MediaInfoViewer.svg scripts/make-icon.sh
	@./scripts/make-icon.sh

clean:
	@rm -rf .build build
	@echo "Cleaned .build and build/"
