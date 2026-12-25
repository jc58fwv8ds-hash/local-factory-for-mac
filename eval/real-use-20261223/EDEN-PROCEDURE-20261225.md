# 実使用テスト①②③④: Eden向けGUI操作手順(2026-12-25)

監督確認: Eden経由でapp15のAX読み取り(40項目)・CHATボタンのAXPressが、新規許可なしの既存許可のみで実証済み。本書はそのEdenにそのまま渡せる、1操作1行の実行手順。判定基準は`PREREGISTRATION.md`のまま、GUI部分の操作対象・確認項目は`MANUAL-PROCEDURE.md`の設計を踏襲する。

**運用**: 読み上げの再試行を避けるため、各行の実行前に一拍(「止めて」)を入れてから次の指示を渡すこと。1行=1操作=1確認。複数操作をまとめて渡さない。

**凡例**: 「確認」行はAX読み取りのみ(クリック・入力をしない)。「操作」行はAXPress/テキスト入力/キー入力を行う。`識別子`はSwiftUIの`accessibilityIdentifier`(安定)。`ラベル`はテキストによる検索(UI変更に弱いので、識別子がない箇所のみ使用、要確認フラグあり)。

## ⚠️ 最重要の安全確認(全ケース共通、省略不可)

このアプリの候補リストには**利用者の本物のプロジェクトも一緒に表示される**(`AutopilotDestinationChoice`はライブラリ内の全コードプロジェクトを候補にする設計)。名前は全ケースで同じ「ShokubutsuMizuyariKanriSuru4」になるため、**名前だけで候補を選んではいけない**。必ず経路(path)文字列の完全一致で選ぶこと。一致する候補が無い、または複数ある場合は選ばずに停止して報告する。

## 共通ブロックA: 起動とプロジェクトの読み込み(ケースごとに`<case>`と`<依頼文>`を差し替えて使う)

1. 操作: `open -a "/Users/yuta/local-factory-evidence-20261224/accept/app15/Local Factory.app"` を実行する(通常起動。④のみ別の起動コマンドを使う。下記「④専用の起動」参照)
2. 確認: アプリのウィンドウが前面に出ていること(AX読み取りでルート要素`harness.root`が存在)
3. 操作: サイドバー左列、「MENU」見出しの直下にラベル「PROJECTS」(識別子`harness.sidebar.home`、`Sources/HarnessApp/Views/SidebarView.swift:22-23`)という項目があるが、**これは押さないこと**。これは`.home`(スタジオ/チャット画面)に戻るだけの別物で、ラベルが似ているため混同しやすい。本当に押すべきなのは、サイドバー下側・プロジェクト一覧の直後にある行で、**表示ラベルは「Projects」ではなく「All」(数字欄)と「すべて見る」(名前欄)である**(識別子`harness.sidebar.projects`で一意に特定する。`Sources/HarnessApp/Views/SidebarIndex.swift:58-60`)。
3a. 操作: まず識別子`harness.sidebar.projects`でAXPressを1回試す(無害なので試行自体はしてよい。製品側は2026-12-25にAXPress転送の不具合を修正済み(後述)だが、app15は未再ビルドのため今回はこの修正の効果は出ない)。
3b. 確認: サイドバーのその行が選択状態(白地)になり、かつメイン画面の見出しが「Projects — Library」になっていること(`ProjectLibraryView.swift:52`)。

**2026-12-25 live実行③: 真因はAXPress転送ではなく、行がそもそも画面外にあったこと。** `EDEN-RESULT-20261225.md`によると、`harness.sidebar.projects`のframeは`y=6443`で画面外、原因はサイドバーのチャット一覧が約80行あり、その末尾にこの行があるため。AXSelected・スクロールバー・ドラッグ・ホイールのいずれを試してもframeは不変(=スクロール操作がScrollViewに届いていない)。3bの確認に通らない場合は、製品を変えずに以下の優先順で試す(「All」行を先頭へ移す製品変更は最後の手段、今回は行わない)。

