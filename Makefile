-include config.local.mk

APP_NAME := TeaGit
BUILD_DIR := build
APP_BUNDLE := $(BUILD_DIR)/$(APP_NAME).app
MACOS_DIR := $(APP_BUNDLE)/Contents/MacOS
SDKROOT ?= $(shell xcrun --sdk macosx --show-sdk-path)
ARCHS ?= arm64 x86_64
CMAKE ?= cmake
BUILD_JOBS ?= 6
OGDF_BUILD := $(BUILD_DIR)/ogdf
empty :=
space := $(empty) $(empty)
OGDF_ARCHS := $(subst $(space),;,$(strip $(ARCHS)))

PATH_MAP := -ffile-prefix-map=$(CURDIR)=.
CFLAGS := "$(PATH_MAP)" -fobjc-arc -Wall -Wextra -O2 -mmacosx-version-min=12.0 -isysroot $(SDKROOT) $(foreach arch,$(ARCHS),-arch $(arch))
LDFLAGS := -framework Cocoa -framework QuartzCore -framework UniformTypeIdentifiers
OGDF_INCLUDES := -isystem Vendor/ogdf/include -isystem $(OGDF_BUILD)/include/ogdf-release
OGDF_LIBRARIES := $(OGDF_BUILD)/libOGDF.a $(OGDF_BUILD)/libCOIN.a
APP_ICON := Resources/TeaGit.icns
LAYOUT_RESOURCES := $(sort $(wildcard Resources/*) $(APP_ICON))
APP_SOURCES := Sources/main.m Sources/TGGraphLayout.h Sources/TGGraphTools.inc Sources/TGRevisionBrowser.inc Sources/TGDiffPresentation.inc Sources/TGCommitLog.inc Sources/TGFileCompare.inc

.PHONY: all clean run self-test check icon public-check public-source doctor
all: $(MACOS_DIR)/$(APP_NAME)

icon: $(APP_ICON)

$(APP_ICON): Tools/GenerateAppIcon.m
	mkdir -p $(BUILD_DIR) Artwork
	clang -fobjc-arc -Wall -Wextra -O2 -isysroot $(SDKROOT) $< -o $(BUILD_DIR)/GenerateAppIcon -framework Cocoa
	$(BUILD_DIR)/GenerateAppIcon $(BUILD_DIR)/TeaGit.iconset Artwork/TeaGit.png
	iconutil --convert icns --output $@ $(BUILD_DIR)/TeaGit.iconset

$(OGDF_BUILD)/libOGDF.a:
	"$(CMAKE)" -S Vendor/ogdf -B $(OGDF_BUILD) -DCMAKE_BUILD_TYPE=Release '-DCMAKE_CXX_FLAGS="$(PATH_MAP)"' '-DCMAKE_C_FLAGS="$(PATH_MAP)"' '-DCMAKE_OSX_ARCHITECTURES=$(OGDF_ARCHS)' -DCMAKE_OSX_DEPLOYMENT_TARGET=12.0 -DOGDF_EXTRA_CXX_FLAGS= -DOGDF_EXTRA_CXX_FLAGS_RELEASE=
	"$(CMAKE)" --build $(OGDF_BUILD) --target OGDF --parallel $(BUILD_JOBS)

$(BUILD_DIR)/TGGraphLayout.o: Sources/TGGraphLayout.mm Sources/TGGraphLayout.h $(OGDF_BUILD)/libOGDF.a
	clang++ $(CFLAGS) -std=c++17 $(OGDF_INCLUDES) -c $< -o $@

$(BUILD_DIR)/main.o: $(APP_SOURCES)
	mkdir -p $(BUILD_DIR)
	clang $(CFLAGS) -c $< -o $@

$(MACOS_DIR)/$(APP_NAME): $(BUILD_DIR)/main.o $(BUILD_DIR)/TGGraphLayout.o Info.plist $(LAYOUT_RESOURCES)
	mkdir -p $(MACOS_DIR) $(APP_BUNDLE)/Contents/Resources
	clang++ $(CFLAGS) $(BUILD_DIR)/main.o $(BUILD_DIR)/TGGraphLayout.o $(OGDF_LIBRARIES) -o $@ $(LDFLAGS)
	cp Info.plist $(APP_BUNDLE)/Contents/Info.plist
	rm -f $(APP_BUNDLE)/Contents/Resources/graph-layout.js $(APP_BUNDLE)/Contents/Resources/dagre.min.js
	cp $(LAYOUT_RESOURCES) $(APP_BUNDLE)/Contents/Resources/
	codesign --force --deep --sign - $(APP_BUNDLE)

run: all
	open $(APP_BUNDLE)

self-test: all
	@if [ -z "$(REPO)" ]; then echo "Usage: make self-test REPO=/path/to/repository"; exit 2; fi
	$(MACOS_DIR)/$(APP_NAME) --self-test "$(REPO)"

$(BUILD_DIR)/GraphLayoutTests.o: Tests/GraphLayoutTests.m $(APP_SOURCES) Makefile
	mkdir -p $(BUILD_DIR)
	clang $(CFLAGS) -c $< -o $@

$(BUILD_DIR)/GraphLayoutTests: $(BUILD_DIR)/GraphLayoutTests.o $(BUILD_DIR)/TGGraphLayout.o
	clang++ $(CFLAGS) $^ $(OGDF_LIBRARIES) -o $@ $(LDFLAGS)

$(BUILD_DIR)/WindowLifecycleTests.o: Tests/WindowLifecycleTests.m $(APP_SOURCES) Makefile
	mkdir -p $(BUILD_DIR)
	clang $(CFLAGS) -c $< -o $@

$(BUILD_DIR)/WindowLifecycleTests: $(BUILD_DIR)/WindowLifecycleTests.o $(BUILD_DIR)/TGGraphLayout.o
	clang++ $(CFLAGS) $^ $(OGDF_LIBRARIES) -o $@ $(LDFLAGS)

$(BUILD_DIR)/CommitLogTests.o: Tests/CommitLogTests.m $(APP_SOURCES) Makefile
	mkdir -p $(BUILD_DIR)
	clang $(CFLAGS) -c $< -o $@

$(BUILD_DIR)/CommitLogTests: $(BUILD_DIR)/CommitLogTests.o $(BUILD_DIR)/TGGraphLayout.o
	clang++ $(CFLAGS) $^ $(OGDF_LIBRARIES) -o $@ $(LDFLAGS)

check: $(BUILD_DIR)/GraphLayoutTests $(BUILD_DIR)/WindowLifecycleTests $(BUILD_DIR)/CommitLogTests
	$(BUILD_DIR)/GraphLayoutTests
	$(BUILD_DIR)/WindowLifecycleTests
	$(BUILD_DIR)/CommitLogTests

clean:
	rm -rf $(APP_BUNDLE) $(BUILD_DIR)/main.o $(BUILD_DIR)/TGGraphLayout.o $(BUILD_DIR)/GraphLayoutTests.o $(BUILD_DIR)/GraphLayoutTests $(BUILD_DIR)/WindowLifecycleTests.o $(BUILD_DIR)/WindowLifecycleTests $(BUILD_DIR)/CommitLogTests.o $(BUILD_DIR)/CommitLogTests

public-check:
	python3 Tools/prepare_public.py --check

public-source:
	python3 Tools/prepare_public.py --output dist/TeaGit-public-source

doctor:
	bash Tools/doctor.sh "$(CMAKE)"

# Use an empty BUILD_DIR for release candidates; never reuse cached static libraries.
.PHONY: app-zip-check
app-zip-check: all
	codesign --verify --deep --strict $(APP_BUNDLE)
	@set -eu; temp=$$(mktemp -d "$(abspath $(BUILD_DIR))/package.XXXXXX"); \
	trap 'rm -f "$$temp/app.zip"; rmdir "$$temp"' EXIT; \
	(cd "$(BUILD_DIR)" && zip -q -X -r "$$temp/app.zip" TeaGit.app); \
	python3 Tools/check_app_zip.py "$$temp/app.zip"; \
	mv "$$temp/app.zip" "$(BUILD_DIR)/TeaGit-macOS.zip"
