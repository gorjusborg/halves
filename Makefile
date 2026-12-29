APP       := Halves
EXE       := halves
# First "Apple Development" identity in the keychain; override with IDENTITY=...
IDENTITY  ?= $(shell security find-identity -v -p codesigning | awk -F'"' '/Apple Development/ { print $$2; exit }')
PREFIX    ?= $(HOME)/Applications
BUNDLE    := build/$(APP).app
INSTALLED := $(PREFIX)/$(APP).app

CFLAGS := -O2 -fobjc-arc -Wall -Wextra -mmacosx-version-min=13.0

# Code shared by the app and the tests.
LIB_SRCS := geometry.m hotkey.m
LIB_HDRS := geometry.h hotkey.h

TEST_SRCS   := $(wildcard tests/*.m)
TEST_BUNDLE := build/HalvesTests.xctest
TEST_EXE    := $(TEST_BUNDLE)/Contents/MacOS/HalvesTests
XCTEST_FW   := $(shell xcrun --sdk macosx --show-sdk-platform-path)/Developer/Library/Frameworks

.PHONY: all run test install uninstall restart stop log clean

all: $(BUNDLE)

$(BUNDLE): halves.m $(LIB_SRCS) $(LIB_HDRS) Info.plist
	@test -n "$(IDENTITY)" || { echo "no code signing identity found; set IDENTITY=..."; exit 1; }
	rm -rf $@
	mkdir -p $@/Contents/MacOS
	cp Info.plist $@/Contents/Info.plist
	clang $(CFLAGS) -framework AppKit -framework Carbon -framework ServiceManagement \
	    -o $@/Contents/MacOS/$(EXE) halves.m $(LIB_SRCS)
	codesign --force --sign "$(IDENTITY)" $@

# Unit tests (XCTest) for the code in LIB_SRCS. Needs Xcode, not just the Command Line Tools.
test: $(TEST_EXE)
	xcrun xctest $(TEST_BUNDLE)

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
