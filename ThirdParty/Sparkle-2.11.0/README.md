# Sparkle 2.11.0

2026-12-22に公式最新安定版を取得。

- リリース: https://github.com/sparkle-project/Sparkle/releases/tag/2.11.0
- アーカイブ: https://github.com/sparkle-project/Sparkle/releases/download/2.11.0/Sparkle-2.11.0.tar.xz
- SHA-256: `34940e60a4f8a0b1c3bcbb8a6ecc15a0708b55d0b667e9a3bfc732df354bb89e`
- GitHub Release APIのdigestと一致。展開直後の`Sparkle.framework`は`codesign --verify --deep --strict`に成功。
- フレームワーク本体はリポジトリルートの`Sparkle.framework`。arm64／x86_64の両方を含み、最低OSは12.0。
- `bin/`も同一リリースへ更新。配布スクリプトはこのディレクトリの`sign_update`を使用。

同梱ライセンスは`LICENSE`を参照。
