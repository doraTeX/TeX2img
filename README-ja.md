# TeX2img for macOS

[English](README.md) | 日本語

入力したTeXソースコードをTeXでコンパイルして，次のような形式の画像で出力するアプリケーションです。（Windows 版と macOS 版の両方がありますが，これは macOS 版のソースです。）

## ベクター画像形式
- EPS ファイル（フォントをアウトライン化）
- PDF ファイル（フォントをアウトライン化 または テキストを保持）
- SVG ファイル（フォントをアウトライン化，かつテキスト保持も可能）
- [SMIL](https://developer.mozilla.org/ja/docs/Web/SVG/SVG_animation_with_SMIL) を利用したSVGによるベクターグラフィックスアニメーション（フォントをアウトライン化）[[サンプル]](sample/oscillation.svg)
- SVGZ ファイル（圧縮SVG形式）
- EMF ファイル（フォントをアウトライン化）※Windows版のみ

## ラスター（ビットマップ）画像形式
- PNG ファイル（透過・非透過）
- JPEG ファイル
- GIF ファイル（透過・非透過，アニメーションGIF生成にも対応）
- TIFF ファイル（透過・非透過，マルチページTIFF生成にも対応）
- BMP ファイル

既存TeXソースや，既存PDFを画像化することもできます。

出力した画像ファイルは Word / Excel / PowerPoint や，Illustrator / InDesign などに貼り付けて利用することができます。

その他詳細は[公式配布サイト](https://tex2img.tech/)，[TeX Wiki](https://texwiki.texjp.org/?TeX2img) および [TeX2img FAQ](https://texwiki.texjp.org/?TeX2img%20FAQ) 参照。

## Links
- [macOS版の配布サイト](https://tex2img.tech/)
- [Windows版の配布サイト](https://www.ms.u-tokyo.ac.jp/~abenori/soft/)
- [Windows版のソース](https://github.com/abenori/TeX2img)

## 開発用ドキュメント

ビルド・配布手順、移行メモ、監査報告、テストの記録は[ドキュメント一覧](docs/README.md)を参照してください。
