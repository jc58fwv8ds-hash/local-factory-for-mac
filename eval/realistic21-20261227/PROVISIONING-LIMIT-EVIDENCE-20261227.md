# 「無料アカウントの新規App ID週次上限」仮説: 既存証拠のみでの切り分け(2026-12-27(日))

監督指示に基づく。新規bundle ID・実機installは一切行わず、**既にある証拠だけ**で仮説を検証した。

## 直接の証拠: ローカルにキャッシュされているプロビジョニングプロファイルの作成日時

`~/Library/Developer/Xcode/UserData/Provisioning Profiles/`配下の`.mobileprovision`ファイルを
`security cms -D -i`で復号し、`CreationDate`と`Entitlements.application-identifier`を直接読み取った
(本物の署名済みプロファイルの中身であり、推測ではない)。過去7日以内に作成されたもの、古い順:

| 作成日時(UTC) | bundle ID | 由来 |
|---|---|---|
| 2026-12-23T05:51:45Z | `local.harness.personalmemory` | 既存アプリ(本セッション以前から存在) |
| 2026-12-27T00:51:51Z | `local.harness.notepad19` | realistic19 s-206 |
| 2026-12-27T00:55:01Z | `local.harness.expenselog19` | realistic19 s-207 |
| 2026-12-27T00:56:50Z | `local.harness.habit19` | realistic19 s-208(→後にB3相当で再試行) |
| 2026-12-27T02:12:01Z | `local.harness.selfrepaira` | device-self-repair-live ケースa |
| 2026-12-27T02:13:17Z | `local.harness.selfrepairb` | device-self-repair-live ケースb |
| 2026-12-27T02:15:10Z | `local.harness.selfrepairb2` | device-self-repair-live ケースb(fatalError版、install失敗) |
| 2026-12-27T02:18:03Z | `local.harness.selfrepairb3` | device-self-repair-live ケースb(fatalError版、再試行・成功) |
| 2026-12-27T02:31:57Z | `local.harness.livenessa` | launch-liveness ケースa |
| 2026-12-27T02:33:23Z | `local.harness.livenessb` | launch-liveness ケースb |
| 2026-12-27T02:42:06Z | `local.harness.shoppinglist21` | realistic21 s-221(**成功した最後の新規App ID**) |

**この時点で過去7日以内に新規作成されたApp ID/プロファイルは11件。** この直後、realistic21の
s-222(`Countdown22`)から4件連続で`buildFailed(provisioningFailed)`が発生し、**s-222以降は
`.mobileprovision`ファイル自体が一つも新規作成されていない**(上記表のとおり、失敗した4課題の
bundle ID——`countdown22`・`contacts23`・`unitconverter24`・intervaltimer25相当——は一件も
ローカルキャッシュに存在しない)。

## 仮説との整合性

無料(Personal Team)のApple Developer署名には、一般に知られている制約として「7日間に新規App IDを
作成できる上限は10件程度」というものがある(Appleの公式ドキュメントで明記された数値をこのセッション
内で直接確認する手段は無いため、「一般に知られている」という表現に留める——後述の限界参照)。

**今回の直接証拠(11件目の新規App ID作成の直後から失敗が始まった)は、この上限仮説と強く整合する。**
10件目(`shoppinglist21`)までは全て作成に成功し、11件目(`countdown22`)から連続して失敗している
——「ちょうど10件で頭打ちになった」という観測は、既存証拠だけから読み取れる、仮説を支持する最も
具体的な根拠である。

## 確認できない範囲(正直な記録)

- Appleの開発者アカウントのダッシュボード・サポート文書を本セッションから直接参照する手段が無く、
  「7日間の上限が正確に10件である」という数値そのものをApple公式の一次情報で確認することはできて
  いない(一般に知られている値として扱っている)。
- ローカルの`.mobileprovision`キャッシュは**現在キャッシュされているものの一覧**であり、過去に
  作成されてから既に失効・削除されたプロファイルがあれば、それらはこの一覧に含まれない
  (Apple側のカウントには含まれている可能性がある——つまり実際の7日間の件数は11件より**多い**
  可能性があり、11件という数字は下限の推定値である)。
- 同じ無料アカウントを使う他のセッション(Eden等、本マシン上の別プロセス)が、本セッションの把握
  していないタイミングで追加のApp IDを作成していた可能性は否定できない(ただし、今回見つかった
  11件の`.mobileprovision`は全て`local.harness.*`という本ハーネス由来の命名規則に一致しており、
  他プロセス由来のものが別途存在する形跡はローカルキャッシュ上には無かった)。
- 上限が本当にリセットされるタイミング(7日間の起算点、ローリングウィンドウか固定ウィンドウか)は
  確認できていない。

## 運用判断への反映(監督指示どおり)

この仮説は未確証のまま運用判断の根拠にはしない、という方針どおり、**新規bundle ID・実機installを
伴う作業は、この証拠が示す限り当面見合わせる**(監督指示で既に禁止されている)。次工程(署名/ビルド
層の診断ギャップの解消)は、この制約の影響を受けない形(実機・新規App ID不使用)で進める。
