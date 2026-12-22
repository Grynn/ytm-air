.PHONY: build install run release appcast publish version clean

# Ad-hoc signature by default. Put your own identity in local.mk (gitignored), e.g.
#   SIGN_ID = Apple Development: you@example.com (TEAMID)
SIGN_ID ?= -
-include local.mk

APP     := build/YTMAir.app
VERSION := $(shell /usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' App/Info.plist)
ZIP     := build/YTM-Air-$(VERSION).zip
MIN_OS  := 14.0
REPO    := https://github.com/Grynn/ytm-air

# Sparkle (automatic updates): pinned by version and checksum, unpacked into .sparkle/.
SPARKLE_VERSION := 2.10.1
SPARKLE_SHA256  := 4c2e48a3e50ebcc2c88a58a4c7264a1a99c3c31857ce754357afb9cdb323022a
SPARKLE         := .sparkle/$(SPARKLE_VERSION)
SPARKLE_FW      := $(SPARKLE)/Sparkle.xcframework/macos-arm64_x86_64
# The Keychain account holding the private update-signing key (SUPublicEDKey is its public half).
SPARKLE_ACCOUNT := com.grynn.ytm-air
SWIFTC          := swiftc -O App/main.swift App/Updater.swift -F $(SPARKLE_FW) -framework Sparkle \
                   -Xlinker -rpath -Xlinker @executable_path/../Frameworks

build: $(APP)/Contents/MacOS/YTMAir

$(SPARKLE)/.ready:
	mkdir -p "$(SPARKLE)"
	curl -fsSL -m 120 -o "$(SPARKLE)/sparkle.zip" https://github.com/sparkle-project/Sparkle/releases/download/$(SPARKLE_VERSION)/Sparkle-for-Swift-Package-Manager.zip
	echo "$(SPARKLE_SHA256)  $(SPARKLE)/sparkle.zip" | shasum -a 256 -c -
	ditto -x -k "$(SPARKLE)/sparkle.zip" "$(SPARKLE)"
	touch $@

# Universal binary: Apple silicon and Intel.
$(APP)/Contents/MacOS/YTMAir: $(SPARKLE)/.ready App/main.swift App/Updater.swift App/Info.plist App/AppIcon.icns $(wildcard App/js/*.js)
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	cp App/Info.plist "$(APP)/Contents/Info.plist"
	cp App/AppIcon.icns App/js/*.js "$(APP)/Contents/Resources/"
	$(SWIFTC) -target arm64-apple-macos$(MIN_OS) -o build/YTMAir-arm64
	$(SWIFTC) -target x86_64-apple-macos$(MIN_OS) -o build/YTMAir-x86_64
	lipo -create build/YTMAir-arm64 build/YTMAir-x86_64 -output "$@"
	@# Sparkle's XPC services are only for sandboxed apps. Sign the rest from the inside out.
	mkdir -p "$(APP)/Contents/Frameworks"
	rsync -a --exclude XPCServices "$(SPARKLE_FW)/Sparkle.framework" "$(APP)/Contents/Frameworks/"
	for p in /Versions/B/Autoupdate /Versions/B/Updater.app ""; do \
	  codesign --force -s "$(SIGN_ID)" --options runtime --timestamp=none "$(APP)/Contents/Frameworks/Sparkle.framework$$p" || exit 1; \
	done
	codesign --force -s "$(SIGN_ID)" "$(APP)"
	codesign --verify --deep --strict "$(APP)"

# Regenerate the icon from Assets/icon.svg (needs librsvg: brew install librsvg).
App/AppIcon.icns: Assets/icon.svg
	rm -rf build/AppIcon.iconset && mkdir -p build/AppIcon.iconset
	for n in 16 32 128 256 512; do \
	  rsvg-convert -w $$n Assets/icon.svg -o build/AppIcon.iconset/icon_$${n}x$${n}.png; \
	  rsvg-convert -w $$((n*2)) Assets/icon.svg -o build/AppIcon.iconset/icon_$${n}x$${n}@2x.png; \
	done
	iconutil -c icns build/AppIcon.iconset -o $@

install: build
	mkdir -p $(HOME)/Applications
	rsync -a --delete "$(APP)/" "$(HOME)/Applications/YTM Air.app/"

run: build
	open "$(APP)"

# Release zip, always ad-hoc signed (no personal identity in a public download).
release:
	rm -rf build
	$(MAKE) build SIGN_ID=-
	cd build && ditto -c -k --keepParent YTMAir.app "YTM-Air-$(VERSION).zip"
	@shasum -a 256 $(ZIP)

# The update feed: the current release only, signed with the key in the login Keychain.
appcast: release
	mkdir -p build/feed && cp "$(ZIP)" build/feed/
	test "$$($(SPARKLE)/bin/generate_keys --account $(SPARKLE_ACCOUNT) -p)" = "$$(/usr/libexec/PlistBuddy -c 'Print SUPublicEDKey' App/Info.plist)"
	$(SPARKLE)/bin/generate_appcast --account $(SPARKLE_ACCOUNT) --maximum-deltas 0 \
	  --download-url-prefix "$(REPO)/releases/download/v$(VERSION)/" --link "$(REPO)" build/feed
	$(SPARKLE)/bin/sign_update --account $(SPARKLE_ACCOUNT) --verify build/feed/appcast.xml

# Upload the zip and the feed to the GitHub release for the current tag. Installed copies find
# the feed through releases/latest, so this is what sends the update out.
publish: appcast
	gh release create "v$(VERSION)" "$(ZIP)" build/feed/appcast.xml --latest --title "YTM Air $(VERSION)" --generate-notes

# make version new=X.Y.Z: bump, commit, tag, push.
version:
	@test -n "$(new)" || { echo "usage: make version new=X.Y.Z"; exit 1; }
	/usr/libexec/PlistBuddy -c 'Set CFBundleShortVersionString $(new)' App/Info.plist
	/usr/libexec/PlistBuddy -c "Set CFBundleVersion $$(( $$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' App/Info.plist) + 1 ))" App/Info.plist
	git commit -am "YTM Air $(new)"
	git tag "v$(new)"
	git push origin HEAD "v$(new)"

clean:
	rm -rf build
