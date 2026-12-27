# main反映の実行結果(ba5469d → a68eeb9、2026-12-28(月)、ユーザー承認済み)

`MAIN-PROMOTION-READINESS-20261228-UPDATE2.md`の判断材料をもとに、ユーザー承認を得て実行した。

## 実行方法(作業ツリーを切り替えない、plumbingのみ)

```
$ git merge-base --is-ancestor main HEAD && echo "fast-forward safe"
fast-forward safe

$ git update-ref refs/heads/main a68eeb91b21c1339ef7b8bd4047cd83ae8cf7994 ba5469dc9f622a08ce42052212e56d1c2ff71b66
$ git rev-parse main
a68eeb91b21c1339ef7b8bd4047cd83ae8cf7994
$ git status --short
 M scripts/package_release.sh
?? harness-remote-phase2-plan.md
```
(update-refの第3引数に旧値`ba5469d`を指定し、想定外の状態からの前進を防いだ。作業ツリーは
`harness-remote-phase2`のまま一度も切り替えておらず、保護ファイルの未コミット差分は前後で
変化なし。)

## push・origin一致確認

```
$ git push origin main
   ba5469d..a68eeb9  main -> main

$ git ls-remote origin main harness-remote-phase2
a68eeb91b21c1339ef7b8bd4047cd83ae8cf7994	refs/heads/harness-remote-phase2
a68eeb91b21c1339ef7b8bd4047cd83ae8cf7994	refs/heads/main
```

**`origin/main` == `origin/harness-remote-phase2` == `a68eeb9`に一致確認済み。**

## 反映内容(再掲、詳細は`MAIN-PROMOTION-READINESS-20261228-UPDATE2.md`参照)

4コミット(`9f65a9e`・`a9ca156`・`d78d2d9`・`33c9095`)、全てeval/ドキュメントと新規scripts2件
(`build_manual_app.sh`・`test_build_manual_app.sh`)のみ——Sources/Tests/Package.swiftへの変更は
ゼロ。普段使い版Harness.appの起動クラッシュ修正の記録と、その恒久化(組み立てスクリプト化+
同梱漏れ検出)が中心。

## 既存指標との分離

本反映作業自体は測定ではない。成功率113/150・realistic16〜28・Stage結果・Glimmerフォールバック
集計のいずれにも混ぜない。`scripts/package_release.sh`・`harness-remote-phase2-plan.md`には
触れていない。root所有の残滓18件は未着手のまま。新規App ID・bundle ID・実機install・GUI起動
(新規)は使用していない(稼働中のPID 91191は本反映作業中、一度も操作していない)。