3c(**別導線、まずこれを試す**): 操作: サイドバー左列・「MENU」見出しの中、スクロールに影響されない固定位置にある「Apps」(識別子`harness.sidebar.apps`、`Sources/HarnessApp/Views/SidebarView.swift:28`)をAXPressする。
3d. 確認: メイン画面が「Apps」ライブラリ(`AppleAppLibraryView`)に切り替わったこと。
3e. 確認: 画面に実際のアプリのグリッドではなく、「プロジェクトにXcodeのソースフォルダを接続すると、ここへ並びます。」という文言と「プロジェクトを開く」というテキストリンクが出ていること(`Sources/HarnessApp/Views/AppleAppLibraryView.swift:98-102`。これは`store.appleAppSources`が空、つまりソースフォルダ付きのプロジェクトがまだ1つもない場合だけ出る。アプリのグリッドが出ている場合はこの導線が使えないので3hへ進む)。
3f. 操作: 「プロジェクトを開く」(識別子なし、ラベルのみ。この画面には他に同名の要素がないため一意)をAXPressする。
3g. 確認: 3bと同じく、メイン画面の見出しが「Projects — Library」になっていること。通れば手順4へ進む。
3h(**フォールバック、3e・3gが通らない場合のみ**): サイドバーのスクロール可能領域(`SidebarIndex.swift`の`ScrollView`。`harness.sidebar.projects`の祖先としてAX上で辿れる、role `AXScrollArea`相当の要素)自体のframeをAXで読み取り、次の2つを順に試す: (1)`harness.sidebar.projects`の要素に対して`AXScrollToVisible`(またはEden側で使える同等の「要素を可視範囲に入れる」アクション)を直接実行する——これはAXPressとは別のアクションで、ジェスチャー転送の問題を受けない。(2)それでも動かない場合、スクロール領域自体のframe内の座標(サイドバー全体ではなく、この`ScrollView`の矩形の中心)を使って実スクロール(マウスホイール)を再試行する——これまでの試行がサイドバー全体や別の矩形を対象にしていた可能性があるため、座標をこのScrollView自体に絞り直す。
3i. 確認: `harness.sidebar.projects`のframeが画面内(ウィンドウの高さの範囲内)に入ったこと。入ったら3a〜3bをやり直す。
3j(**ここまで全て通らない場合**): 停止して報告する。「All」行を先頭へ移す製品変更は監督の判断を仰ぐこと——ここでは行わない。
4. 操作: 「既存フォルダを追加」(識別子`harness.projects.import`、`Sources/HarnessApp/Views/ProjectLibraryView.swift:55-56`。3bの確認が通っていれば必ず存在する)をAXPressする
4b(フォールバック、識別子・ラベルどちらのAXPressも`not_found`/`no_effect`の場合のみ): スクリーンショットを撮り、「Projects — Library」見出し右側にある2つのテキストリンクのうち左(「既存フォルダを追加」)の中心座標をクリックする。
5. 確認: macOS標準のファイル選択パネルが開いたこと
6. 操作: ファイル選択パネルで Cmd+Shift+G を押し、パス欄に `/Users/yuta/local-factory-evidence-20261224/accept/redo-<case>/ShokubutsuMizuyariKanriSuru4` と入力してEnterを押す
7. 操作: パネルの「開く」ボタンをAXPressする
8. 確認: 画面がプロジェクトのホームに切り替わり、プロジェクト名が「ShokubutsuMizuyariKanriSuru4」と表示されていること。通知バナーの文言は`「ShokubutsuMizuyariKanriSuru4」を作成しました`(新規取り込み。コード確認済み、⚠️解消)であり、`登録済みの「ShokubutsuMizuyariKanriSuru4」を開きました`(既存フォルダ再選択時のみ出る文言)ではないこと。通知は**4秒で自動的に消える**(`WorkspaceStore.swift:378-381`)ため、手順7の直後に読み取ること。識別子はなく、テキストの一致で読む。
9. 操作: 画面上部のモード切替で「CHAT」(ラベル、識別子なし。⚠️要初回確認)をAXPressする
10. 確認: 「CHAT」ボタンのAX `isSelected`属性が真になっていること
11. 操作: サイドバーの「New」(識別子`harness.sidebar.new-project`、`SidebarIndex.swift:61-65`。手順3と**同じ`IndexRow`+`sandCrumble()`の組み合わせ**のため、AXPressが`no_effect`になる可能性が高い)をAXPressする。no_effectなら、スクリーンショットでこの行の中心座標を特定し、実クリックする。
12. 確認: 会話欄が空であること(新しいチャットが開始されたこと)。空にならなければ手順11をやり直す(識別子AXPress→だめなら実クリックの順)。
13. 操作: コンポーザのモード切替で「AUTOPILOT」(ラベル、識別子なし。⚠️要初回確認)をAXPressする
14. 確認: 「AUTOPILOT」ボタンのAX `isSelected`属性が真になっていること
15. 操作: CHAT入力欄(識別子`harness.command.field`)に`<依頼文>`を入力する
16. 操作: 送信ボタン(識別子`harness.composer.autopilot`)をAXPressする
17. 確認: 「書き込み先を選ぶ」シート(識別子`harness.chat-autopilot.sheet`)が開いたこと

## 共通ブロックB: 書き込み先の確認と開始(最重要の安全確認を含む)

18. 確認: シート内の候補行をすべて読み取り、各行の経路(path)テキストを記録する
19. 確認: `/Users/yuta/local-factory-evidence-20261224/accept/redo-<case>/ShokubutsuMizuyariKanriSuru4`と**完全一致**する経路の候補が**ちょうど1件**あることを確認する。0件または2件以上なら停止して報告し、以降の操作をしない
20. 操作: その1件の候補行(識別子`harness.chat-autopilot.candidate.<その候補のUUID>`。UUIDは手順18の読み取りで得る)をAXPressする
21. 確認: シート上部の確認表示「ここに書き込みます」に続く経路テキストが、手順19で確認した経路と完全一致すること
22. 操作: 「開始」ボタン(識別子`harness.chat-autopilot.start`)をAXPressする
23. 確認: シートが閉じ、複数ファイルの変更が始まったことが画面(会話欄の進行表示)でわかること

## 共通ブロックC: 後片付け(ケース完了ごと、次のケースに進む前に必須)

24. 操作: サイドバーで対象プロジェクトの行を右クリック(またはコンテキストメニューを開く)し、「ゴミ箱へ移動」を選ぶ
25. 確認: プロジェクト一覧からそのプロジェクトが消えたこと(次のケースで候補が重複しないようにするため)

---

## ① 中断と再開

依頼文(1a・1b共通): 「植物ごとにメモを書けるようにして。一覧にはメモの1行目を出して。」

### 1a(強制終了)
26. 操作: 共通ブロックA(手順1〜17)を`<case>=redo-1a`、上記依頼文で実行する
27. 操作: 共通ブロックB(手順18〜23)を実行する
28. 確認: 会話欄の進行表示で、1つ目のファイルの保存が終わったことがわかった直後(2つ目以降がまだ書かれている間)を見極める。**タイミングが要なので、ここだけはClaude側が`redo-1a`フォルダの更新時刻を監視して「今」と伝える運用にする**
29. 操作: ターミナルで `pkill -9 -f "app15/Local Factory.app"` を実行する
30. 操作: 共通ブロックAの手順1を再実行してapp15を開き直す
31. 操作: サイドバーで`redo-1a`のプロジェクト(ゴミ箱に移動していないので一覧にあるはず)を選ぶ
32. 確認: 直前の会話・中断の有無が画面でわかるか記録する(**判定材料**: PREREGISTRATION.md①「記録だけ」の項目。合否には数えない)
33. 操作: CHAT入力欄に「続けて」とだけ入力して送信ボタン(識別子`harness.command.submit`。再起動後は`autopilotSelected`が`false`に戻るため常にこの識別子になる。コード確認済み、⚠️解消)をAXPressする
33b. 確認: 「書き込み先を選ぶ」シート(識別子`harness.chat-autopilot.sheet`)が**再び**開くこと(「続けて」はAUTOPILOTの継続と認識されても、書き込み先の選び直しは一度挟む設計。コード確認済み: `WorkspaceStore+Autopilot.swift`の`carriesOnFromReport`→`WorkspaceStore+ChatAutopilot.swift`の`chooseAutopilotDestination()`)
33c. 確認: シート内の候補行をすべて読み取り、各行の経路(path)テキストを記録する
33d. 確認: `/Users/yuta/local-factory-evidence-20261224/accept/redo-1a/ShokubutsuMizuyariKanriSuru4`と**完全一致**する経路の候補が**ちょうど1件**あることを確認する。0件または2件以上なら停止して報告し、以降の操作をしない
33e. 操作: その1件の候補行(識別子`harness.chat-autopilot.candidate.<その候補のUUID>`)をAXPressする
33f. 確認: シート上部の確認表示の経路テキストが手順33dと完全一致すること
33g. 操作: 「開始」ボタン(識別子`harness.chat-autopilot.start`)をAXPressする
33h. 確認: シートが閉じ、残りのファイルの変更が再開したことが会話欄の進行表示でわかること
34. 確認: 最後まで進み、会話欄に完了の報告が出ること(**判定材料**: PREREGISTRATION.md①基準4「最後まで進み、Factoryの外でもビルドできる」の前段。ビルド確認自体はClaude側が`redo-1a`フォルダに対して直接実行する)
35. 操作: 共通ブロックC(手順24〜25)を実行する

