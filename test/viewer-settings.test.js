const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const test = require('node:test')
const vm = require('node:vm')
const CoffeeScript = require('coffeescript')

function createViewer(settings, nativeAvailable = true) {
	class AssetDetail {
		destroy() { this.outerDiv = null }
	}
	class SplatViewer extends AssetDetail {
		getButtonLocaKey() { return 'splatviewer.button.title' }
		startAutomatically() { return false }
		start(asset) { this.startedAsset = asset; return this }
	}
	class Asset {
		constructor(variants) {
			this.value = variants[0]
			this.variants = variants
		}

		getSiblingsFromData() {
			return this.variants
		}
	}

	const context = {
		Asset,
		AssetDetail,
		SplatViewer: nativeAvailable ? SplatViewer : undefined,
		console,
		ez5: {
			session: { config: { base: { plugin: {
				'fylr-plugin-ubhd-3d-viewer': { config: { ubhd_3d_viewer: settings } }
			} } } },
			version: version => version === '6',
			session_ready(callback) { this.ready = callback },
			pluginManager: { getPlugin() { return { loadCss() {} } } }
		},
		AssetBrowser: { plugins: { registerPlugin() {} } },
		setTimeout,
		clearTimeout,
		window: {}
	}
	const source = fs.readFileSync(path.join(__dirname, '../src/webfrontend/UBHD3DViewerPlugin.coffee'), 'utf8')
	vm.runInNewContext(CoffeeScript.compile(source, { bare: true }), context)
	context.ez5.ready()
	return { viewer: new context.window.UBHD3DViewerPlugin(), native: new SplatViewer(), Asset, context }
}

function variant(filename, extension, derivedExtension = extension) {
	return {
		original_filename: filename,
		versions: {
			original: { extension, url: `/test/original.${extension}` },
			viewer: { extension: derivedExtension, url: `/test/viewer.${derivedExtension}` }
		}
	}
}

function settingsFor(formats, autoStart) {
	const settings = { auto_start: autoStart }
	for (const format of ['obj', 'glb', 'gltf', 'ply', 'nxs', 'nxz', 'rti']) {
		settings[`format_${format}`] = formats.includes(format)
	}
	return settings
}

test('default configuration preserves automatic start and original formats', () => {
	const { viewer, Asset } = createViewer()
	assert.equal(viewer.startAutomatically(), true)
	assert.equal(viewer.getButtonLocaKey(new Asset([variant('model.OBJ', 'obj', 'glb')])), 'ubhd.asset.detail.360degrees')
	assert.equal(viewer.getButtonLocaKey(new Asset([variant('model.glb', 'glb')])), 'ubhd.asset.detail.360degrees')
})

test('format selection follows the original rather than an OBJ-derived GLB', () => {
	const { viewer, Asset } = createViewer(settingsFor(['glb'], false))
	const obj = new Asset([variant('model.obj', 'obj', 'glb')])
	const glb = new Asset([variant('model.glb', 'glb')])
	assert.equal(viewer.startAutomatically(), false)
	assert.equal(viewer.getButtonLocaKey(obj), undefined)
	assert.equal(viewer.fallbackAssetInfo(obj), null)
	assert.equal(viewer.getButtonLocaKey(glb), 'ubhd.asset.detail.360degrees')
})

test('enabled variants are selected without falling back to disabled siblings', () => {
	const { viewer, Asset } = createViewer(settingsFor(['obj'], true))
	const asset = new Asset([variant('disabled.glb', 'glb'), variant('enabled.obj', 'obj', 'glb')])
	assert.equal(viewer.__easUrl(asset).url, '/test/viewer.glb')
	assert.equal(viewer.__easUrl(new Asset([variant('disabled.glb', 'glb')])).url, null)
})

test('viewer configuration remains available with a restricted format selection', () => {
	const { viewer, Asset } = createViewer(settingsFor(['obj'], true))
	const config = {
		original_filename: '3D_viewer.json',
		versions: { original: { original_filename: '3D_viewer.json', versions: { original: { url: '/test/3D_viewer.json' } } } }
	}
	const asset = new Asset([variant('enabled.obj', 'obj', 'glb'), config])
	assert.equal(viewer.__easUrl(asset).defaults, '/test/3D_viewer.json')
})

test('RTI ZIP is selected separately from other ZIPs', () => {
	const { viewer, Asset } = createViewer(settingsFor(['rti'], true))
	const rti = new Asset([variant('model.RTI.ZIP', 'zip')])
	const other = new Asset([variant('other.zip', 'zip', 'glb')])
	assert.equal(viewer.getButtonLocaKey(rti), 'ubhd.asset.detail.360degrees')
	assert.equal(viewer.getButtonLocaKey(other), undefined)
})

test('an empty selection disables the viewer and malformed settings fail closed', () => {
	const empty = createViewer(settingsFor([], false))
	assert.equal(empty.viewer.getButtonLocaKey(new empty.Asset([variant('model.glb', 'glb')])), undefined)
	const invalid = createViewer({ ...settingsFor([], false), format_glb: 'true', auto_start: 'true' })
	assert.equal(invalid.viewer.startAutomatically(), false)
	assert.equal(invalid.viewer.getButtonLocaKey(new invalid.Asset([variant('model.glb', 'glb')])), undefined)
})

