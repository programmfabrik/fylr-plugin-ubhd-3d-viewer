# Viewer-Ablauf und Einstellungen

Das FYLR-Plugin [`UBHD3DViewerPlugin.coffee`](../src/webfrontend/UBHD3DViewerPlugin.coffee)
registriert sich bei `ez5.session_ready` als `AssetDetail`-Plugin. Es wählt
eine Asset-Version aus und öffnet den passenden Viewer in einem Iframe.
Konvertierung und Preview-Erzeugung übernimmt das separate Recipes-Plugin.

## Globale Auswahl

Unter **Basis-Konfiguration → Plugins → fylr-plugin-ubhd-3d-viewer** steuert
`use_ubhd` die exklusive Auswahl zwischen UBHD und dem nativen `SplatViewer`.
Der native Viewer wird außerhalb der Plugin-Registry erzeugt; ein Adapter
begrenzt dort Schaltfläche, Autostart und Start auf den nativen Modus. Der
Adapter prüft die FYLR-Hauptversion und die benötigten Methoden. Ist die API
nicht bekannt, bleibt UBHD deaktiviert und der native Viewer unverändert.

Die Auswahl gilt auch für Formate, die der gewählte Viewer nicht unterstützt.
Der native Viewer behält seine eigenen Formatgrenzen und seinen manuellen
Start. Draco-Originale und Nexus sind im aktuellen nativen Viewer nicht direkt
darstellbar; für Draco benötigt er ein geeignetes natives Derivat.

Die Einstellungen `format_obj`, `format_glb`, `format_gltf`, `format_ply`,
`format_nxs`, `format_nxz` und `format_rti` filtern anhand des Originalformats,
nicht anhand einer daraus erzeugten GLB- oder NXZ-Version. `auto_start` steuert
den automatischen UBHD-Start. Ohne gespeicherte Werte sind UBHD, alle Formate
und Autostart standardmäßig aktiviert. Nach dem Speichern müssen alle geöffneten
FYLR-Seiten neu geladen werden. Die Auswahl verändert keine Renditions.

## Asset-Auswahl

`__easUrl` untersucht die Varianten und Versionen eines Assets und sammelt
darstellbare Kandidaten. Fertige `viewer`- und `viewer_nexus`-Derivate haben
Vorrang vor gewöhnlichen Originalen. Ein als Draco-komprimiert erkanntes
GLB-Original und ein NXZ-Original werden bevorzugt direkt verwendet. PLY wird
nur über ein geeignetes NXZ-Derivat dargestellt. Eine zugehörige
`3D_viewer.json` kann als Viewer-Konfiguration übergeben werden.

Eine fehlgeschlagene oder gesperrte Version wird nicht verwendet; eine noch
nicht abgeschlossene Modellversion kann als ausstehend erkannt werden. Falls
die reguläre EAS-Auswahl keinen Kandidaten liefert, durchsucht
`fallbackAssetInfo` die Daten begrenzt rekursiv nach Modell-URLs. Dabei
überspringt es gesperrte und nicht abgeschlossene Objekte.

## Laden und Einbetten

1. `createMarkup` ermittelt zunächst lokale Asset-Informationen und fragt,
   falls eine Asset-ID vorhanden ist, vollständige Daten über die EAS-API ab.
   Bei einem Fehler der Anfrage kann es auf lokale Informationen zurückgreifen.
2. `__createMarkup` normalisiert Kandidaten-URLs und ergänzt bei Bedarf den
   FYLR-Access-Token für lokale API-URLs.
3. `__pickFirstAccessible` prüft Kandidaten nacheinander. Der bevorzugte
   `HEAD`-Request fällt bei Bedarf auf einen kleinen `GET`-Range-Request
   zurück. Direkte RTI-ZIPs überspringen diese Vorprüfung; bei nicht
   eindeutigem Ergebnis kann ein ungeprüfter Kandidat verwendet werden.
4. `__mountViewer` erstellt ein Iframe für `viewer-dist/index.html` oder
   `openlime-dist/index.html` und übergibt die Asset-URL sowie gegebenenfalls
   Konfiguration und Access-Token als Parameter.

Die Viewer-Basis-URL wird zuerst über den Plugin-Manager, dann über die beim
Laden gespeicherte Skript-URL und zuletzt über eine DOM-Skriptsuche ermittelt.
Beim Schließen entlädt `destroy` das Iframe und bricht laufende URL-Probes ab.
Ein Generationszähler verhindert, dass verspätete Antworten einen geschlossenen
Viewer erneut einhängen. Die URL-Probes sind auf zehn Sekunden begrenzt.

## Build und Tests

`make build` baut das Three.js-Viewer-Bundle aus dem Submodul und stellt die
OpenLIME-Dateien aus npm bereit. `make build-prebuilt` verwendet stattdessen
das eingecheckte Three.js-Bundle. `make zip` und `make zip-prebuilt` erstellen
jeweils ein Plugin-Paket; Details stehen im [Makefile](../Makefile).

Die Viewer-Regressionstests laufen im Plugin-Verzeichnis mit:

```bash
node --test test/viewer-settings.test.js
```
