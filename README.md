# fylr-plugin-ubhd-3d-viewer

UBHD 3D Viewer für die Asset-Detailansicht in FYLR.
Konvertierung und Vorschaubilder liefert das [Recipes-Plugin](https://github.com/programmfabrik/fylr-plugin-ubhd-3d-recipes).

## Nutzung

Unter **Basis-Konfiguration → Plugins → fylr-plugin-ubhd-3d-viewer** lassen sich
global **UBHD statt nativem 3D Viewer verwenden**, Originalformate und Autostart
auswählen; standardmäßig ist UBHD aktiviert. Abwählen aktiviert den nativen
Viewer und deaktiviert UBHD. Nach dem Speichern alle geöffneten fylr-Seiten neu laden.
Manueller UBHD-Aufruf über **360°**. Renditions bleiben unverändert.
Die globale Auswahl ist exklusiv, auch für nicht unterstützte Formate.
Der native Viewer behält seine eigenen Formatgrenzen und seinen manuellen Start.
Draco-Originale und Nexus sind im aktuellen nativen Viewer nicht direkt darstellbar;
für Draco benötigt der native Pfad ein geeignetes natives Derivat.

Der Switch verwendet einen geprüften Adapter für fylrs eingebauten `SplatViewer`
(FYLR 6). Bei unbekannter API bleibt UBHD deaktiviert; nach fylr-Updates prüfen.
Eigene fertige Modelle haben Vorrang; erkanntes Draco-GLB und NXZ werden direkt
aus dem Original geladen. Beim Schließen wird das Viewer-Iframe entladen.

- **GLB** empfohlen; **glTF** nur mit eingebetteten Buffern und Texturen.
- **OBJ** nur Geometrie, ohne externe Materialien oder Texturen.
- **Nexus:** `.nxs`-/`.nxz`-Dateien; NXZ muss Corto-komprimiert sein.
- **PLY:** Darstellung über das NXZ-Derivat des Recipes-Plugins, kein direkter PLY-Loader.
- **RTI:** `.rti.zip` mit `info.json` und Plane-Bildern im ZIP-Root, keine rohen `.ptm`-/`.rti`-Dateien.

## Build

Mit Node.js und npm:

```bash
git submodule update --init --recursive
make build
make zip
```

Paket: `build/fylr-plugin-ubhd-3d-viewer.zip`.