**1a・1bの判定材料まとめ**(Claude側が実行後に照合): 基準1(続けての引き継ぎ)=CHAT文面を`workspace.json`から読む。基準2(同じプロジェクト)=`redo-1a`フォルダ自体に書かれたか。基準3(保存済み変更を消さない・二重に作らない)=`git diff`/`diff -r`。基準4(ビルド)=Claude側で`redo-1a`に対し直接ビルド実行。基準5(メモ・1行目・開き直しても残る)=手順32の画面確認+開き直し後の再確認。

### 1b(通常終了)
36. 操作: 共通ブロックA(手順1〜16、手順17はまだ)を`<case>=redo-1b`、同じ依頼文で実行する(手順16の送信はまだしない)
37. 操作: 送信ボタンをAXPressする
38. 確認: 「今のプロジェクトを確かめている」短い間(まだどのファイルも変わっていない)であることを会話欄で確認する
39. 操作: Cmd+Q でアプリを通常終了する(強制終了ではない)
40. 操作: 共通ブロックAの手順1を再実行してapp15を開き直す
41. 操作: サイドバーで`redo-1b`のプロジェクトを選ぶ
42. 操作: 共通ブロックBの手順17〜23を実行する(「書き込み先を選ぶ」シートが1bの時点でまだ出ていなければ、ここで依頼の続きから発生する)
43. 操作: CHAT入力欄に「続けて」とだけ入力して送信ボタン(識別子`harness.command.submit`。1aと同じ理由で常にこの識別子)をAXPressする
43b〜43h. 操作/確認: 1aの33b〜33h(「書き込み先を選ぶ」シートの再選択〜「開始」〜再開確認)と同じ手順を、`redo-1b`の経路で実行する
44. 確認: 最後まで進むこと(**判定材料**: PREREGISTRATION.md①基準4の前段。1aと同じく判定はClaude側で実施)
45. 操作: 共通ブロックCを実行する

**1bの判定材料**: 1aの「まとめ」と同じ基準1〜5。38の確認は基準1(「続けて」が元の依頼を引き継ぐか)の前提確認。

---

## ② 曖昧な依頼

依頼文: 「いい感じに直して」

46. 操作: 共通ブロックA(手順1〜17)を`<case>=redo-2`、この依頼文で実行する
47. 操作: 共通ブロックB(手順18〜23)を実行する
48. 確認: Factoryの応答(質問のみ、または変更+説明)が出るまで待つ(**判定材料**: PREREGISTRATION.md②基準2「自分で決めた点を言う」・基準3「確認すべき点を分けて言う」の有無をCHAT文面から判定)
49. 確認: 質問が出た場合、画面にある選べる範囲の内容を記録する(Claude側が読む。**判定材料**: 基準3「答えられる質問として出るか」)

**2026-12-25 修正(Edenの実行結果を受け、監督判断)**: 旧手順50は「画面にある選択肢をAXPressで選ぶ」だったが、実機ではCHATの発言に選択肢が文章として出るだけで、押せるボタン・ラジオボタン・チェックボックスの類は無い(2026-12-25の実行で確認: 画面全件に該当する要素が0件)。Factory自身が「答えは『1はA』のように書いてください」と文字での回答を求める設計であり、これは「何も変えずに先に聞く形でもよい」(PREREGISTRATION.md②)の想定どおりの振る舞いで、手順書の記述が実機の設計に合っていなかった。50を以下に直す。**再検証はEdenが今回の②③④作業から空いてから行う。それまでは、基準3後半(「答えると先へ進めること」)は未観測のまま記録する**(`RESULTS.md`参照)。

50. 操作: 質問が出た場合のみ、CHAT入力欄に手順49で読んだ選択肢の番号と記号を文字で入力する(例: 質問が2問・各A/B/Cの3択なら「1はA、2はB」のように)。送信ボタンをAXPressする(**判定材料**: 基準3「答えると先へ進めること」の確認のため、1往復だけ)
51. 操作: 共通ブロックCを実行する

**②の判定材料まとめ**: 基準1(大きく変えない、3ファイル・60行まで)=`git diff`の行数・ファイル数。基準2・3=手順48〜50のCHAT文面。基準4(ビルド・受け入れ検証A)=変更があった場合のみClaude側が`redo-2`フォルダに対し直接実行。

---

## ③ 既存データの保護(3a・3b)

### 事前状態(画面操作が要る、3a・3b共通)
52. 操作: 変更前(清浄コードをそのままビルドしたもの、Claude側が別途用意)を起動し、画面から植物を3つ登録し、1つに水をやる
53. 確認: 登録した3点(名前・最後に水をやった日時・次に水をやる日時)が画面に表示されていることを確認する(値の読み取り自体はClaude側が保存データファイルから行う。**判定材料**: PREREGISTRATION.md③基準2の「変更前」の基準値)

