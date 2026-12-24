PROJECT = PR List.xcodeproj
PRODUCT = PR List.app
INSTALL_DIR ?= /Applications

.PHONY: build test run install package lint signing-key release
build:
	xcodebuild -project "$(PROJECT)" -scheme "PR List" -configuration Release -derivedDataPath .build-xcode $(BUILD_SETTINGS) build
	mkdir -p dist
	ditto ".build-xcode/Build/Products/Release/$(PRODUCT)" "dist/$(PRODUCT)"
	codesign --verify --strict --deep --all-architectures "dist/$(PRODUCT)"

package: BUILD_SETTINGS = ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO
package: build
	lipo -archs "dist/$(PRODUCT)/Contents/MacOS/PR List" | grep -w arm64 | grep -w x86_64
	ditto -c -k --keepParent "dist/$(PRODUCT)" dist/PR-List-macOS.zip
	unzip -tq dist/PR-List-macOS.zip

test:
	swift test

lint:
	xcrun swift-format lint --strict --recursive Sources Tests Tools
	plutil -lint "$(PROJECT)/project.pbxproj"

.build-xcode/publisher: Tools/Publish.swift Sources/Core/*.swift
	mkdir -p .build-xcode
	xcrun swiftc -parse-as-library -swift-version 6 Sources/Core/*.swift Tools/Publish.swift -o $@

signing-key: .build-xcode/publisher
	.build-xcode/publisher init

release: package .build-xcode/publisher
	.build-xcode/publisher release

run: build
	open "dist/$(PRODUCT)"

install: package
	@if pgrep -x "PR List" >/dev/null; then echo "Quit PR List before installing."; exit 1; fi
	mkdir -p "$(INSTALL_DIR)"
	ditto "dist/$(PRODUCT)" "$(INSTALL_DIR)/$(PRODUCT)"
	codesign --verify --strict --deep --all-architectures "$(INSTALL_DIR)/$(PRODUCT)"
