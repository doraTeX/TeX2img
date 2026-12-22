# TeX2img のドキュメント

開発者向けの文書は `docs/` にまとめる。Swift移行や現代化のメモは `migration/` に追加する。文書中のソースパス・コマンドは、特記がなければリポジトリのルートを基準とする。

## 移行・保守メモ — `migration/`

- [macOS 12向け非推奨API対応](migration/macos12-api-update.md)
- [TeX実行ファイルの探索パス](migration/tex-discovery-paths.md)

ローカルの移行資料は `migration/SwiftMigrationNotes.md` と `migration/SwiftMigrationGuide.md` に配置する。既存の `.gitignore` に従い、この2件はGit管理対象外であり、クローン直後には存在しない。

## 機能の設計

- [設定ウインドウとカラーテーマ](settings-and-themes.md)
- [エンジン検出](engine-discovery.md)
- [エディタへのファイルのドロップ](file-drop.md)

## ビルド・配布

- [ビルド・配布手順](build-and-deploy.md)

## テスト関連

テストデータや実行スクリプトと一緒に管理する文書は、既存の `te st/` に置く。

- [変換テストの使い方・検証記録](../te%20st/verified-tests.md)
- [メッシュシェーディングの調査記録](../te%20st/github-comment-mesh-shading.md)

[プロジェクトのREADME](../README-ja.md)