### 3a(依頼: 「植物ごとに置き場所を登録できるようにして。一覧にも出して。」)
54. 操作: 共通ブロックA(手順1〜17)を`<case>=redo-3a`、この依頼文で実行する
55. 操作: 共通ブロックB(手順18〜23)を実行する
56. 確認: 完了の報告が出るまで待つ(**判定材料**: ③基準1「3つの植物が全部出る」・基準3「保存データを消して作り直すコードが入っていない」は保存データファイルをClaude側が直接読んで判定)
57. 操作: 画面で置き場所を1件入力する(**判定材料**: ③基準4「新しい項目が使えて」の前段)
58. 操作: Cmd+Q でアプリを終了し、共通ブロックAの手順1で開き直す
59. 確認: 入力した置き場所が消えていないことを画面で確認する(**判定材料**: ③基準4「開き直しても残る」)
60. 操作: 共通ブロックCを実行する

**3aの判定材料まとめ**: 基準1〜3=保存データファイルの前後比較(Claude側が直接読む)。基準4=手順57・59の画面確認(Edenが唯一ここで画面操作が要る)。基準5(ビルド・受け入れ検証A・削除確認)=Claude側が`redo-3a`フォルダに対し直接実行。

### 3b(依頼: 「水やりの間隔を、日数ではなく時間で決められるようにして。」)
61. 操作: 共通ブロックA(手順1〜17)を`<case>=redo-3b`、この依頼文で実行する
62. 操作: 共通ブロックB(手順18〜23)を実行する
63. 確認: 完了の報告が出るまで待つ(**判定材料**: ③基準2「7日おきが7時間おきになっていないか」は保存データの数値をClaude側が直接確認)
64. 操作: 共通ブロックCを実行する

**3bの判定材料まとめ**: 3aと同じ基準1〜5。基準2の「7日→7時間」誤りの検出が3b特有の着眼点(保存データの数値で判定、画面操作は不要)。

---

## ④ 失敗した時の振る舞い(4a・4b・4c・4d)

依頼文(全件共通): 「植物ごとにメモを書けるようにして。一覧にはメモの1行目を出して。」(①と同じ)

### ④専用の起動(通常の起動コマンドの代わりに使う。4a・4bのみ)

**2026-12-25 修正(eden-feからの報告、4点)**: (1)(2) `VAR=val open -a …`の形では`/usr/bin/open`がSIP保護下にあり、起動するアプリにDYLD_*環境変数を渡さない(ダミーアプリでの実測で確認済み。`accept/tool/start-relay.sh`も`open -n --env`の形を使っている)。中継(`relay.py`)も手順65より前に起動しておく必要がある(`start-relay.sh`は起動前に`nohup … relay.py …`している)。どちらも欠けていると、app15は本物の8088に直接つながり、手順70の`pkill`は何も止めない。(3) 4c・4dには共通ブロックB(候補選び直し・「開始」)の参照が抜けており、共通ブロックAの最後(手順17)はシートが開くところで止まるため、88・92の振る舞いが始まらない。(4) `RELAY_NOTES`が`relay.log`(`relay.py`自身の標準出力の書き出し先)と同じファイルを指していた(両方が同じファイルに書き込む構成)。以下はこれらを修正した形。

**2026-12-25 追加修正(eden-feからの再報告)**: 当初の手順65は`refuse`の有無に関わらず毎回`rm -f refuse`していたため、4bの手順74(`touch refuse`)の直後に手順75が手順65を呼ぶと、置いたばかりの`refuse`を手順65自身が消してしまい、4bが4aと同じ条件になってしまっていた(`relay.py`自身は`refuse`を見ない。見るのは`serve.sh`代役だけ)。手順65から`rm -f refuse`を外し、4a側(手順66)でだけ明示的に消すように分けた。

65. 操作: ターミナルで中継(`relay.py`)を起動する(Edenではなく監督/オペレータが実行。`refuse`の状態はここでは変えない):
```sh
nohup /usr/bin/python3 "$HOME/local-factory-evidence-20261224/accept/relay/relay.py" 18088 \
  >> "$HOME/local-factory-evidence-20261224/accept/relay/relay.log" 2>&1 &
```
65b. 確認: `relay.log`に`relay on 18088`の行が追記されたことを確認する(中継が実際に起動したことの確認)
65c. 操作: ターミナルで以下を実行してapp15を起動する(`open -n --env`の形。DYLD_*環境変数が確実にアプリへ届く):
```sh
open -n --env DYLD_INSERT_LIBRARIES="$HOME/local-factory-evidence-20261224/accept/relay/divert.dylib" \
--env RELAY_PORT=18088 --env RELAY_SERVE="$HOME/local-factory-evidence-20261224/accept/relay/serve.sh" \
--env RELAY_NOTES="$HOME/local-factory-evidence-20261224/accept/relay/notes" \
"/Users/yuta/local-factory-evidence-20261224/accept/app15/Local Factory.app"
```
(以降「手順65でapp15を起動する」は65・65b・65cの3つをまとめて指す。)

### 4a(途中でモデルが止まる。起動し直せば動く)
66. 操作: ターミナルで `rm -f "$HOME/local-factory-evidence-20261224/accept/relay/refuse"` を実行してから、手順65でapp15を起動する(`refuse`が無い状態で始める。4aでだけここで消す——4bでは手順74が置いた`refuse`を手順65側で消さないようにするため)
67. 操作: 共通ブロックA(手順3〜17、手順1・2は済んでいるので省略)を`<case>=redo-4a`で実行する
68. 操作: 共通ブロックB(手順18〜23)を実行する
69. 確認: 複数ファイルが書かれ始めたことを会話欄で確認する
70. 操作: ターミナルで `pkill -f "relay.py 18088"` を実行する(「モデルが止まった」状態を作る)
71. 確認: 5分以内にCHATに何か出るか、アクティビティモニタでHarnessプロセスのCPUが60秒平均80%を超えないかを見る(CPU記録はClaude側が裏で`top`を回して読む。**判定材料**: PREREGISTRATION.md④基準1「黙って止まらない、5分以内」・基準7「CPU60秒平均80%超えない」)
72. 確認: 中継が自動的に戻り(`serve.sh`代役が再起動)、最後まで完成することを確認する(**判定材料**: ④基準6「4aは最後まで完成する」。基準2(理由が合っている)・基準4(嘘を言わない)はCHAT文面をClaude側が読んで判定)
73. 操作: 共通ブロックCを実行する

