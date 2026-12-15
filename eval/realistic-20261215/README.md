# 実作業寄り課題（2026-12-15（火））

SWE-bench等の既存課題集を調べた結果と、それをFactoryで回せる形にした課題10件（s-26〜s-35）。

## 既存課題集の確認
- SWE-bench / Verified / Lite: ハーネスはMITだが、課題は12のPython大規模リポジトリの実issueで、
  実行はDocker・大量ディスク前提。課題コード自体は各リポジトリのライセンスに従う。
  Factory（Swift小パッケージ、サンドボックス実行）ではそのまま回せない。
- SWE-smith: ツールキットMIT。ただし生成先もPythonリポジトリ前提。
- Aider polyglot: Exercism課題、6言語のツールチェーンが必要。Swiftは含まれない。

## 移植した形
- 実作業に近い型だけを移植し、コードは全て独立に新規作成（上流コードのコピーなし）。
- FAIL_TO_PASS（見えるテスト）＋PASS_TO_PASS（隠しテストに回帰ケース）の二層。
- 複数ファイル・状態・境界を含む中程度の難しさ。強烈に難しくしない。
- 課題作成の作法（SUITE-SCHEMA.md）どおり、書式・境界は指示文に明記。

検証: `python3 validate_suite.py --dynamic --candidate ../..`（各課題5変種）
