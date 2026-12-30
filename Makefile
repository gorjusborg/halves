APP       := Halves
EXE       := halves
# First "Apple Development" identity in the keychain; override with IDENTITY=...
IDENTITY  ?= $(shell security find-identity -v -p codesigning | awk -F'"' '/Apple Development/ { print $$2; exit }')
PREFIX    ?= $(HOME)/Applications
BUNDLE    := build/$(APP).app
INSTALLED := $(PREFIX)/$(APP).app

# Local builds get their own bundle ID (com.example.halves.dev), so macOS keeps
# their Accessibility permission and login item apart from the released app's,
# which is signed with a different certificate. Releases clear the suffix.
BUNDLE_ID_SUFFIX ?= .dev
BUNDLE_ID := $(shell /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' Info.plist)$(BUNDLE_ID_SUFFIX)

# The version comes from git, not from any file. On a release tag vX.Y.Z it is
# X.Y.Z; past one it is X.Y.Z-N-g<commit>, with -dirty for uncommitted changes;
# with no tag yet, 0.0.0-g<commit>. Without git (e.g. a source archive), pass
# it: make VERSION=1.2.3
GIT_DESCRIBE := $(shell git describe --tags --match 'v[0-9]*' --dirty --always 2>/dev/null)
VERSION      ?= $(if $(filter v%,$(GIT_DESCRIBE)),$(patsubst v%,%,$(GIT_DESCRIBE)),0.0.0-g$(or $(GIT_DESCRIBE),unknown))
# CFBundleVersion must be numbers and dots, so it is the version up to the first
# "-": the last release, X.Y.Z (0.0.0 before the first).
BUNDLE_VERSION := $(firstword $(subst -, ,$(VERSION)))
# Changes whenever the version or bundle ID does, so the bundle is rebuilt after
# tagging or switching between local and release builds.
VERSION_STAMP := build/version

ARCHS  := -arch arm64 -arch x86_64
CFLAGS := -O2 -fobjc-arc -Wall -Wextra -mmacosx-version-min=13.0 $(ARCHS)

# Code shared by the app and the tests.
LIB_SRCS := geometry.m hotkey.m
LIB_HDRS := geometry.h hotkey.h

TEST_SRCS   := $(wildcard tests/*.m)
TEST_BUNDLE := build/HalvesTests.xctest
TEST_EXE    := $(TEST_BUNDLE)/Contents/MacOS/HalvesTests
XCTEST_FW   := $(shell xcrun --sdk macosx --show-sdk-platform-path)/Developer/Library/Frameworks

# Images rendered from halves.svg by tools/render.m, a build-time tool for this Mac only.
LOGO        := halves.svg
RENDER      := build/render
MENUBAR_PDF := build/menubar.pdf
APP_ICON    := build/AppIcon.icns

.PHONY: all run test install uninstall restart stop log clean version FORCE

all: $(BUNDLE)

$(BUNDLE): halves.m $(LIB_SRCS) $(LIB_HDRS) Info.plist $(MENUBAR_PDF) $(APP_ICON) $(VERSION_STAMP)
	@test -n "$(IDENTITY)" || { echo "no code signing identity found; set IDENTITY=..."; exit 1; }
	rm -rf $@
	mkdir -p $@/Contents/MacOS $@/Contents/Resources
	cp Info.plist $@/Contents/Info.plist
	plutil -replace CFBundleIdentifier -string "$(BUNDLE_ID)" $@/Contents/Info.plist
	plutil -replace CFBundleShortVersionString -string "$(VERSION)" $@/Contents/Info.plist
	plutil -replace CFBundleVersion -string "$(BUNDLE_VERSION)" $@/Contents/Info.plist
	cp $(MENUBAR_PDF) $(APP_ICON) $@/Contents/Resources/
	clang $(CFLAGS) -framework AppKit -framework Carbon -framework ServiceManagement \
	    -framework UniformTypeIdentifiers \
	    -o $@/Contents/MacOS/$(EXE) halves.m $(LIB_SRCS)
	codesign --force --sign "$(IDENTITY)" $@

$(VERSION_STAMP): FORCE
	@mkdir -p build
	@echo "$(VERSION) $(BUNDLE_ID)" | cmp -s - $@ || echo "$(VERSION) $(BUNDLE_ID)" > $@

version:
	@echo "$(VERSION) $(BUNDLE_ID)"

$(RENDER): tools/render.m
	@mkdir -p build
	clang -O2 -fobjc-arc -Wall -Wextra -framework AppKit -o $@ $<

$(MENUBAR_PDF): $(LOGO) $(RENDER)
	$(RENDER) menubar $(LOGO) $@

$(APP_ICON): $(LOGO) $(RENDER)
	$(RENDER) appicon $(LOGO) build/AppIcon.iconset
	iconutil -c icns build/AppIcon.iconset -o $@

# Unit tests (XCTest) for the code in LIB_SRCS. Needs Xcode, not just the Command Line Tools.
# Runs the tests natively, then the Intel slice under Rosetta (skipped if Rosetta is not installed).
test: $(TEST_EXE)
	xcrun xctest $(TEST_BUNDLE)
	@if arch -x86_64 /usr/bin/true 2>/dev/null; then \
	    echo "== x86_64 (Rosetta) =="; arch -x86_64 xcrun xctest $(TEST_BUNDLE); \
	else echo "Rosetta not installed; skipping x86_64 tests"; fi

# The target is the executable, not the bundle, so a failed compile is retried.
$(TEST_EXE): $(TEST_SRCS) $(LIB_SRCS) $(LIB_HDRS) tests/Info.plist
	rm -rf $(TEST_BUNDLE)
	mkdir -p $(dir $@)
	cp tests/Info.plist $(TEST_BUNDLE)/Contents/Info.plist
	clang $(CFLAGS) -bundle -I. -F"$(XCTEST_FW)" -Wl,-rpath,"$(XCTEST_FW)" \
	    -framework XCTest -framework Foundation -framework Carbon \
	    -o $@ $(TEST_SRCS) $(LIB_SRCS)

# Run in the foreground from the build directory. Exits at once if another copy is running.
run: $(BUNDLE)
	$(BUNDLE)/Contents/MacOS/$(EXE)

# Copy to ~/Applications and start it there. Turn on "Start at Login" from its menu.
install: $(BUNDLE) stop
	mkdir -p "$(PREFIX)"
	rm -rf "$(INSTALLED)"
	cp -R $(BUNDLE) "$(PREFIX)/"
	open "$(INSTALLED)"

restart: stop
	open "$(INSTALLED)"

# Quit any running copy and wait for it to exit (a new copy quits if an old one is running).
stop:
	-pkill -x $(EXE)
	@while pgrep -qx $(EXE); do sleep 0.1; done

# Turn off "Start at Login" in the menu first, or System Settings keeps a stale entry.
uninstall: stop
	rm -rf "$(INSTALLED)"

log:
	log stream --style compact --predicate 'process == "$(EXE)"'

clean:
	rm -rf build
