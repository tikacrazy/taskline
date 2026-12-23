APP_NAME     = Taskline
VERSION      = $(shell /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)
BUILD_DIR    = build
APP_BUNDLE   = $(BUILD_DIR)/$(APP_NAME).app
DIST_DIR     = dist
DIST_ZIP     = $(DIST_DIR)/$(APP_NAME)-$(VERSION).zip
INSTALL_PATH = /Applications/$(APP_NAME).app

.PHONY: all build run test stop install uninstall dist clean status version help

all: build

build:
	@./build.sh

test:
	@mkdir -p $(BUILD_DIR)
	@clang -fobjc-arc -O1 -Wall -mmacosx-version-min=12.0 -framework Cocoa -framework ApplicationServices \
		tests/switcher_test.m src/WindowRecency.m src/OffSpaceTracker.m src/SwitcherModel.m src/SwitcherConfig.m src/TasklinePrefs.m src/WindowModel.m -o $(BUILD_DIR)/switcher_test
	@$(BUILD_DIR)/switcher_test

run: build stop
	@open "$(APP_BUNDLE)"

stop:
	@-pkill -x $(APP_NAME) || true

install: build stop
	@rm -rf "$(INSTALL_PATH)"
	@cp -R "$(APP_BUNDLE)" "$(INSTALL_PATH)"
	@echo "✅ Installed to $(INSTALL_PATH)"
	@open "$(INSTALL_PATH)"

uninstall: stop
	@rm -rf "$(INSTALL_PATH)"
	@echo "✅ Removed $(INSTALL_PATH)"

dist: build
	@mkdir -p $(DIST_DIR)
	@rm -f "$(DIST_ZIP)"
	@ditto -c -k --keepParent "$(APP_BUNDLE)" "$(DIST_ZIP)"
	@shasum -a 256 "$(DIST_ZIP)"
	@echo "✅ Packaged $(DIST_ZIP)"

clean:
	@rm -rf $(BUILD_DIR) $(DIST_DIR)

status:
	@pgrep -x $(APP_NAME) >/dev/null && echo "$(APP_NAME) is running." || echo "$(APP_NAME) is not running."

version:
	@echo $(VERSION)

help:
	@echo "make           Build $(APP_NAME).app into $(BUILD_DIR)/"
	@echo "make run       Build and launch"
	@echo "make install   Build and install to /Applications"
	@echo "make uninstall Remove from /Applications"
	@echo "make dist      Build a release zip in $(DIST_DIR)/"
	@echo "make stop      Quit the running app"
	@echo "make clean     Remove build output"
	@echo "make version   Print the current version"
