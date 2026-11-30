# fylr-plugin-ubhd-3d-viewer

Dieses Plugin bindet den UBHD-3D-Viewer in FYLR ein und zeigt 3D-Modelle in der Asset-Detailansicht an.

Der FYLR-spezifische Host-Code liegt in `src/webfrontend/UBHD3DViewerPlugin.coffee`. Die eigentliche Viewer-App kommt aus dem Git-Submodul `lib/ubhd-3d-viewer` und wird beim Build als statisches `viewer-dist/` in das Plugin kopiert.

## Unterstützte 3D-Formate und Datenaufbereitung

Assets werden immer als normales `vector3d`-Asset hochgeladen. Erlaubte Datei-Endungen: `glb`, `gltf`, `obj`, `nxs`, `nxz`, `zip`. Je nach Format ist entweder der THREE.js-Viewer (glTF/GLB/Nexus) oder der [OpenLIME](https://github.com/cnr-isti-vclab/openlime)-Viewer (RTI) zuständig — das Plugin erkennt das automatisch.

| Format | Endung | Direktupload | Automatische Konvertierung | Vorschaubild |
| --- | --- | --- | --- | --- |
| GLB | `.glb` | ja | Draco-Komprimierung, falls noch nicht komprimiert | ja |
| glTF (self-contained) | `.gltf` | ja, nur wenn Buffer/Texturen als `data:`-URI eingebettet sind | → GLB | ja |
| OBJ | `.obj` | ja, nur Geometrie | → GLB (Achsen Z-up → Y-up) | ja |
| Nexus | `.nxs` / `.nxz` | ja, extern vorbereitet | keine (Passthrough) | ja |
| RTI | `.rti.zip` (exakte Endung!) | ja | keine | ja (Diffuse-Rendering) |

### GLB (empfohlen)

Direkt als `.glb` hochladen. Wird automatisch fürs Viewen aufbereitet und, falls nötig, mit Draco komprimiert. Texturen/Materialien sind in der Datei eingebettet, es ist keine weitere Vorbereitung nötig.

### glTF (`.gltf`)

Nur als **einzelne, in sich geschlossene** `.gltf`-Datei hochladen (Buffer/Texturen als `data:`-URIs eingebettet, keine externen `.bin`-/Bilddateien). Die Datei wird serverseitig zu `.glb` konvertiert.

Ein glTF mit **separaten** `.bin`-/Textur-Dateien lässt sich über einen Direkt-Upload nicht abbilden. Der Plugin-Code enthält zwar einen Erkennungspfad für ein ZIP mit `model.gltf` + Zusatzdateien an denselben relativen Pfaden wie in den `buffers`/`images`-URIs referenziert, das dafür nötige serverseitige automatische Entpacken (`archive.unpack.zip`) wurde in dieser fylr-Instanz aber nie zuverlässig bestätigt. Sicherer: das Modell vorher (z. B. mit Blender oder `gltf-pipeline`) zu einer einzelnen `.glb` zusammenfassen und diese hochladen.

### OBJ (`.obj`)

Es wird nur die Geometrie übernommen. Eine referenzierte `.mtl`-Datei oder Texturen werden **nicht mitgeladen** — es gibt keinen Bündelungsmechanismus für OBJ, das Modell erscheint im Viewer ohne Material/Textur. Für texturierte Modelle stattdessen GLB oder glTF verwenden.

### Nexus (`.nxs` / `.nxz`)

Für sehr große, hochaufgelöste 3D-Scans, die der Viewer in mehreren Detailstufen nachlädt (Multiresolution-Streaming, ähnlich wie Kartendienste beim Zoomen). Die `.nxs`/`.nxz`-Datei muss **vorher extern** mit den [Nexus-Tools](https://github.com/cnr-isti-vclab/nexus) (z. B. `nxsbuild`) aus einem hochaufgelösten Mesh erzeugt werden — Plugin und Rezepte erzeugen kein Nexus, sondern übernehmen die fertige Datei unverändert.

### RTI (Reflectance Transformation Imaging)

Upload als ZIP, dessen Dateiname zwingend auf **`.rti.zip`** enden muss (z. B. `objekt123.rti.zip`) — jeder andere `.zip`-Name wird nicht als RTI erkannt. Der ZIP-Inhalt muss dem "Web-RTI"-Format entsprechen: `info.json` im ZIP-Root plus die zugehörigen `plane_0.jpg`, `plane_1.jpg`, … Bilddateien. Dieses Format erzeugt die Standard-RTI-Aufbereitung (z. B. [relight](https://github.com/cnr-isti-vclab/relight)), nicht das Rohformat des Scanners.

Rohe, proprietäre `.ptm`/`.rti`-Dateien direkt vom Scanner lassen sich nicht hochladen (diese Endungen sind für `vector3d` nicht freigeschaltet) und müssen vorher extern in ein Web-RTI-Paket umgewandelt werden.

### Vorschaubilder

Für jedes der obigen Formate wird automatisch ein Vorschaubild erzeugt, sobald das Asset hochgeladen wurde (bei RTI ein Rendering im gut ausgeleuchteten "diffuse"-Modus).

### Optionale Kamera-/Licht-Konfiguration (`3D_viewer.json`)

Zusätzlich zur 3D-Datei kann auf demselben Asset eine weitere Datei mit dem exakten Namen `3D_viewer.json` hochgeladen werden. Das Plugin durchsucht dafür alle Varianten des Assets und wendet die Datei an, sofern vorhanden. Alle Felder sind optional; ohne diese Datei nutzt der Viewer sinnvolle Standardwerte (RTI startet z. B. automatisch im "diffuse"-Modus).

```jsonc
{
  // für den THREE.js-Viewer (glTF/GLB/Nexus)
  "camera": { "position": { "x": 0, "y": 0, "z": 1 }, "frustum": { "fov": 40, "aspect": 1, "near": 0.05, "far": 1000 } },
  "lights": {
    "directional": { "position": { "x": 5, "y": 5, "z": 5 }, "color": "0xffffff", "intensity": 3 },
    "ambient": { "color": "0x888888", "intensity": 1 },
    "hemisphere": { "skyColor": "0xffffbb", "groundColor": "0x080820", "intensity": 1 }
  },
  // für den RTI/OpenLIME-Viewer
  "rti": {
    "mode": "diffuse",
    "light": { "x": 0, "y": 0 },
    "camera": { "x": 0, "y": 0, "z": 1, "a": 0 }
  }
}
```

## Build

Voraussetzungen:

- Node.js und npm
- initialisiertes Submodul `lib/ubhd-3d-viewer`

```bash
git submodule update --init --recursive
make build
```

`make build` kompiliert den FYLR-Host, baut den eingebetteten Viewer und legt das Plugin unter `build/fylr-plugin-ubhd-3d-viewer/` ab.

Für ein installierbares Paket:

```bash
make zip
```

Das ZIP liegt danach unter `build/fylr-plugin-ubhd-3d-viewer.zip`.
