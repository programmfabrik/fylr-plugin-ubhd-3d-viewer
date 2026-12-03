PLUGIN_ID = 'fylr-plugin-ubhd-3d-viewer'
PLUGIN_SCRIPT_SRC = if typeof document isnt 'undefined' then document.currentScript?.src else null
DEFAULT_FORMATS = ['obj', 'glb', 'gltf', 'ply', 'nxs', 'nxz', 'rti']
NATIVE_VIEWER_ADAPTER_READY = false

viewerSettings = ->
	ez5?.session?.config?.base?.plugin?[PLUGIN_ID]?.config?.ubhd_3d_viewer

useUBHDViewer = ->
	selected = viewerSettings()?.use_ubhd
	return true unless selected?
	return selected if typeof selected is 'boolean'
	console.error('[UBHD3DViewerPlugin] Invalid global viewer selection.', selected)
	false

installNativeViewerSwitch = ->
	nativeViewer = if typeof SplatViewer isnt 'undefined' then SplatViewer else null
	supported = nativeViewer? and ez5.version?('6')
	supported = supported and ['getButtonLocaKey', 'startAutomatically', 'start', 'destroy'].every((name) -> typeof nativeViewer.prototype[name] is 'function')
	unless supported
		console.error('[UBHD3DViewerPlugin] Unsupported native viewer API. UBHD disabled to avoid conflicting viewers.')
		return false
	prototype = SplatViewer.prototype
	return true if prototype.__ubhdGlobalSwitchInstalled
	# fylr instantiates SplatViewer directly, outside the plugin registry.
	for name in ['getButtonLocaKey', 'startAutomatically', 'start']
		do (name) ->
			original = prototype[name]
			prototype[name] = (args...) ->
				if useUBHDViewer()
					console.warn('[UBHD3DViewerPlugin] Native viewer start blocked by global selection.') if name is 'start'
					return false if name is 'startAutomatically'
					return
				original.apply(this, args)
	prototype.__ubhdGlobalSwitchInstalled = true
	true

