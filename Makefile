PLUGIN := fylr-plugin-ubhd-3d-viewer
BUILD := build
PACKAGE := $(BUILD)/$(PLUGIN)
PACKAGE_WEB := $(PACKAGE)/webfrontend
PACKAGE_STAGE_ROOT := $(BUILD)/.package
PACKAGE_STAGE := $(PACKAGE_STAGE_ROOT)/$(PLUGIN)
WEB := src/webfrontend

VIEWER := lib/ubhd-3d-viewer
VIEWER_DIST := $(VIEWER)/dist
VIEWER_SRC_DIST := $(WEB)/viewer-dist

OPENLIME_SRC_DIST := $(WEB)/openlime-dist
OPENLIME_VENDOR := $(OPENLIME_SRC_DIST)/vendor

COFFEE := $(WEB)/UBHD3DViewerPlugin.coffee
COFFEE_JS := $(COFFEE).js
COFFEE_BIN := node_modules/.bin/coffee

HOST_CSS := $(WEB)/fylr-plugin-ubhd-3d-viewer.css

OPENLIME := node_modules/openlime/dist
JSZIP := node_modules/jszip/dist/jszip.min.js

.PHONY: all build build-prebuilt code viewer-dist openlime-dist stage zip zip-prebuilt package-zip clean clean-prebuilt

all: build

# code/viewer-dist/openlime-dist are the actual build steps; build only orchestrates them, then stages the result
build: clean viewer-dist
	$(MAKE) stage

# like build, but skips viewer-dist (reuses the committed $(VIEWER_SRC_DIST); used by release CI, no submodule checkout)
build-prebuilt: clean-prebuilt
	$(MAKE) stage

code: $(COFFEE_JS)

$(COFFEE_BIN): package.json package-lock.json
	npm ci

$(COFFEE_JS): $(COFFEE) $(COFFEE_BIN)
	$(COFFEE_BIN) -b -p --compile "$<" > "$@" || ( rm -f "$@" ; false )

# builds the glTF/Nexus (THREE.js) viewer bundle from the $(VIEWER) submodule
viewer-dist:
	@test -f $(COFFEE) || (echo "Missing $(COFFEE)."; exit 1)
	@test -f $(HOST_CSS) || (echo "Missing $(HOST_CSS)."; exit 1)
	@test -f $(VIEWER)/package.json || (echo "Missing or uninitialized submodule at $(VIEWER). Run 'git submodule update --init --recursive'."; exit 1)
	npm --prefix $(VIEWER) ci
	npm --prefix $(VIEWER) run build
	rm -rf $(VIEWER_SRC_DIST)
	mkdir -p $(VIEWER_SRC_DIST)
	cp $(VIEWER_DIST)/index.html $(VIEWER_SRC_DIST)/
	cp -r $(VIEWER_DIST)/assets $(VIEWER_SRC_DIST)/
	if [ -d $(VIEWER_DIST)/draco ]; then cp -r $(VIEWER_DIST)/draco $(VIEWER_SRC_DIST)/; fi
	sed -i 's|"/draco/"|new URL("../draco/", import.meta.url).href|g' $(VIEWER_SRC_DIST)/assets/index.js

# vendors the pre-built OpenLIME assets used by openlime-dist/index.html (no compile step, unlike viewer-dist)
openlime-dist: $(COFFEE_BIN)
	@test -f $(OPENLIME)/js/openlime.min.js || (echo "Missing openlime dist. Run 'npm ci' first."; exit 1)
	mkdir -p $(OPENLIME_VENDOR) $(OPENLIME_SRC_DIST)/skin
	cp $(OPENLIME)/js/openlime.min.js $(OPENLIME_VENDOR)/
	cp $(JSZIP) $(OPENLIME_VENDOR)/jszip.min.js
	cp $(OPENLIME)/css/skin.css $(OPENLIME_VENDOR)/
	cp $(OPENLIME)/css/light.css $(OPENLIME_VENDOR)/
	cp $(OPENLIME)/skin/skin.min.svg $(OPENLIME_SRC_DIST)/skin/skin.svg

# assembles $(PACKAGE) from whatever code/viewer-dist/openlime-dist already produced; also callable on its own
stage: code openlime-dist
	mkdir -p $(PACKAGE_WEB)
	@test ! -d l10n || cp -r l10n $(PACKAGE)/
	@test ! -d fas_config || cp -r fas_config $(PACKAGE)/
	cp -r $(VIEWER_SRC_DIST) $(PACKAGE_WEB)/viewer-dist
	cp -r $(OPENLIME_SRC_DIST) $(PACKAGE_WEB)/openlime-dist
	cp $(COFFEE_JS) $(PACKAGE_WEB)/$(PLUGIN).js
	cp $(HOST_CSS) $(PACKAGE_WEB)/$(PLUGIN).css

zip: build
	$(MAKE) package-zip

zip-prebuilt: build-prebuilt
	$(MAKE) package-zip

# zips whatever is currently staged in $(PACKAGE) - shared by zip and zip-prebuilt
package-zip:
	mkdir -p $(PACKAGE_STAGE)
	cp manifest.master.yml $(PACKAGE_STAGE)/manifest.yml
	cp -r $(PACKAGE)/* $(PACKAGE_STAGE)/
	cd $(PACKAGE_STAGE_ROOT) && zip -r ../$(PLUGIN).zip $(PLUGIN)
	rm -rf $(PACKAGE_STAGE_ROOT)

# also wipes the submodule-derived viewer-dist, forcing a full rebuild next time
clean:
	rm -rf $(BUILD)
	rm -rf $(VIEWER_SRC_DIST)
	rm -rf $(OPENLIME_VENDOR) $(OPENLIME_SRC_DIST)/skin

clean-prebuilt:
	rm -rf $(BUILD)
	rm -rf $(OPENLIME_VENDOR) $(OPENLIME_SRC_DIST)/skin
