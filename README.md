# fylr-plugin-ubhd-3d-viewer

UBHD 3D Viewer für die Asset-Detailansicht in FYLR. Konvertierung und
Vorschaubilder liefert das separate
[Recipes-Plugin](https://github.com/programmfabrik/fylr-plugin-ubhd-3d-recipes).

## Nutzung

Unter **Basis-Konfiguration → Plugins → fylr-plugin-ubhd-3d-viewer** lassen
sich der globale Viewer-Switch, die Originalformate und der Autostart
einstellen. UBHD ist standardmäßig aktiviert; ein manueller Aufruf erfolgt über
**360°**. Nach Änderungen alle geöffneten FYLR-Seiten neu laden.

Die Auswahl zwischen UBHD und dem nativen Viewer gilt global, auch für nicht
unterstützte Formate. Sie verändert keine Renditions. Bei unbekannter nativer
Viewer-API bleibt UBHD deaktiviert; nach FYLR-Updates den Adapter prüfen.

- **GLB** empfohlen; **glTF** nur mit eingebetteten Buffern und Texturen.
- **OBJ:** nur Geometrie, ohne externe Materialien oder Texturen.
- **Nexus:** `.nxs` und Corto-komprimiertes `.nxz`.
- **PLY:** nur über ein NXZ-Derivat des Recipes-Plugins.
- **RTI:** `.rti.zip` mit `info.json` und Plane-Bildern im ZIP-Root; keine rohen
  `.ptm`-/`.rti`-Dateien.

Der native Viewer hat eigene Formatgrenzen und unterstützt Draco-Originale und
Nexus nicht direkt; für Draco benötigt er ein geeignetes natives Derivat.

## Build

Mit Node.js und npm:

```bash
git submodule update --init --recursive
make zip
```

Das Paket liegt unter `build/fylr-plugin-ubhd-3d-viewer.zip`. Alternativ nutzt
`make zip-prebuilt` das eingecheckte Three.js-Viewer-Bundle.

## Dokumentation

- [Viewer-Ablauf und Einstellungen](docs/UBHD3DViewerPlugin.md)
- [Versionen und Kompatibilität](docs/compatibility.md)
