APP := build/Build/Products/Debug/ClaudeUsage.app

.PHONY: build install icon clean

build:
	xcodegen generate
	xcodebuild -project ClaudeUsage.xcodeproj -scheme ClaudeUsage -configuration Debug \
		-derivedDataPath build -allowProvisioningUpdates build | grep -E "error:|BUILD"

install: build
	-pkill -f "ClaudeUsage.app/Contents/MacOS"
	rm -rf /Applications/ClaudeUsage.app
	cp -R $(APP) /Applications/
	open /Applications/ClaudeUsage.app

icon:
	swift scripts/make_icon.swift

clean:
	rm -rf build ClaudeUsage.xcodeproj
