# Overlay ports

This directory holds vcpkg overlay ports: ports that upstream vcpkg lacks, and patched copies of upstream ports. It is listed in `overlay-ports` in [vcpkg-configuration.json](../vcpkg-configuration.json), so a port here takes precedence over the upstream port of the same name.

Every port that is a patched copy of an upstream port says in its `vcpkg.json` `description` which upstream baseline it was copied from and why it was changed.

## Ports

| Port | Kind | Why |
| --- | --- | --- |
| `glib` | patched copy of upstream | Also installs the debug gspawn helpers to `debug/tools/glib`. GLib and the helper exchange C runtime file descriptors, so a debug GLib needs a helper built against the debug runtime; upstream deletes the debug helpers. |
