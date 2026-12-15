#
# Build and package the UBHD 3D viewer plugin.
# `build` compiles the host plugin and viewer assets from the neighboring
# viewer submodule; `build-prebuilt` reuses the checked-in viewer bundle.
#

# Plugin package paths. ZIP assembly uses a separate staging directory so the
# generated manifest can be added without modifying the build package itself.
PLUGIN := fylr-plugin-ubhd-3d-viewer
BUILD := build
PACKAGE := $(BUILD)/$(PLUGIN)
PACKAGE_WEB := $(PACKAGE)/webfrontend
PACKAGE_STAGE_ROOT := $(BUILD)/.package
PACKAGE_STAGE := $(PACKAGE_STAGE_ROOT)/$(PLUGIN)
WEB := src/webfrontend

# The Three.js viewer is maintained as a submodule. Its generated bundle is
# copied into the plugin's webfrontend tree before packaging.
VIEWER := lib/ubhd-3d-viewer
VIEWER_DIST := $(VIEWER)/dist
VIEWER_SRC_DIST := $(WEB)/viewer-dist

# OpenLIME is vendored from npm for the RTI viewer page. Its page shell and
# skin are checked in; only the dependency-provided assets are refreshed here.
OPENLIME_SRC_DIST := $(WEB)/openlime-dist
OPENLIME_VENDOR := $(OPENLIME_SRC_DIST)/vendor

# The CoffeeScript source is compiled to the JavaScript entry point loaded by
# FYLR. npm dependencies are installed on demand by the rule below.
COFFEE := $(WEB)/UBHD3DViewerPlugin.coffee
COFFEE_JS := $(COFFEE).js
COFFEE_BIN := node_modules/.bin/coffee

HOST_CSS := $(WEB)/fylr-plugin-ubhd-3d-viewer.css

OPENLIME := node_modules/openlime/dist
JSZIP := node_modules/jszip/dist/jszip.min.js

# Declare targets that do not produce a file with the same name.
.PHONY: all build build-prebuilt code viewer-dist openlime-dist stage zip zip-prebuilt package-zip clean clean-prebuilt

all: build

# Build the viewer bundle from the submodule, then assemble the installable
# plugin package. `clean` removes generated viewer and package output first.
build: clean viewer-dist
	$(MAKE) stage

# Assemble the package without rebuilding the Three.js viewer. This uses the
# checked-in `$(VIEWER_SRC_DIST)` bundle, which is useful when the submodule is
# unavailable (for example, in release CI).
build-prebuilt: clean-prebuilt
	$(MAKE) stage

# Build the JavaScript entry point from CoffeeScript.
code: $(COFFEE_JS)

# Install build dependencies only when the CoffeeScript compiler is missing.
$(COFFEE_BIN): package.json package-lock.json
	npm ci

# Remove a partial output if compilation fails, so it cannot be mistaken for
# a valid up-to-date build on the next make invocation.
$(COFFEE_JS): $(COFFEE) $(COFFEE_BIN)
	$(COFFEE_BIN) -b -p --compile "$<" > "$@" || ( rm -f "$@" ; false )

# Build the glTF/Nexus Three.js viewer from the submodule and copy its runtime
# files into the plugin. Rewrite the Draco URL so it resolves relative to the
# packaged viewer instead of the site's root.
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

# Copy the OpenLIME and JSZip runtime files from npm into the checked-in RTI
# viewer shell. Unlike `viewer-dist`, this step does not compile an application.
openlime-dist: $(COFFEE_BIN)
	@test -f $(OPENLIME)/js/openlime.min.js || (echo "Missing openlime dist. Run 'npm ci' first."; exit 1)
	mkdir -p $(OPENLIME_VENDOR) $(OPENLIME_SRC_DIST)/skin
	cp $(OPENLIME)/js/openlime.min.js $(OPENLIME_VENDOR)/
	cp $(JSZIP) $(OPENLIME_VENDOR)/jszip.min.js
	cp $(OPENLIME)/css/skin.css $(OPENLIME_VENDOR)/
	cp $(OPENLIME)/css/light.css $(OPENLIME_VENDOR)/
	cp $(OPENLIME)/skin/skin.min.svg $(OPENLIME_SRC_DIST)/skin/skin.svg

# Assemble the package directory from the compiled entry point and the viewer
# assets already present in the source tree. This target can also be run
# directly when those assets have been prepared separately.
stage: code openlime-dist
	mkdir -p $(PACKAGE_WEB)
	@test ! -d l10n || cp -r l10n $(PACKAGE)/
	@test ! -d fas_config || cp -r fas_config $(PACKAGE)/
	cp -r $(VIEWER_SRC_DIST) $(PACKAGE_WEB)/viewer-dist
	cp -r $(OPENLIME_SRC_DIST) $(PACKAGE_WEB)/openlime-dist
	cp $(COFFEE_JS) $(PACKAGE_WEB)/$(PLUGIN).js
	cp $(HOST_CSS) $(PACKAGE_WEB)/$(PLUGIN).css

# Build first, then create the plugin ZIP from the staged package.
zip: build
	$(MAKE) package-zip

# Same ZIP output as `zip`, but use the checked-in Three.js bundle.
zip-prebuilt: build-prebuilt
	$(MAKE) package-zip

# Shared by both ZIP targets: add the release manifest in a temporary tree,
# archive the plugin directory, then remove only that temporary staging tree.
package-zip:
	mkdir -p $(PACKAGE_STAGE)
	cp manifest.master.yml $(PACKAGE_STAGE)/manifest.yml
	cp -r $(PACKAGE)/* $(PACKAGE_STAGE)/
	cd $(PACKAGE_STAGE_ROOT) && zip -r ../$(PLUGIN).zip $(PLUGIN)
	rm -rf $(PACKAGE_STAGE_ROOT)

# Remove package output and generated viewer assets. The next `build` will
# rebuild the Three.js bundle from the submodule.
clean:
	rm -rf $(BUILD)
	rm -rf $(VIEWER_SRC_DIST)
	rm -rf $(OPENLIME_VENDOR) $(OPENLIME_SRC_DIST)/skin

# Remove package and vendored OpenLIME output, but preserve the checked-in
# Three.js bundle required by `build-prebuilt`.
clean-prebuilt:
	rm -rf $(BUILD)
	rm -rf $(OPENLIME_VENDOR) $(OPENLIME_SRC_DIST)/skin
