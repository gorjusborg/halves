APP       := Halves
EXE       := halves
BUNDLE_ID := $(shell /usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' Info.plist)
# First "Apple Development" identity in the keychain; override with IDENTITY=...
IDENTITY  ?= $(shell security find-identity -v -p codesigning | awk -F'"' '/Apple Development/ { print $$2; exit }')
PREFIX    ?= $(HOME)/Applications
AGENT     := $(HOME)/Library/LaunchAgents/$(BUNDLE_ID).plist
DOMAIN     = gui/$(shell id -u)
BUNDLE    := build/$(APP).app

CFLAGS := -O2 -fobjc-arc -Wall -Wextra -mmacosx-version-min=13.0

.PHONY: all run install uninstall restart log clean

all: $(BUNDLE)

$(BUNDLE): halves.m Info.plist
	@test -n "$(IDENTITY)" || { echo "no code signing identity found; set IDENTITY=..."; exit 1; }
	rm -rf $@
	mkdir -p $@/Contents/MacOS
	cp Info.plist $@/Contents/Info.plist
	clang $(CFLAGS) -framework AppKit -framework Carbon -o $@/Contents/MacOS/$(EXE) halves.m
	codesign --force --sign "$(IDENTITY)" $@

# Run in the foreground from the build directory. Exits at once if another copy is running.
run: $(BUNDLE)
	$(BUNDLE)/Contents/MacOS/$(EXE)

install: $(BUNDLE)
	-launchctl bootout $(DOMAIN)/$(BUNDLE_ID) 2>/dev/null
	mkdir -p "$(PREFIX)" "$(dir $(AGENT))"
	rm -rf "$(PREFIX)/$(APP).app"
	cp -R $(BUNDLE) "$(PREFIX)/"
	sed -e 's|@LABEL@|$(BUNDLE_ID)|' \
	    -e 's|@PROGRAM@|$(PREFIX)/$(APP).app/Contents/MacOS/$(EXE)|' \
	    launchagent.plist.in > "$(AGENT)"
	launchctl bootstrap $(DOMAIN) "$(AGENT)"

restart:
	launchctl kickstart -k $(DOMAIN)/$(BUNDLE_ID)

uninstall:
	-launchctl bootout $(DOMAIN)/$(BUNDLE_ID)
	rm -f "$(AGENT)"
	rm -rf "$(PREFIX)/$(APP).app"

log:
	log stream --style compact --predicate 'process == "$(EXE)"'

clean:
	rm -rf build
