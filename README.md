# TeX2img for macOS

English | [日本語](README-ja.md)

TeX2img is an application that compiles LaTeX source code and exports the result as images in the formats listed below. It is available for both macOS and Windows; this repository contains the source code of the macOS version.

## Vector formats
- EPS (with outlined fonts)
- PDF (with outlined fonts or with text preserved)
- SVG (with outlined fonts; text can also be preserved)
- SVG vector animations using [SMIL](https://developer.mozilla.org/en-US/docs/Web/SVG/SVG_animation_with_SMIL) (with outlined fonts) [[Sample]](sample/oscillation.svg)
- SVGZ (compressed SVG)
- EMF (with outlined fonts; Windows version only)

## Raster (bitmap) formats
- PNG (transparent or opaque)
- JPEG
- GIF (transparent or opaque; animated GIFs are also supported)
- TIFF (transparent or opaque; multi-page TIFFs are also supported)
- BMP

Existing TeX, PDF, PS, and EPS files can also be converted to images.

The exported images can be pasted into applications such as Word, Excel, PowerPoint, Illustrator, and InDesign.

For more information, see the [official website](https://tex2img.tech/?lang=en). The [TeX Wiki](https://texwiki.texjp.org/?TeX2img) and the [TeX2img FAQ](https://texwiki.texjp.org/?TeX2img%20FAQ) are also available in Japanese.

## Links
- [Download the macOS version](https://tex2img.tech/?lang=en#title-download)
- [Download the Windows version](https://www.ms.u-tokyo.ac.jp/~abenori/soft/)
- [Source code of the Windows version](https://github.com/abenori/TeX2img)

## Building

Open `TeX2img.xcodeproj` in Xcode and use the `TeX2img GUI` scheme for the application or the `tex2img CUI` scheme for the command-line tool. To build without the developer's signing certificate:

```sh
xcodebuild -project TeX2img.xcodeproj -scheme "TeX2img GUI" \
  -configuration Debug -derivedDataPath build \
  CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= build
```

The application is created at `build/Build/Products/Debug/TeX2img.app`. The deployment target is macOS 12.

Run the tests with `tests/run-all.sh`. They require Python 3 with `pypdf` and `Pillow`.
