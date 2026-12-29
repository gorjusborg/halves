APP       := Halves
EXE       := halves
# First "Apple Development" identity in the keychain; override with IDENTITY=...
IDENTITY  ?= $(shell security find-identity -v -p codesigning | awk -F'"' '/Apple Development/ { print $$2; exit }')
PREFIX    ?= $(HOME)/Applications
BUNDLE    := build/$(APP).app
INSTALLED := $(PREFIX)/$(APP).app

CFLAGS := -O2 -fobjc-arc -Wall -Wextra -mmacosx-version-min=13.0

.PHONY: all run install uninstall restart stop log clean

all: $(BUNDLE)

$(BUNDLE): halves.m Info.plist
	@test -n "$(IDENTITY)" || { echo "no code signing identity found; set IDENTITY=..."; exit 1; }
	rm -rf $@
	mkdir -p $@/Contents/MacOS
	cp Info.plist $@/Contents/Info.plist
	clang $(CFLAGS) -framework AppKit -framework Carbon -framework ServiceManagement \
	    -o $@/Contents/MacOS/$(EXE) halves.m
	codesign --force --sign "$(IDENTITY)" $@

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