###
# UBHD3DViewerPlugin
#
# @param {Asset} asset - Das Asset, das im Viewer dargestellt werden soll.
# @param {Object} options - Zusätzliche Optionen für das Plugin.
# @param {string} options.target - Das DOM-Element oder jQuery-Objekt
#   in das der Viewer eingebettet werden soll.
# @param {boolean} options.startAutomatically - Wenn true, startet der Viewer automatisch.
###
class UBHD3DViewerPlugin extends AssetDetail
	# Erstellt eine neue Plugin-Instanz. Alle Argumente werden ungefiltert an die
	# Elternklasse AssetDetail weitergegeben; fylr befuellt sie beim Registrieren
	# des Plugins automatisch. viewerModulePromise wird beim ersten Aufruf von
	# importViewerModule() gesetzt und verhindert, dass das Modul mehrfach geladen wird.
	
	#
	#
	#
	constructor: (args...) ->
		super(args...)
		@viewerModulePromise = null
		@viewerGeneration = 0
		@viewerIframe = null
		@probeControllers = new Set()

	destroy: ->
		@viewerGeneration += 1
		controller.abort() for controller from @probeControllers
		@probeControllers.clear()
		if @viewerIframe?
			@viewerIframe.src = 'about:blank'
			@viewerIframe.remove()
			@viewerIframe = null
		super()

	# jQuery-Objekte und CUI-Wrapper verpacken DOM-Elemente in eigene Strukturen,
	# sodass der Rest des Plugins nicht direkt mit rohen DOM-Elementen arbeiten kann.
	# Diese Methode prueft daher, welcher Typ uebergeben wurde: jQuery-Objekte liefern
	# ihr erstes Element ueber [0], CUI-Wrapper ueber .get(0), alles andere wird
	# unveraendert zurueckgegeben. So arbeiten alle Aufrufer immer mit einem echten
	# DOM-Element, unabhaengig davon, was der Aufrufer urspruenglich uebergeben hat.
	normalizeElement: (target) ->
		return null unless target?
		return target[0] if target.jquery?
		return target.get(0) if typeof target.get is 'function'
		target

	# Ermittelt das aktuell geladene Plugin-Script aus dem Dokument.
	# Das dient als Fallback, wenn die Base-URL nicht ueber den Plugin-Manager verfuegbar ist.
	getPluginScript: ->
		return document.currentScript if document.currentScript?.src?

		Array.from(document.scripts).find (script) ->
			/(UBHD3DViewerPlugin(?:\.coffee)?|fylr-plugin-ubhd-3d-viewer)\.js(?:[?#].*)?$/.test(script.src or '')

	# Normalisiert eine moegliche Plugin-URL auf eine saubere Basis-URL mit abschliessendem Slash.
	# Fehlerhafte oder nicht aufloesbare Werte werden bewusst als null verworfen.
	normalizePluginBaseUrl: (value) ->
		return null unless value

		try
			url = new URL(value, window.location.href)
			return url.href if /\/$/.test(url.pathname)
			new URL('./', url.href).href
		catch err
			null

	# Bestimmt die Basis-URL des Plugins aus Manager, Script-Kontext oder DOM-Fallback.
	# Diese URL ist die Grundlage fuer alle spaeteren Viewer- und Asset-Pfade.
	getPluginBaseUrl: ->
		pluginBaseUrl = ez5?.pluginManager?.getPlugin?(PLUGIN_ID)?.getBaseURL?()
		normalized = @normalizePluginBaseUrl(pluginBaseUrl)
		if normalized?
			console.debug('[UBHD3DViewerPlugin] getPluginBaseUrl: resolved via pluginManager', normalized)
			return normalized

		normalized = @normalizePluginBaseUrl(PLUGIN_SCRIPT_SRC)
		if normalized?
			console.debug('[UBHD3DViewerPlugin] getPluginBaseUrl: resolved via currentScript', normalized)
			return normalized

		script = @getPluginScript()
		normalized = @normalizePluginBaseUrl(script?.src)
		if normalized?
			console.debug('[UBHD3DViewerPlugin] getPluginBaseUrl: resolved via DOM script fallback', normalized)
		else
			console.error('[UBHD3DViewerPlugin] getPluginBaseUrl: could not resolve a plugin base URL (pluginManager, currentScript and DOM fallback all failed).')
		normalized

	# Leitet aus der Plugin-Basis die URL zum eingebetteten Viewer-Paket ab.
	# Ohne gueltige Basis-URL kann der Viewer spaeter nicht in einem Iframe geladen werden.
	getViewerUrls: ->
		pluginBaseUrl = @getPluginBaseUrl()
		unless pluginBaseUrl?
			console.error('[UBHD3DViewerPlugin] getViewerUrls: no plugin base URL available, viewer cannot be mounted.')
			return null

		urls =
			pageUrl: new URL('viewer-dist/index.html', pluginBaseUrl).href
			rtiPageUrl: new URL('openlime-dist/index.html', pluginBaseUrl).href
		console.debug('[UBHD3DViewerPlugin] getViewerUrls:', urls)
		urls

	# Fuegt das Viewer-Stylesheet genau einmal in den Dokumentkopf ein.
	# Doppeltes Nachladen derselben CSS-Datei wird dadurch vermieden.
	ensureViewerStylesheet: (cssUrl) ->
		return unless cssUrl?

		existingLink = document.querySelector("link[data-ubhd-viewer-css='#{cssUrl}']")
		return if existingLink?

		link = document.createElement('link')
		link.rel = 'stylesheet'
		link.href = cssUrl
		link.dataset.ubhdViewerCss = cssUrl
		document.head.appendChild(link)

	# Laedt das Viewer-Modul dynamisch und cached den Promise fuer Wiederverwendung.
	# So teilen sich mehrere Aufrufe denselben Import statt neue Loads zu erzeugen.
	importViewerModule: (moduleUrl) ->
		unless @viewerModulePromise?
			@viewerModulePromise = Function('url', 'return import(url)')(moduleUrl)

		@viewerModulePromise

	# Prueft, ob eine Asset-URL mit den aktuellen Rechten grundsaetzlich erreichbar ist.
	# Die Funktion versucht bevorzugt HEAD und faellt bei Bedarf auf einen kleinen GET-Request zurueck.
	__probeUrlStatus: (url) ->
		new Promise (resolve) =>
			return resolve(null) unless url
			controller = if window.AbortController? then new window.AbortController() else null
			@probeControllers.add(controller) if controller?
			settled = false
			finish = (status) =>
				return if settled
				settled = true
				clearTimeout(timer)
				@probeControllers.delete(controller) if controller?
				resolve(status)
			timer = setTimeout((->
				controller?.abort()
				console.error('[UBHD3DViewerPlugin] Asset URL probe timed out.', url)
				finish(408)
			), 10000)

			logResult = (status) ->
				console.debug('[UBHD3DViewerPlugin] __probeUrlStatus:', status, url)
				finish(status)

			try
				if window.fetch?
					headOpts = { method: 'HEAD', cache: 'no-store', credentials: 'include' }
					getOpts = { method: 'GET', cache: 'no-store', credentials: 'include', headers: { 'Range': 'bytes=0-0' } }
					headOpts.signal = getOpts.signal = controller.signal if controller?
					fetch(url, headOpts).then((res) ->
						status = res.status
						if status == 405 or status == 501
							fetch(url, getOpts).then((r2) -> logResult(r2.status)).catch((err) ->
								console.warn('[UBHD3DViewerPlugin] __probeUrlStatus: GET fallback failed for', url, err)
								finish(null)
							)
						else
							logResult(status)
					).catch((err) ->
						return finish(408) if controller?.signal.aborted
						console.warn('[UBHD3DViewerPlugin] __probeUrlStatus: HEAD failed for', url, err)
						fetch(url, getOpts).then((r2) -> logResult(r2.status)).catch((err2) ->
							console.warn('[UBHD3DViewerPlugin] __probeUrlStatus: GET fallback also failed for', url, err2)
							finish(null)
						)
					)
					return

				if window.$?.ajax?
					$.ajax({ url: url, type: 'HEAD', cache: false, xhrFields: { withCredentials: true } }).done((_) ->
						logResult(200)
					).fail((xhr, _status, _err) ->
						logResult(xhr?.status ? null)
					)
					return
			catch err
				console.warn('[UBHD3DViewerPlugin] __probeUrlStatus: unexpected error probing', url, err)

			finish(null)

	# Waehlt aus mehreren moeglichen Assets den ersten vernuenftig erreichbaren Kandidaten aus.
	# Unsichere Ergebnisse werden gesammelt und erst verwendet, wenn kein klarer Treffer existiert.
	__pickFirstAccessible: (assetInfos) ->
		new Promise (resolve) =>
			candidates = (assetInfos or []).filter((assetInfo) -> assetInfo?.url)
			unless candidates.length
				console.error('[UBHD3DViewerPlugin] __pickFirstAccessible: no candidates with a URL were provided.', assetInfos)
				return resolve(null)
			console.debug('[UBHD3DViewerPlugin] __pickFirstAccessible: probing', candidates.length, 'candidate(s)', candidates.map((c) -> c.url))

			unknown = []
			idx = 0
			generation = @viewerGeneration

			checkNext = =>
				return resolve(null) unless generation is @viewerGeneration
				if idx >= candidates.length
					chosen = unknown[0] ? null
					if chosen
						console.debug('[UBHD3DViewerPlugin] __pickFirstAccessible: falling back to unverified candidate', chosen.url)
					else
						console.error('[UBHD3DViewerPlugin] __pickFirstAccessible: none of the', candidates.length, 'candidate(s) were accessible.')
					return resolve(chosen)

				candidate = candidates[idx]
				idx += 1

				# Probe ueberspringen fuer Assets, bei denen der Server keine HEAD/GET-Probe
				# auf die Asset-URL erlaubt (z.B. ZIP-Inhalte in FYLR).
				if candidate.skipProbe
					console.debug('[UBHD3DViewerPlugin] __pickFirstAccessible: skipping probe for', candidate.url)
					return resolve(candidate)

				@__probeUrlStatus(candidate.url).then((status) =>
					if typeof status == 'number' and status >= 200 and status < 400
						resolve(candidate)
					else if status in [403, 404, 0]
						checkNext()
					else if status?
						checkNext()
					else
						unknown.push(candidate)
						checkNext()
				).catch((err) =>
					console.warn('[UBHD3DViewerPlugin] __pickFirstAccessible: probe rejected for', candidate.url, err)
					unknown.push(candidate)
					checkNext()
				)

			checkNext()

	# Liefert fuer eine FYLR-Version die am besten passende Download-URL.
	# Dabei wird zuerst die direkte URL und dann das Original der Version verwendet.
	__bestVersionUrl: (version) ->
		return null unless version?
		return version.url if version.url?
		return version.versions?.original?.url if version.versions?.original?.url?
		null

	viewerSettings: ->
		viewerSettings()

	enabledFormats: ->
		settings = @viewerSettings()
		formats = []
		for format in DEFAULT_FORMATS
			enabled = settings?["format_#{format}"]
			if not enabled? or enabled is true
				formats.push(format)
			else if enabled isnt false
				console.error("[UBHD3DViewerPlugin] Invalid viewer setting for #{format}.", enabled)
		formats

	originalFormat: (variant) ->
		filename = variant?.original_filename
		if typeof filename is 'string' and /\.rti\.zip$/i.test(filename)
			return 'rti'

		extension = if typeof filename is 'string' then @getExtension(filename) else null
		extension ?= variant?.versions?.original?.extension?.toLowerCase()
		extension ?= variant?.extension?.toLowerCase()
		return 'rti' if extension in ['rti', 'ptm']
		return extension if extension in DEFAULT_FORMATS

		if extension is 'zip'
			versions = Object.values(variant?.versions or {})
			return 'rti' if versions.some((version) -> version?.name is 'viewer_rti' and version?.class_extension is 'archive.unpack.zip')
			return 'gltf' if versions.some((version) -> version?.name is 'gltf' and version?.class_extension is 'archive.unpack.zip')
		null

	isVariantEnabled: (variant) ->
		return false unless NATIVE_VIEWER_ADAPTER_READY and useUBHDViewer()
		formats = @enabledFormats()
		format = @originalFormat(variant)
		return format in formats if format?
		return true if DEFAULT_FORMATS.every((item) -> item in formats)
		console.warn('[UBHD3DViewerPlugin] Cannot determine original format; viewer disabled for this asset.')
		false

	modelTypeForExtension: (extension) ->
		switch extension?.toLowerCase()
			when 'glb', 'gltf' then 'gltf'
			when 'nxs', 'nxz' then 'nexus'
			when 'ptm', 'rti' then 'rti'
			else null

	modelPriorityForExtension: (extension) ->
		switch extension?.toLowerCase()
			when 'nxs' then 6
			when 'glb' then 5
			when 'nxz', 'gltf' then 4
			when 'ptm' then 3
			when 'rti' then 2
			else null

	# Wandelt externe API-URLs moeglichst in same-origin Pfade fuer den Browser um.
	# Das reduziert Probleme mit CORS und sorgt fuer konsistente Request-URLs im Frontend.
	__sameOriginUrl: (rawUrl) ->
		return rawUrl unless rawUrl

		try
			u = new URL(rawUrl, window.location.href)
			if u.origin isnt window.location.origin
				return u.pathname + u.search + u.hash
			return u.href
		catch err
			rawUrl

	# Ergaenzt API-URLs um den aktuellen FYLR-Access-Token, falls noch keiner gesetzt ist.
	# Dadurch koennen geschuetzte Assets auch im eingebetteten Viewer geladen werden.
	__withAccessToken: (rawUrl) ->
		return rawUrl unless rawUrl

		token = ez5?.session?.token
		return rawUrl unless token

		try
			u = new URL(rawUrl, window.location.href)
			isApiUrl = u.origin == window.location.origin and u.pathname.indexOf('/api/') == 0
			return rawUrl unless isApiUrl
			unless u.searchParams.get('access_token')
				u.searchParams.set('access_token', token)
			return u.pathname + u.search + u.hash
		catch err
			separator = if rawUrl.indexOf('?') == -1 then '?' else '&'
			rawUrl + separator + 'access_token=' + encodeURIComponent(token)

	# Trennt einen zuvor via __withAccessToken angehaengten access_token wieder von der URL ab.
	# Damit landet der Token nicht doppelt verschachtelt in einer fremden Query-String, wenn die
	# URL selbst als Wert eines anderen Query-Parameters (z.B. "asset") uebergeben wird - manche
	# Reverse-Proxys/WAFs lehnen solche "?...?..."-Muster mit HTTP 400 ab.
	__extractAccessToken: (rawUrl) ->
		return null unless rawUrl

		try
			u = new URL(rawUrl, window.location.href)
			token = u.searchParams.get('access_token')
			return null unless token
			u.searchParams.delete('access_token')
			token: token, url: u.pathname + u.search + u.hash
		catch err
			null

	# Uebersetzt eine einzelne FYLR-Version in das interne AssetInfo-Format des Plugins.
	# Erkannt werden hier die relevanten GLB- und glTF-Varianten inklusive Priorisierung.
	__processVersion: (version, variantFilename = '', versionName = '') ->
		assetInfo =
			type: null
			url: null
			extension: null
			prio: null
			defaults: ''

		return false unless version?
		return false if version._not_allowed or version.status in ['failed', 'error', 'deleted']

		if version.name == 'gltf' and version.class_extension == 'archive.unpack.zip'
			assetInfo.type = 'gltf'
			assetInfo.prio = 5
			assetInfo.url = version.versions?.directory?.url + '/model.gltf'
			assetInfo.extension = version.versions?.original?.extension
			return assetInfo if assetInfo.url?

		if version.name == 'viewer_rti' and version.class_extension == 'archive.unpack.zip'
			assetInfo.type = 'rti'
			assetInfo.prio = 3
			assetInfo.url = version.versions?.directory?.url + '/info.json'
			assetInfo.extension = version.versions?.original?.extension
			return assetInfo if assetInfo.url?

		# Direkte RTI-ZIP-Erkennung: FYLR liefert ZIP-Originale unter .../original.zip
		# Nur Dateien mit der Endung .rti.zip werden als RTI behandelt.
		# GLTF-ZIPs sind bereits weiter oben abgefangen und erreichen diese Stelle nicht.
		zipUrl = @__bestVersionUrl(version)
		if zipUrl and /\/original\.zip(?:[?#]|$)/.test(zipUrl) and /\.rti\.zip$/i.test(variantFilename)
			assetInfo.type = 'rti'
			assetInfo.prio = 3
			assetInfo.url = zipUrl
			assetInfo.extension = 'zip'
			assetInfo.skipProbe = true
			assetInfo.zipFilename = variantFilename if variantFilename
			return assetInfo

		extension = version.extension?.toLowerCase()
		type = @modelTypeForExtension(extension)
		prio = @modelPriorityForExtension(extension)

		return false unless type? and prio?

		assetInfo.type = type
		assetInfo.url = @__bestVersionUrl(version)
		assetInfo.extension = extension
		assetInfo.prio = prio
		assetInfo.prio += 100 if versionName in ['viewer', 'viewer_nexus']
		assetInfo.prio += 200 if versionName is 'original' and extension is 'nxz'
		assetInfo.url = null if version.status? and version.status isnt 'done'

		assetInfo

	# Durchsucht Asset-Varianten aus EAS-Daten nach einem darstellbaren 3D-Modell.
	# Neben dem Haupttreffer werden Defaults und alternative Kandidaten fuer spaetere Fallbacks gesammelt.
	__easUrl: (asset) ->
		assetInfo =
			type: null
			url: null
			extension: null
			defaults: ''
			alternatives: []

		return assetInfo unless asset

		variants = if asset instanceof Asset then asset.getSiblingsFromData() else Object.values(asset)
		return assetInfo unless variants

		candidates = []
		defaults = null
		hasTypeWithoutUrl = false

		for variant in variants
			variantFilename = variant.original_filename or ''
			enabled = null
			for versionName, version of variant.versions or {}
				if version.original_filename == '3D_viewer.json'
					defaults = version.versions?.original?.url
				else if (enabled ?= @isVariantEnabled(variant))
					processed = @__processVersion(version, variantFilename, versionName)
					if processed and versionName is 'original' and processed.extension is 'glb'
						if variant.technical_metadata?.UBHD_3D_GLB_COMPRESSED?.draco_compressed is 1
							processed.prio += 200
					if processed and processed.type and not processed.url
						hasTypeWithoutUrl = true
					candidates.push(processed) if processed and processed.url

		if candidates.length > 0
			sorted = candidates.sort(sortVariants)
			assetInfo = sorted[0]
			assetInfo.defaults = defaults if defaults
			assetInfo.alternatives = sorted.slice(1)
			for alternative in assetInfo.alternatives
				alternative.defaults = defaults if defaults
			console.debug('[UBHD3DViewerPlugin] __easUrl: found', candidates.length, 'candidate(s), chose type=', assetInfo.type, 'url=', assetInfo.url)
			return assetInfo

		if hasTypeWithoutUrl
			assetInfo.type = 'pending'
			assetInfo.defaults = defaults if defaults
			console.debug('[UBHD3DViewerPlugin] __easUrl: found a matching type but no URL yet (pending).')

		assetInfo

	# Liefert den Lokalisierungsschluessel fuer den Viewer-Button nur bei verwertbaren Assets.
	# Fehlt ein passender Modellpfad, blendet das Plugin den Button konsequent aus.
	getButtonLocaKey: (asset) ->
		assetInfo = @__easUrl(asset ? @asset)
		assetInfo = @fallbackAssetInfo(asset ? @asset) unless assetInfo?.url or assetInfo?.type
		return unless assetInfo?.url or assetInfo?.type
		'ubhd.asset.detail.360degrees'

	# Laedt bei Bedarf die vollstaendige Asset-Beschreibung ueber die EAS-API nach.
	# Das Plugin bekommt damit zusaetzliche Varianten, die im initialen Kontext fehlen koennen.
	__fetchFullAssetInfo: ->
		assetId = @asset?.value?._id
		return null unless assetId

		ez5.api.eas(
			type: 'GET'
			data:
	# Signalisiert FYLR, dass der Viewer ohne weiteren Klick direkt gestartet werden darf.
	# Das Plugin verhaelt sich damit wie eine automatische Detailansicht fuer 3D-Assets.
				ids: JSON.stringify([assetId])
				format: 'long'
		)
	# Extrahiert die relevante Dateiendung aus einer Modell-URL.
	# Query-Parameter oder Hash-Fragmente werden dabei fuer die Erkennung ignoriert.

	startAutomatically: ->
		return false unless NATIVE_VIEWER_ADAPTER_READY and useUBHDViewer()
		autoStart = @viewerSettings()?.auto_start
		return true if not autoStart?
		return autoStart if typeof autoStart is 'boolean'
		console.error('[UBHD3DViewerPlugin] Invalid automatic start configuration.', autoStart)
		false

	# Durchlaeuft beliebige verschachtelte Datenstrukturen und sammelt moegliche Modell-URLs ein.
	# Rekursionstiefe und WeakSet verhindern Endlosschleifen bei zyklischen oder tiefen Objekten.
	getExtension: (url) ->
		return null unless typeof url is 'string'

		match = url.toLowerCase().match(/\.([a-z0-9]+)(?:$|[?#])/) 
		if match then match[1] else null

	collectModelUrlCandidates: (value, seen = new WeakSet(), depth = 0, path = [], results = []) ->
		return results if depth > 7 or not value?

		if typeof value is 'string'
			extension = @getExtension(value)
			type = @modelTypeForExtension(extension)
			if type?
				results.push(
					url: value
					extension: extension
					type: type
					path: path.slice()
				)
			return results

		return results unless typeof value is 'object'
		return results if value._not_allowed or (value.status? and value.status isnt 'done')
		return results if seen.has(value)
		seen.add(value)

		if Array.isArray(value)
			value.forEach (item, index) =>
				@collectModelUrlCandidates(item, seen, depth + 1, path.concat(["#{index}"]), results)
			return results

		Object.entries(value).forEach ([key, nestedValue]) =>
			@collectModelUrlCandidates(nestedValue, seen, depth + 1, path.concat([key]), results)

		results

	# Bewertet einen gefundenen Modellkandidaten nach Dateityp und semantischem Pfadkontext.
	# So werden echte Quelldateien hoeher priorisiert als Preview- oder Thumbnail-Treffer.
	scoreModelCandidate: (candidate) ->
		pathText = candidate.path.join('.').toLowerCase()
		score = switch candidate.extension
			when 'nxs' then 130
			when 'glb' then 120
			when 'nxz' then 115
			else 110

		score += 40 if /(^|\.)(url|href|download|downloadurl|file|original|source|target)$/.test(pathText)
		score += 20 if /(version|versions|derived|files|asset|original|source)/.test(pathText)
		score += 100 if /(^|\.)(viewer|viewer_nexus)(\.|$)/.test(pathText)
		score -= 120 if /(preview|poster|thumbnail|thumb|icon|logo|image)/.test(pathText)

		score

	# Baut aus heuristisch gefundenen URLs ein AssetInfo-Fallback fuer unvollstaendige Asset-Daten.
	# Damit kann der Viewer auch dann noch starten, wenn keine regulare EAS-Variante gefunden wurde.
	fallbackAssetInfo: (asset) ->
		source = asset?.value ? asset
		variants = if asset instanceof Asset then asset.getSiblingsFromData() else null
		if not variants?.length
			if source?.versions? or source?.original_filename? or source?.extension?
				variants = [source]
			else
				variants = Object.values(source or {})
		candidates = []
		for variant in variants when @isVariantEnabled(variant)
			@collectModelUrlCandidates(variant, new WeakSet(), 0, [], candidates)
		return null unless candidates.length

		bestCandidate = candidates
			.map((candidate) =>
				Object.assign({}, candidate, score: @scoreModelCandidate(candidate))
			)
			.sort((left, right) -> right.score - left.score)[0]

		type = @modelTypeForExtension(bestCandidate?.extension)
		prio = @modelPriorityForExtension(bestCandidate?.extension)
		return null unless bestCandidate?.url and type? and prio?

		type: type
		url: bestCandidate.url
		extension: bestCandidate.extension
		prio: prio
		defaults: ''
		alternatives: []

	# Erzeugt einen einfachen DOM-Container mit Canvas fuer eine direkte Viewer-Montage.
	# Die Methode bereinigt das Ziel vorher und stellt eine Mindesthoehe fuer die Anzeige sicher.
	createViewerContainer: (target) ->
		container = @normalizeElement(target)
		return null unless container?

		container.innerHTML = ''
		container.style.minHeight = '480px'

		canvas = document.createElement('canvas')
		canvas.className = 'webgl'
		container.appendChild(canvas)

		container: container
		canvas: canvas

	# Bindet den eigentlichen Viewer als Iframe in das Ziel-Element ein.
	# Asset-URL und optionale Default-Konfiguration werden ueber Query-Parameter uebergeben.
	__mountViewer: (target, assetInfo) ->
		urls = @getViewerUrls()

		unless urls?
			console.error('[UBHD3DViewerPlugin] __mountViewer: unable to determine viewer asset URLs.')
			return Promise.resolve(null)

		container = @normalizeElement(target)
		unless container?
			console.error('[UBHD3DViewerPlugin] __mountViewer: target element could not be normalized to a DOM node.', target)
			return Promise.resolve(null)
		container.innerHTML = ''
		container.style.minHeight = '480px'

		iframe = document.createElement('iframe')
		iframe.id = 'threeiframe'
		iframe.setAttribute('frameborder', '0')
		iframe.setAttribute('scrolling', 'no')
		iframe.style.width = '100%'
		iframe.style.minHeight = '480px'
		iframe.style.border = '0'

		# access_token wird aus asset-/config-URL herausgeloest und separat als eigener,
		# flacher Query-Parameter angehaengt (statt verschachtelt in "asset"/"config"),
		# damit die Iframe-URL selbst keine doppelte Query-String-Verschachtelung enthaelt.
		assetUrl = assetInfo?.url or ''
		configUrl = assetInfo?.defaults or ''
		token = null

		extractedAsset = @__extractAccessToken(assetUrl)
		if extractedAsset?
			assetUrl = extractedAsset.url
			token = extractedAsset.token

		if configUrl
			extractedConfig = @__extractAccessToken(configUrl)
			if extractedConfig?
				configUrl = extractedConfig.url
				token = extractedConfig.token unless token?

		if assetInfo?.type == 'rti'
			pageUrl = new URL(urls.rtiPageUrl)
			pageUrl.searchParams.set('asset', assetUrl)
			pageUrl.searchParams.set('filename', assetInfo.zipFilename) if assetInfo?.zipFilename
		else
			pageUrl = new URL(urls.pageUrl)
			pageUrl.searchParams.set('asset', assetUrl)
			pageUrl.searchParams.set('config', configUrl) if configUrl
		pageUrl.searchParams.set('access_token', token) if token
		iframe.src = pageUrl.href

		# access_token wird bewusst nicht mitgeloggt (nur Praesenz + Laenge), um das Secret nicht im Log zu exponieren.
		console.debug('[UBHD3DViewerPlugin] __mountViewer: assetInfo.type=', assetInfo?.type, 'asset=', assetUrl, 'config=', configUrl or null, 'access_token present=', !!token, token?.length)
		console.debug('[UBHD3DViewerPlugin] __mountViewer: final iframe.src=', iframe.src)

		iframe.addEventListener('load', =>
			console.debug('[UBHD3DViewerPlugin] __mountViewer: iframe load event fired for', iframe.src)
			try
				doc = iframe.contentDocument
				if doc?
					bodyText = doc.body?.innerText?.trim().slice(0, 300)
					console.debug('[UBHD3DViewerPlugin] __mountViewer: iframe document title=', doc.title, 'body snippet=', bodyText)
			catch err
				console.debug('[UBHD3DViewerPlugin] __mountViewer: could not inspect iframe document (likely cross-origin)', err)
		)
		iframe.addEventListener('error', (err) ->
			console.error('[UBHD3DViewerPlugin] __mountViewer: iframe error event fired for', iframe.src, err)
		)

		container.appendChild(iframe)
		@viewerIframe = iframe
		Promise.resolve(iframe)

	# Startet den Markup-Aufbau und entscheidet zwischen lokalen und nachgeladenen Asset-Daten.
	# Falls noetig, wird zuerst eine vollstaendige Serverabfrage angestossen und danach gerendert.
	createMarkup: ->
		super()
		@viewerGeneration += 1
		generation = @viewerGeneration
		assetInfo = @__easUrl(@asset)
		assetInfo = @fallbackAssetInfo(@asset) unless assetInfo?.url or assetInfo?.type
		console.debug('[UBHD3DViewerPlugin] createMarkup: initial assetInfo type=', assetInfo?.type, 'url=', assetInfo?.url)
		request = @__fetchFullAssetInfo()

		if request?
			request.done (assetServerData) =>
				return unless generation is @viewerGeneration and @outerDiv?
				if assetServerData?.error
					console.warn('[UBHD3DViewerPlugin] createMarkup: EAS full-asset request returned an error payload, falling back to initial assetInfo.', assetServerData.error)
					@__createMarkup(assetInfo) if assetInfo?.url
					return
				console.debug('[UBHD3DViewerPlugin] createMarkup: EAS full-asset request succeeded, re-deriving assetInfo from full data.')
				@__createMarkup(null, assetServerData)
			.fail (jqXHR, textStatus, errorThrown) =>
				return unless generation is @viewerGeneration and @outerDiv?
				console.error('[UBHD3DViewerPlugin] createMarkup: EAS full-asset request failed.', textStatus, errorThrown, jqXHR?.status)
				@__createMarkup(assetInfo) if assetInfo?.url
			return

		if not assetInfo?.url and assetInfo?.type
			console.debug('[UBHD3DViewerPlugin] createMarkup: assetInfo has type', assetInfo.type, 'but no url yet (pending), waiting for later update.')
			return
		@__createMarkup(assetInfo) if assetInfo?.url
		return

	# Bereitet die Viewer-Daten final auf, normalisiert URLs und mountet den ersten gueltigen Kandidaten.
	# Fehler bei Rechtepruefung oder Iframe-Start werden in eine klare Benutzeranzeige uebersetzt.
	__createMarkup: (assetInfo, assetServerData) ->
		if not assetInfo and assetServerData
			assetInfo = @__easUrl(assetServerData)
			assetInfo = @fallbackAssetInfo(assetServerData) unless assetInfo?.url and assetInfo?.type
			unless assetInfo?.url and assetInfo?.type
				console.error('[UBHD3DViewerPlugin] __createMarkup: could not derive a usable assetInfo (url+type) from full EAS asset data.', assetServerData)
				return

		unless assetInfo?.url or assetInfo?.type
			console.error('[UBHD3DViewerPlugin] __createMarkup: no assetInfo url or type available, aborting mount.')
			return
		if not assetInfo.url and assetInfo.type
			console.debug('[UBHD3DViewerPlugin] __createMarkup: assetInfo is pending (type set, no url yet), aborting mount for now.')
			return
		console.debug('[UBHD3DViewerPlugin] __createMarkup: proceeding with assetInfo type=', assetInfo.type, 'url=', assetInfo.url, 'alternatives=', (assetInfo.alternatives or []).length)

		assetInfo.url = @__sameOriginUrl(assetInfo.url)
		assetInfo.url = @__withAccessToken(assetInfo.url)
		assetInfo.defaults = @__sameOriginUrl(assetInfo.defaults) if assetInfo.defaults
		assetInfo.defaults = @__withAccessToken(assetInfo.defaults) if assetInfo.defaults
		assetInfo.alternatives = (assetInfo.alternatives or []).map((alternative) =>
			return alternative unless alternative?.url
			alternative.url = @__sameOriginUrl(alternative.url)
			alternative.url = @__withAccessToken(alternative.url)
			alternative.defaults = @__sameOriginUrl(alternative.defaults) if alternative.defaults
			alternative.defaults = @__withAccessToken(alternative.defaults) if alternative.defaults
			alternative
		)

		viewerDiv = CUI.dom.element('div', id: 'ubhd3d')
		CUI.dom.append(@outerDiv, viewerDiv)

		allCandidates = [assetInfo].concat(assetInfo.alternatives or [])
		generation = @viewerGeneration
		@__pickFirstAccessible(allCandidates).then((chosen) =>
			return unless generation is @viewerGeneration and @outerDiv?
			unless chosen
				viewerDiv.textContent = '3D-Datei kann mit den aktuellen Rechten nicht geladen werden.'
				return

			@__mountViewer(viewerDiv, chosen).catch((error) =>
				console.error('[UBHD3DViewerPlugin] Failed to mount embedded viewer.', error)
				viewerDiv.textContent = '3D-Datei kann derzeit nicht geladen werden.'
			)
		).catch((_) =>
			viewerDiv.textContent = '3D-Datei kann derzeit nicht geladen werden.'
		)

		return

window.UBHD3DViewerPlugin = UBHD3DViewerPlugin if typeof window isnt 'undefined'

# Sortiert gefundene Asset-Varianten nach ihrer vom Plugin vergebenen Prioritaet.
# Varianten ohne Prioritaet fallen hinter bekannte, besser geeignete Treffer zurueck.
sortVariants = (a, b) ->
	if a.prio and b.prio
		b.prio - a.prio
	else if a.prio
		-1
	else if b.prio
		1
	else
		0

# Registriert das Plugin erst nach verfuegbarer Session im FYLR-Frontend.
# Anschliessend wird die zugehoerige Plugin-CSS ueber den Plugin-Manager geladen.
ez5.session_ready =>
	NATIVE_VIEWER_ADAPTER_READY = installNativeViewerSwitch()
	AssetBrowser?.plugins?.registerPlugin?(UBHD3DViewerPlugin)
	ez5.pluginManager.getPlugin('fylr-plugin-ubhd-3d-viewer')?.loadCss?()