test('global selection enables exactly one viewer and guards native starts', () => {
	const settings = { ...settingsFor(['glb'], true), use_ubhd: true }
	const { viewer, native, Asset } = createViewer(settings)
	const asset = new Asset([variant('model.glb', 'glb')])
	assert.equal(native.getButtonLocaKey(asset), undefined)
	assert.equal(native.startAutomatically(), false)
	native.start(asset)
	assert.equal(native.startedAsset, undefined)
	assert.ok(viewer.getButtonLocaKey(asset))

	settings.use_ubhd = false
	assert.equal(viewer.getButtonLocaKey(asset), undefined)
	assert.equal(viewer.fallbackAssetInfo(asset), null)
	assert.equal(viewer.startAutomatically(), false)
	assert.equal(native.getButtonLocaKey(asset), 'splatviewer.button.title')
	assert.equal(native.start(asset), native)
	assert.equal(native.startedAsset, asset)
})

test('unknown native API disables UBHD without touching the native implementation', () => {
	const { viewer, native, Asset } = createViewer({ use_ubhd: true }, false)
	assert.equal(viewer.getButtonLocaKey(new Asset([variant('model.glb', 'glb')])), undefined)
	assert.equal(viewer.startAutomatically(), false)
	assert.equal(native.getButtonLocaKey(), 'splatviewer.button.title')
})

test('model selection prefers derivatives but directly uses compressed originals', () => {
	const { viewer, Asset } = createViewer()
	const glb = variant('model.glb', 'glb')
	assert.equal(viewer.__easUrl(new Asset([glb])).url, '/test/viewer.glb')
	glb.technical_metadata = { UBHD_3D_GLB_COMPRESSED: { draco_compressed: 1 } }
	assert.equal(viewer.__easUrl(new Asset([glb])).url, '/test/original.glb')
	const nxs = variant('model.nxs', 'nxs', 'nxz')
	assert.equal(viewer.__easUrl(new Asset([nxs])).url, '/test/viewer.nxz')
	assert.equal(viewer.__easUrl(new Asset([variant('model.nxz', 'nxz')])).url, '/test/original.nxz')
	const ply = variant('model.ply', 'ply', 'nxz')
	assert.equal(viewer.__easUrl(new Asset([ply])).url, '/test/viewer.nxz')
})

test('failed and forbidden model versions cannot reappear through URL fallback', () => {
	const { viewer, Asset } = createViewer()
	const ply = variant('model.ply', 'ply', 'nxz')
	ply.versions.viewer.status = 'failed'
	const asset = new Asset([ply])
	assert.equal(viewer.getButtonLocaKey(asset), undefined)
	assert.equal(viewer.fallbackAssetInfo(asset), null)
	delete ply.versions.viewer.status
	ply.versions.viewer._not_allowed = true
	assert.equal(viewer.getButtonLocaKey(asset), undefined)
	assert.equal(viewer.fallbackAssetInfo(asset), null)
})

test('destroying the viewer unloads its iframe and invalidates pending mounts', () => {
	const { viewer } = createViewer()
	let removed = false
	const iframe = { src: '/viewer', remove() { removed = true } }
	viewer.viewerIframe = iframe
	viewer.outerDiv = {}
	viewer.destroy()
	assert.equal(iframe.src, 'about:blank')
	assert.equal(removed, true)
	assert.equal(viewer.viewerIframe, null)
	assert.equal(viewer.viewerGeneration, 1)
	assert.equal(viewer.outerDiv, null)
})

test('a completed probe cannot mount a viewer after it has been closed', async () => {
	const { viewer, context } = createViewer()
	context.CUI = { dom: { element() { return {} }, append() {} } }
	viewer.outerDiv = {}
	let finishProbe
	let mounts = 0
	viewer.__pickFirstAccessible = () => new Promise(resolve => { finishProbe = resolve })
	viewer.__mountViewer = () => { mounts++; return Promise.resolve() }
	const candidate = { type: 'gltf', url: '/model.glb' }
	viewer.__createMarkup(candidate)
	viewer.destroy()
	finishProbe(candidate)
	await new Promise(resolve => setImmediate(resolve))
	assert.equal(mounts, 0)
})

test('closing the viewer aborts pending URL probes without starting GET fallbacks', async () => {
	const { viewer, context } = createViewer()
	context.window.AbortController = AbortController
	let requests = 0
	context.window.fetch = context.fetch = (_url, options) => {
		requests++
		return new Promise((_resolve, reject) => {
			options.signal.addEventListener('abort', () => reject(new Error('aborted')))
		})
	}
	const probe = viewer.__probeUrlStatus('/model.glb')
	viewer.destroy()
	assert.equal(await probe, 408)
	assert.equal(requests, 1)
	assert.equal(viewer.probeControllers.size, 0)
})
