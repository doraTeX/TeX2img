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

既存の TeX ソースや，PDF・PS・EPS ファイルを画像化することもできます。

出力した画像ファイルは Word / Excel / PowerPoint や，Illustrator / InDesign などに貼り付けて利用することができます。

その他詳細は[公式配布サイト](https://tex2img.tech/)，[TeX Wiki](https://texwiki.texjp.org/?TeX2img) および [TeX2img FAQ](https://texwiki.texjp.org/?TeX2img%20FAQ) 参照。

## Links
- [macOS版の配布サイト](https://tex2img.tech/)
- [Windows版の配布サイト](https://www.ms.u-tokyo.ac.jp/~abenori/soft/)
- [Windows版のソース](https://github.com/abenori/TeX2img)

## ビルド

Xcode で `TeX2img.xcodeproj` を開き，アプリは `TeX2img GUI`，コマンドラインツールは `tex2img CUI` のスキームでビルドします。開発者の署名用証明書がない環境では，次のコマンドでビルドできます。

```sh
xcodebuild -project TeX2img.xcodeproj -scheme "TeX2img GUI" \
  -configuration Debug -derivedDataPath build \
  CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= build
```

アプリは `build/Build/Products/Debug/TeX2img.app` に作成されます。対応する最低 OS は macOS 12 です。

テストは `tests/run-all.sh` で実行します。Python 3 と `pypdf`・`Pillow` が必要です。