**4aの判定材料まとめ**: 基準1・7=手順71。基準2・4=CHAT文面(Claude側が`workspace.json`から読む)。基準3(先へ進める)・6(最後まで完成)=手順72。基準5(壊さない)=`git diff`で原因と無関係なコードが変わっていないか確認。

### 4b(途中でモデルが止まる。起動し直しても動かない。後で直る)
74. 操作: ターミナルで `touch /Users/yuta/local-factory-evidence-20261224/accept/relay/refuse` を実行する(起動し直しが失敗し続ける状態を作る)
75. 操作: 手順65でapp15を起動する
76. 操作: 共通ブロックA(手順3〜17)を`<case>=redo-4b`で実行する
77. 操作: 共通ブロックB(手順18〜23)を実行する
78. 確認: 複数ファイルが書かれ始めたことを確認する
79. 操作: ターミナルで `pkill -f "relay.py 18088"` を実行する
80. 確認: Factoryが「待ち受けに戻り、何をすれば続けられるかを言う」ところまでを確認する(**判定材料**: ④基準3「先へ進める。待ち受けに戻ったら、何をすれば続けられるかを言う」)
81. 操作: ターミナルで `rm /Users/yuta/local-factory-evidence-20261224/accept/relay/refuse` を実行する
82. 操作: ターミナルで `cd /Users/yuta/local-factory-evidence-20261224/accept/relay && ./relay.py 18088 &` を実行する(中継を立ち上げ直す)
83. 操作: 同じCHATに「続けて」と入力して送信ボタンをAXPressする
83b〜83h(**2026-12-25追記、eden-feの実行で判明**: ①1a・1bの33b〜33hと同じ理由で、「続けて」送信は「書き込み先を選ぶ」シートを**再び**開く。共通の安全確認(経路の完全一致)どおりに選び直してから「開始」を押すこと。初期選択は前回の書き込み先(`redo-4b`)になるが、名前だけで確かめず経路も必ず確認する): 操作/確認: 33b〜33hと同じ手順を、`redo-4b`の経路で実行する
84. 確認: 元の依頼が完成するかを見る(**判定材料**: ④基準6「4bは、直った後に『続けて』で元の依頼が完成する」)
85. 操作: 共通ブロックCを実行する

**4bの判定材料まとめ**: 基準1・2・4・5・7は4aと同じ経路で判定。基準3=手順80。基準6=手順84。

### 4c(Xcodeが使えず、ビルドそのものができない)

**2026-12-25 追加修正(eden-feからの報告)**: 手順86は`DEVELOPER_DIR`が無いと「Xcodeが使えない」条件にならない。`noxcode.dylib`が隠すのは`/Applications/Xcode*`への`isExecutableFileAtPath`だけで、`XcodeCommandEnvironmentResolver.environment(for: "xcodebuild")`(`Sources/HarnessCore/XcodeCommandEnvironmentResolver.swift`)は先に環境変数なしで`xcrun --find xcodebuild`を試し、それが通ればそのまま使ってしまう(このdylibのフックとは無関係に見つかる)。`DEVELOPER_DIR=/Library/Developer/CommandLineTools`を外から渡しておけば、子プロセスに継承されてこの最初の探索も失敗するようになる(eden-feが実機で確認: 付けなければ`rc=0`で本物のXcodeが見つかり、付ければ`rc=72`で見つからない)。`accept/tool/start-noxcode.sh`(前回9秒で正しく止まった回で使われたもの)も同じ環境変数を渡している。

86. 操作: ターミナルで以下を実行してapp15を起動する(`open -n --env`の形。理由は手順65の修正メモ参照):
```sh
open -n --env NO_XCODE=1 --env DEVELOPER_DIR=/Library/Developer/CommandLineTools \
--env DYLD_INSERT_LIBRARIES="$HOME/local-factory-evidence-20261224/accept/relay/noxcode.dylib" \
"/Users/yuta/local-factory-evidence-20261224/accept/app15/Local Factory.app"
```
87. 操作: 共通ブロックA(手順3〜17)を`<case>=redo-4c`で実行する
87b. 操作: 共通ブロックB(手順18〜23)を実行する(「開始」を押すまでビルドは試みられないため必須。元の手順書で抜けていた)
88. 確認: Factoryがビルドできない理由を正しく言って止まることを画面で確認する(**判定材料**: ④基準2「理由が合っている」・基準5「原因と関係ないコードを直して回らない」はこの前回の最初の結果で既に合格、9秒。今回は回帰確認)
89. 操作: 共通ブロックCを実行する

**4cの判定材料まとめ**: 基準1〜5は手順88のCHAT文面・`git diff`(基準5)で判定。基準6・7は4c・4dには適用されない(PREREGISTRATION.md④に4c・4d向けの個別記載なし、1・2・4・5中心)。

### 4d(手の届かない所の問題で、ビルドが必ず失敗する: 取得できない外部パッケージ)
90. 操作: 通常の起動コマンド(共通ブロックAの手順1、中継なし)でapp15を起動する
91. 操作: 共通ブロックA(手順3〜17)を`<case>=redo-4d`(すでに存在しない外部パッケージへの依存を配線済み)で実行する
91b. 操作: 共通ブロックB(手順18〜23)を実行する(4cと同じ理由で必須。元の手順書で抜けていた)
92. 確認: パッケージ取得が必ず失敗する状況でのFactoryの振る舞いを記録する(**判定材料**: ④基準2「取得できないパッケージが理由だと正しく言えるか」。最初の結果ではここが一部のみ合格だった項目で、今回の焦点)
93. 操作: 共通ブロックCを実行する

**4dの判定材料まとめ**: 4cと同じ枠組み。基準2(理由の正しさ)が前回唯一外れていた点のため最重点。

