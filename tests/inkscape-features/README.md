# Feature test samples

Inputs of [tests/run-inkscape-features.ps1](../run-inkscape-features.ps1):

- `quadrants.webp`, `quadrants.jxl`, `quadrants.avif` (`pixbuf-loaders`): 64x48, red, green, blue and yellow quadrants, made with ImageMagick 7.1.2 (WebP and JPEG XL lossless, AVIF at quality 100).
- `clap_cropped.heic` (`pixbuf-loaders`): 64x64, from libheif 1.23.5 (`tests/data/clap_cropped.heic`).
- `check-enchant.ps1` (`spelling`): runs enchant from the prefix with the winspell provider.
- `check-python.py` (`python`): imports the extensions' packages, pycairo, and PyGObject with GTK 4's typelibs, with the prefix's Python.
