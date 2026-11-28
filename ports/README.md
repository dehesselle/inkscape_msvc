# Overlay ports

This directory holds vcpkg overlay ports: ports that upstream vcpkg lacks, and patched copies of upstream ports. It is listed in `overlay-ports` in [vcpkg-configuration.json](../vcpkg-configuration.json), so a port here takes precedence over the upstream port of the same name.

Every port that is a patched copy of an upstream port says in its `vcpkg.json` `description` which upstream baseline it was copied from and why it was changed.