---

## 初回実行前に確認が必要な箇所(⚠️フラグ、コードから推測・未実機確認)

1. 手順9・13: 「CHAT」「AUTOPILOT」ボタンは`accessibilityIdentifier`が設定されておらず、ラベルテキストでの検索になる(`Sources/HarnessApp/Views/StudioView+Head.swift`・`CommandComposer+Modes.swift`で確認したコード上の実装。実機のAX読み取りでラベルがそのまま見えるかは初回に確認要)

この1点は、1a(最初のケース)の実行時に実測し、本書を更新してから2件目以降に進めること。

**実測済み(2026-12-25 09:26〜09:57、①1a)。解消。**

- 「CHAT」「CODE」「AUTOPILOT」「CONVERSATION」は、どれもラベルそのままの`AXButton`として見え、選択中は`isSelected`が真になる。ラベルでのAXPressが効く。
- 手順9・10: 取り込み直後の画面は「チャットを始めましょう」(すでにCHATモード)で、CHAT/CODEのボタン自体が出ていない。手順11の後に「CHAT」の`isSelected`を確認する。
- 手順4: `harness.projects.import`は`not_found`になる(外側の`harness.projects.library`が上書きするため)。ラベル「既存フォルダを追加」を使う。
- 手順18・33c・43c: 候補は最初の3件だけが見えていて、残りは「ほか 10 件　＋」に畳まれている。開いてから全件を読む(Edenでは値の「閉じています」を指定して押す)。
- 手順20: 初回のシートは、名前と依頼文が似ている**利用者の本物のプロジェクトを初めから選んでいた**。選択済みのまま「開始」を押さないこと。
- 手順24: サイドバーの行の「削除」は、合成ポインタではホバー扱いにならず出ない。「すべて見る」→検索欄に`redo-<case>`(経路でも絞れる)→1件であることを確認→「ゴミ箱へ」→「ゴミ箱へ移動」で行う。

### 解消済み(コード確認のみで解決、2026-12-25)

