# Feature test samples

Inputs of [tests/run-inkscape-features.ps1](../run-inkscape-features.ps1):

- `quadrants.webp`, `quadrants.jxl`, `quadrants.avif` (`pixbuf-loaders`): 64x48, red, green, blue and yellow quadrants, made with ImageMagick 7.1.2 (WebP and JPEG XL lossless, AVIF at quality 100).
- `clap_cropped.heic` (`pixbuf-loaders`): 64x64, from libheif 1.23.5 (`tests/data/clap_cropped.heic`).
- `check-enchant.ps1` (`spelling`): runs enchant from the prefix with the winspell provider.
- `check-python.py` (`python`): imports the extensions' packages, pycairo, and PyGObject with GTK 4's typelibs, with the prefix's Python.
- `cjk-cmap.pdf` (`pdf`): the Japanese text 日本語 in a font that the PDF doesn't embed (`KozMinPr6N-Regular`, Adobe-Japan1), encoded with the predefined CMap `UniJIS-UCS2-H`. poppler reads it only with poppler-data's CMap and cidToUnicode files. Written by hand (1053 bytes; `*.pdf` is `binary` in `.gitattributes`, since the cross-reference table holds byte offsets).
