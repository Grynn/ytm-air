.PHONY: build install run release publish version clean

# Ad-hoc signature by default. Put your own identity in local.mk (gitignored), e.g.
#   SIGN_ID = Apple Development: you@example.com (TEAMID)
SIGN_ID ?= -
-include local.mk

APP     := build/YTMAir.app
VERSION := $(shell /usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' App/Info.plist)
ZIP     := build/YTM-Air-$(VERSION).zip
MIN_OS  := 14.0

build: $(APP)/Contents/MacOS/YTMAir

# Universal binary: Apple silicon and Intel.
$(APP)/Contents/MacOS/YTMAir: App/main.swift App/Info.plist App/AppIcon.icns $(wildcard App/js/*.js)
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	cp App/Info.plist "$(APP)/Contents/Info.plist"
	cp App/AppIcon.icns App/js/*.js "$(APP)/Contents/Resources/"
	swiftc -O -target arm64-apple-macos$(MIN_OS) App/main.swift -o build/YTMAir-arm64
	swiftc -O -target x86_64-apple-macos$(MIN_OS) App/main.swift -o build/YTMAir-x86_64
	lipo -create build/YTMAir-arm64 build/YTMAir-x86_64 -output "$@"
	codesign --force -s "$(SIGN_ID)" "$(APP)"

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

run: install
	open "$(HOME)/Applications/YTM Air.app"

# Release zip, always ad-hoc signed (no personal identity in a public download).
release:
	rm -rf build
	$(MAKE) build SIGN_ID=-
	cd build && ditto -c -k --keepParent YTMAir.app "YTM-Air-$(VERSION).zip"
	@shasum -a 256 $(ZIP)

# Upload the zip to the GitHub release for the current tag.
publish: release
	gh release create "v$(VERSION)" "$(ZIP)" --title "YTM Air $(VERSION)" --generate-notes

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