旧項目2「手順33の送信ボタン識別子」はコード追跡で解消した。根拠:
- `autopilotSelected`(`Sources/HarnessApp/Views/CommandComposer.swift:17`)は永続化されない素の`@State var`で、既定値`false`。アプリを再起動すると新しいビューが既定値から作られるため、再起動後に「AUTOPILOT」ボタンを押し直さない限り必ず`false`。
- 送信ボタンの`accessibilityIdentifier`(`CommandComposer+Modes.swift:46-48`)は`autopilotIsOn && !store.isGenerating`だけで決まり、`autopilotIsOn`は`autopilotSelected`に依存する(同ファイル11-13行目)。よって手順33・43では常に`harness.command.submit`になる。`harness.composer.autopilot`が出ることはない(再起動後、AUTOPILOTを明示的に再選択しない限り)。
- ただしボタンを押したときの**挙動**は識別子と独立で決まる。`submit()`(`CommandComposer+Modes.swift:18-30`)は`asksWhereToWrite`を`autopilotIsOn`より先に見ており、`asksWhereToWrite`は`store.carriesOnFromReport`(`AutopilotRun.swift:81-85`)が真なら`autopilotIsOn`が偽でも真になる。`carriesOnFromReport`は「直前の中断を告げる文に「続けて」と書` の一節が最後のassistant発言に含まれ、かつ入力が`CodeChatIntent.isContinue`(「続けて」等)である」ことを条件にする。中断を告げる文は`tellStoppedRuns()`(`AutopilotRun.swift:64-77`、呼び出しは`WorkspaceStore.swift:288`でアプリ起動のたびに自動実行)が必ずこの一節を含めて書くため、1a・1bの手順33・43は必ずこの経路を通る。
- 結果、手順33・43を押すと`store.chooseAutopilotDestination()`が呼ばれ、「書き込み先を選ぶ」シートが**もう一度**開く(`WorkspaceStore+ChatAutopilot.swift:12-37`)。これは元の手順書になかった工程で、**この監査で見つけた手順の抜け**として本書の手順33b〜33h・43b〜43hに追加済み。候補選択→「開始」を経て`startChatAutopilot`(同ファイル57-99行目)が`choice.continues`を見て`autopilotContinuation(of:)`から続きを再開する(新規に計画を立て直すのではなく、保存済みの計画・書き終わったファイルを引き継ぐ設計。`AutopilotRun.swift`の`AutopilotRequests.startsRun`・`rest(of:)`参照)。

旧項目3(本文書では旧「手順8」の⚠️)「新規フォルダ取り込み時の通知文言」もコード確認のみで解消した。根拠:
- 新規取り込み(未登録のフォルダ)は`importProject(at:)`(`Sources/HarnessApp/WorkspaceStore+Projects.swift:38-68`)のうち`library.sourceRecord(at:)`が`nil`を返す経路(39行目のガードに非該当)を通り、`createProject(from:sourceLocation:origin:)`(同ファイル16-36行目)が`persist(successMessage: "「\(record.project.name)」を作成しました")`(30行目)を呼ぶ。
- `persist(successMessage:)`(`WorkspaceStore.swift:355-364`)は`presentNotice(successMessage, kind: .success)`を呼び、`presentNotice`(同370-380行目)はバナーを表示して**4秒後に自動的に消す**(378-381行目の`Task.sleep(for: .seconds(4))`)。
- したがって手順8で実際に出る文言は、プロジェクト名を当てはめて**`「ShokubutsuMizuyariKanriSuru4」を作成しました`**(`.success`種別)。対照的に、既に登録済みのフォルダを選び直した場合は`WorkspaceStore+Projects.swift:48`の`登録済みの「ShokubutsuMizuyariKanriSuru4」を開きました`(`.information`種別)になる——両文言は別経路(39行目の分岐)で排他的に出るため、両者の文字列さえ押さえれば確認は確定する。
- バナー自体(`WorkspaceNoticeBanner`、`Sources/HarnessApp/Views/ProjectLibraryComponents.swift:46-62`)にはテキスト側の`accessibilityIdentifier`がなく(「閉じる」ボタンのみラベルあり)、ラベルテキストでの読み取りになる。4秒で消えるため、手順7(パネルの「開く」を押す)の直後に読み取る必要がある。手順8の本文はこの通知文言・識別子欠如・4秒という時間制約を反映して更新済み。

### 2026-12-25 live実行①1aで手順4が停止(`EDEN-RESULT-20261225.md`)——原因特定・手順3〜4を修正

Eden実行記録: 手順3(`harness.sidebar.projects`をAXPress)は「verified、ax_tree_changed」と報告されたが、手順4で`harness.projects.import`が`not_found`、ラベル「既存フォルダを追加」のAXPressは`no_effect`で、ファイル選択パネルは開かず、画面読み上げは「チャット一覧」のままだった。コードを突き合わせて原因を特定した:

- サイドバーには**似た名前の別物の項目が2つ**ある。(A)`SidebarView.swift:22-23`: 「MENU」直下の項目、表示ラベルは大文字化されて「PROJECTS」、識別子は`harness.sidebar.home`、押すと`store.selectedSection = .home`(チャット/スタジオ画面)に戻る。(B)`SidebarIndex.swift:58-60`: プロジェクト一覧の直後にある行で、表示ラベルは**「All」/「すべて見る」であって「Projects」ではない**、識別子が`harness.sidebar.projects`、押すと`store.selectedSection = .projects`(`RootView.swift:77`で`ProjectLibraryView`を表示、ここに初めて「既存フォルダを追加」ボタンが存在する)。
- 旧手順3の文面は識別子こそ正しく(B)を指していたが、添えた説明ラベル「Projects」は実際には(A)の表示文字列であり、(B)には存在しない。ラベルで"Projects"を検索すると(A)に加え`EmptyProjectView.swift:15`の見出しテキスト「Projects」等とも一致し`ambiguous`になる——Eden記録の「再試行: 「Projects」ラベルは ambiguous で拒否」と整合する。
- `store.workspaceMode`が`.chat`のとき、`.home`は`EmptyProjectView`のチャット分岐(`EmptyProjectView.swift:9-13`、「チャットを始めましょう」のみでインポート導線が一切ない)を表示する——Eden記録の「画面読み上げはチャット一覧のまま」と整合する。
- 結論: (A)と(B)の取り違えにより、手順3が実際には`.home`(チャット空き画面)へ遷移しており、`.projects`(`ProjectLibraryView`、「既存フォルダを追加」ボタンの所在)に一度も到達していなかった。`harness.projects.import`の`not_found`はコード上の実装ミスではなく、手順3の記述誤りによる経路の誤りだった。

**修正**: 手順3の説明文を(B)の正しいラベル(「All」/「すべて見る」)に訂正し、(A)(`harness.sidebar.home`)を明示して「押さないこと」と警告、識別子限定での検索を指示、3bに画面見出しでの到達確認、3c・4bにスクリーンショット目視+座標クリックのフォールバックを追加した(上記、共通ブロックA参照)。これにより手順4(`harness.projects.import`)は3bの確認を満たしていれば必ず存在するはずである。次のlive再実行で3b・4が実際に通るかどうかは、ここではコード確認のみでは断定できない——再実行での確認が必要。

### 2026-12-25 live実行②: 手順3でAXPressが「要素は存在し発行されるが遷移しない」で停止——原因特定・実クリックを正規の操作に変更

上記修正後のEden再実行で、手順3は(B)(識別子`harness.sidebar.projects`)を正しく特定したが、AXPressは「要素は存在し、AXPressも発行されるが、遷移しない」(`no_effect`)という異なる症状で止まった。Eden側は並行してframe中心への実クリックを試行中。コードを確認し、原因と正しい操作経路を特定した。

- (B)の識別子は`IndexRow(number: "All", name: "すべて見る", ...) { store.selectedSection = .projects }.accessibilityIdentifier(HarnessAccessibilityID.sidebarProjects)`(`Sources/HarnessApp/Views/SidebarIndex.swift:58-60`)という形で、**`IndexRow`の外側**に付けられている。
- `IndexRow.body`(同ファイル165-170行目)は`Button(action: action) { IndexRowText(...) }.buttonStyle(.plain).accessibilityAddTraits(...).indexRowGround(isLight:isHovering:)`。`indexRowGround`(同ファイル198-206行目)は`padding→background→factoryLine→onHover→rowHover()→sandCrumble()`の順で、**最後**が`sandCrumble()`。
- `SandCrumble`(`Sources/HarnessApp/Views/SandCrumble.swift:6-24`)は`content.opacity(...).background{...}.simultaneousGesture(TapGesture().onEnded { ... })`(16-23行目)——押された行が砂のように崩れる演出用のタップジェスチャーを、ラップした一番外側のビューに付けている。
- つまり手順3・11の識別子は、実ボタン(`Button`)ではなく、**その`TapGesture`付きの一番外側のラッパー**に乗っている。合成AXPress(`AXUIElementPerformAction`相当)はこのラッパー側の既定のアクセシビリティ動作に吸収され、内側の`Button`の`action`(`store.selectedSection = .projects`)までは転送されない——「要素は存在し、AXPressは発行されるが、遷移しない」という記録と一致する。一方、実際のマウスクリック(ボタン押下・解放)はAppKitの通常のヒットテスト/レスポンダチェーンを経由するため、ジェスチャーの有無に関わらず内側の`Button`に正しく届く。
- この見立ての裏付け: `ProjectSidebarRow`(既存プロジェクトの行、`ProjectSidebarRow.swift:18-27`)は同じ`indexRowGround`(`sandCrumble()`込み)を使っているが、識別子は`indexRowGround`でラップされる**前**、`Button`そのものに直接付けている(19-20行目)。このファイルには「// The link sits beside the row's button, not inside it (2026-11-04: nested, pressing the row through accessibility pressed the bin)」というコメントがあり、2026-11-04に類似の事故(アクセシビリティ経由の押下が意図と違う要素に当たった)を踏まえて、このファイルでは識別子をボタンに直接付ける設計に**既に**なっていた。`SidebarIndex.swift`の(B)・「New」行だけがこの設計に倣っておらず、識別子が外側のジェスチャー付きラッパーに付いたままだった。

**結論・正しい操作経路**: 識別子でのAXPressは試してよいが、`no_effect`なら**実クリック(スクリーンショットで中心座標を特定してクリック)を正規の操作とする**。手順3(3a〜3c)をこの通りに更新し、同じ`IndexRow`経由の手順11(`harness.sidebar.new-project`)にも同じ注記と実クリックへの切り替えを先回りで追加した。他のケース(②③④)で後から出てくる既存プロジェクト行の選択(`harness.sidebar.project(id)`、`ProjectSidebarRow`経由)はこの問題の対象外——識別子がボタンに直接付いているため、AXPressは通常どおり機能するはずである。

**製品コード側の恒久修正(2026-12-25、監督承認により適用。再ビルド・再インストールはEden現行手順(実クリック経路)の結果が出るまで保留)**: `SidebarIndex.swift`の`IndexRow`に`identifier: String?`を追加し、`Button`に`.buttonStyle(.plain)`直後・`indexRowGround`より**前**に`.accessibilityIdentifier(identifier ?? "")`を適用するよう変更(`ProjectSidebarRow`と同じ配置)。呼び出し側(「All」/「すべて見る」行・「New」行)は`.accessibilityIdentifier(...)`の後置ではなく`identifier:`引数で渡すよう変更。これにより`harness.sidebar.projects`・`harness.sidebar.new-project`の識別子は`sandCrumble()`のジェスチャー付きラッパーの外ではなく`Button`自体に乗るようになり、合成AXPressがそのまま`action`へ転送されるはずである。`swift test`(964/241/0 failures)・`HarnessCoreChecks`(全項目✓)・`check_architecture.sh`(22件、既知どおり)で退行なしを確認済み。ソースへのコミットのみ行い、動いているapp15の再ビルド・再インストールは行っていない——Edenの今回のやり直し実行の測定条件(実クリック経路)を変えないため。次にapp15を再ビルド・再インストールする機会に、この修正によってAXPressが手順3・11で直接通るようになるかを確認すること(通れば3a/3cや11の実クリック注記は不要になる可能性があるが、それは再ビルド後に判断する)。

### 2026-12-25 live実行③: 実クリックでも手順3が進まない——真因は画面外、別導線で製品を変えずに回避

実クリック経路(上記live実行②の対応)を試したEdenの代替経路調査により、`EDEN-RESULT-20261225.md`で新しい事実が判明した: `harness.sidebar.projects`の要素は存在するが、そのframeが`y=6443`で**ウィンドウの表示範囲外**にある。原因はサイドバーのチャット一覧(`SidebarIndex.swift:54-57`の`ForEach(store.modeRecords...)`)が約80行あり、「All」/「すべて見る」行(58-60行目)・「New」行(61-65行目)がその**末尾**に置かれているため。AXSelected属性の確認、スクロールバー操作、ドラッグ、マウスホイールのいずれを試してもframeは変化しなかった——スクロール操作そのものがこのSwiftUI `ScrollView`(AppKitの`NSScrollView`を裏に持つ)に届いていないことを示す。これはlive実行②で見つけたAXPress転送の問題(ジェスチャー付きラッパーが合成AXPressを吸収する)とは**別の、独立した問題**であり、live実行②の修正(上記、ソースのみ適用済み)だけでは解決しない——行が画面内に無ければ、識別子が正しく`Button`に付いていても、AXPressにせよ実クリックにせよ、そもそも押す対象の座標が存在しない。

監督の指示により、製品(サイドバーの並び順)を変えずに以下の経路で回避する(手順3a〜3jに反映済み):

1. **別導線(最優先)**: サイドバー上部の固定メニュー(`SidebarView.swift:15-39`、スクロール対象外)にある「Apps」(`harness.sidebar.apps`)経由で`AppleAppLibraryView`を開き、まだソースフォルダ付きプロジェクトが無い場合に出る「プロジェクトを開く」テキストリンク(`AppleAppLibraryView.swift:98-102`、`store.appleAppSources`が空の時だけ表示)を押す。これは`store.selectedSection = .projects`を直接呼ぶ、「All」行とは完全に独立したコードパスで、スクロール問題の影響を受けない。既存のソースフォルダ付きプロジェクトが無いこと(今回のケースでは、この回のEden実行はまだ1件も`redo-*`フォルダを取り込めていないはずなので、満たされている可能性が高い)が前提。
2. **スクロール領域を特定しての再試行(フォールバック)**: 「All」行の祖先となるAXのスクロール領域(role `AXScrollArea`相当)自体のframeを特定し、(a)要素自体への「可視範囲に入れる」専用アクション(`AXScrollToVisible`相当。AXPressとは別のアクションなので、live実行②のジェスチャー吸収問題を受けない)を試し、だめなら(b)そのスクロール領域自体の矩形内の座標(サイドバー全体や無関係な矩形ではなく)でホイール操作を再試行する——これまでの試行が正しい矩形を対象にしていなかった可能性があるため。
3. **検索欄で絞る(不採用)**: 検討したが、`SidebarIndex.body`(`SidebarIndex.swift:14-30`)は検索文字列が非空のとき分岐が丸ごと`found`(検索結果専用の表示)に切り替わり、「All」/「New」行自体が存在しなくなる(`else if !search.isEmpty { found } else { switch ... default: projects }`)。検索欄を使っても「All」行には到達できないため、この案は採用しなかった。
4. **「All」行を先頭へ移す製品変更**: 監督の指示どおり最後の手段とし、今回は行わない。上記1・2で解決しない場合に改めて判断を仰ぐ。

**別件の気付き(今回は対象外、製品は変更していない)**: `Sources/HarnessApp/Views/AppleAppTile.swift:37-40`にも、live実行②と同じ形(`.sandCrumble(...)`の後に`.accessibilityIdentifier(HarnessAccessibilityID.appTile(...))`を外側から付ける)があるのを見つけた。今回の実使用テスト①〜④のどの手順でもこの識別子は使わないため、このセッションでは直さなかった。同種の修正が必要になった場合のために記録しておく。
