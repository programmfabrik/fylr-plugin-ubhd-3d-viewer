# Plugin versions and compatibility

The viewer and recipes plugins use independent version numbers. Matching
numbers are neither required nor a guarantee of compatibility. Their current
manifests declare the following versions; these are not necessarily published
releases or an end-to-end certified combination.

| Plugin | Manifest version | Responsibility |
| --- | --- | --- |
| [UBHD 3D Viewer](https://github.com/programmfabrik/fylr-plugin-ubhd-3d-viewer) | `1.1.4` | Frontend viewer for supported 3D and RTI assets |
| [UBHD 3D Recipes](https://github.com/programmfabrik/fylr-plugin-ubhd-3d-recipes) | `1.3.2` | Server-side model conversion and preview generation |

The recipes plugin also packages viewer assets for server-side previews.
Validate a selected pair of plugin releases with the target FYLR version,
runtime environment, supported formats, and configured renditions before
deployment. Record end-to-end tested combinations here when available.

When either manifest version changes, update this table. Future RTI-specific
plugins can be added independently when their versions and compatibility
requirements are known.
