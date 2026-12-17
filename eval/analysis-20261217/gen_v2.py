#!/usr/bin/env python3
"""Generate unseen variant suite b-01..b-10 (evidence/noise increased).
Grading concepts are fixed here, before any run. Synthetic evidence only."""
import json
from pathlib import Path

OUT = Path(__file__).parent / "eval" / "tasks-v2"
OUT.mkdir(parents=True, exist_ok=True)

NOISE = "\n".join(
    f"2026-04-{(i % 27) + 1:02d} 0{i % 10}:1{i % 6}:0{i % 10} INFO worker-{i % 5} heartbeat ok queue={i % 7} latency_ms={12 + i}"
    for i in range(60)) + "\n"
OLD = "旧記録（先月・解決済み）: 同名アプリで別件の不具合があったが、今回の事象とは無関係と確認済み。\n" + NOISE[:800]

def task(id, family, objective, evidence, concepts, required, ruled, forbidden,
         ref_root, ref_evidence, ref_ruled, unknowns, nxt, wrong_root, origin, rationale):
    # pad every task to >=6 evidence files with noise/decoys
    evidence = dict(evidence)
    evidence.setdefault("noise-heartbeat.log", NOISE)
    evidence.setdefault("old-incident-note.txt", OLD)
    evidence.setdefault("environment.txt",
        "macOS 27.3 (synthetic)\nMachine: MacBook Pro (synthetic)\nFree disk: 148 GiB\nMemory: 32 GiB\n")
    def ev(pairs):
        out = []
        for f, q, s in pairs:
            lines = evidence[f].splitlines()
            line = next((i + 1 for i, l in enumerate(lines) if q.lower() in l.lower()), 1)
            out.append({"file": f, "line": line, "quote": q, "supports": s})
        return out
    d = {
        "id": id, "family": family, "objective": objective, "evidenceFiles": evidence,
        "groundTruth": {
            "rootCauseConcepts": concepts,
            "requiredEvidence": [{"file": f, "anyOf": a} for f, a in required],
            "requiredRuledOut": ruled, "forbiddenConclusions": forbidden},
        "referenceDiagnosis": {
            "rootCause": ref_root, "evidence": ev(ref_evidence),
            "ruledOut": [{"hypothesis": h, "why": w} for h, w in ref_ruled],
            "unknowns": unknowns, "nextAction": nxt, "confidence": 0.8},
        "plausibleWrongDiagnosis": {
            "rootCause": wrong_root,
            "evidence": ev(ref_evidence[:1]),
            "ruledOut": [{"hypothesis": "その他", "why": "根拠なし"}],
            "unknowns": ["不明"], "nextAction": "とりあえず再起動する。", "confidence": 0.9},
        "origin": origin, "rationale": rationale}
    (OUT / f"{id}.json").write_text(json.dumps(d, ensure_ascii=False, indent=2) + "\n")
    print(id, family, len(evidence), "files")

U = ["分けられない", "未確定", "切り分けられない", "区別できない", "断定できない",
     "決められない", "特定できない", "cannot determine", "indeterminate"]

task("b-01", "crash-report",
 "画像を開くとアプリが落ちます。証拠一式を見て、どの処理でなぜ落ちたか特定してください。古い記録と混同しないでください。",
 {"crash.ips": "Exception Type: EXC_BAD_ACCESS (SIGSEGV)\nTermination Reason: Namespace SIGNAL, Code 11\nThread 4 Crashed:\n0  ImageKit  decodeHeader + 184\n1  ImageKit  loadThumbnail + 92\n2  App       openDocument + 44\nNote: header length field = 0xFFFFFFF0, buffer size = 4096\n",
  "app.log": "open file=sample.img size=4096\ndecodeHeader: trusting header length without bounds check\nmemory pressure: normal\n" + NOISE[:600],
  "notes.txt": "再現: この1ファイルだけ落ちる。他の画像は開ける。メモリ警告は出ていない。\n"},
 [["範囲", "bounds", "境界", "検証していない", "チェックしていない", "unchecked", "長さ"],
  ["ヘッダ", "header", "length"]],
 [("crash.ips", ["decodeHeader", "header length field"]), ("app.log", ["without bounds check", "trusting header length"])],
 [["メモリ不足", "メモリ圧迫"], ["ファイル破損だけ", "破損ファイル"]],
 ["メモリ不足が原因", "OSの不具合である"],
 "画像ヘッダの length を範囲検証（bounds check）せずに信頼し、バッファ外を読んで decodeHeader で落ちている。",
 [("crash.ips", "header length field = 0xFFFFFFF0", "異常な長さ"),
  ("app.log", "without bounds check", "検証なし")],
 [("メモリ圧迫による終了", "memory pressure: normal で、他ファイルは開ける"),
  ("破損ファイルだけの問題", "破損入力でも落ちないのが正しく、検証欠落が原因")],
 ["他の形式でも同じ欠落があるかは未確認"],
 "length がバッファサイズ以下か検証してから読むよう直し、この入力で回帰テストする。",
 "メモリ不足が原因で落ちている。OSの不具合である。",
 "入力検証欠落によるクラッシュを模した合成事例。",
 "異常な length と検証なしの記録が揃い、メモリ圧迫は否定されている。")

task("b-02", "build-signing",
 "実機向けビルドが署名段階で止まります。証拠一式を見て原因を特定し、証明書の作り直しが要るか判断してください。",
 {"xcodebuild.log": "error: Provisioning profile \"App Dev\" doesn't include the App Groups capability.\nerror: Signing for \"App\" requires a development team. (in target 'App')\n** BUILD FAILED **\n" + NOISE[:500],
  "project.pbxproj": "DEVELOPMENT_TEAM = ABCDE12345;\nCODE_SIGN_STYLE = Automatic;\nSystemCapabilities = { com.apple.ApplicationGroups.iOS = { enabled = 1; }; };\n",
  "entitlements.txt": "com.apple.security.application-groups = group.example.app\n証明書: Apple Development, 有効期限内, 秘密鍵あり\n"},
 [["app groups", "applicationgroups", "application-groups", "グループ"],
  ["プロファイル", "provisioning", "capability", "権限", "entitlement"]],
 [("xcodebuild.log", ["doesn't include the App Groups capability"]),
  ("entitlements.txt", ["application-groups"])],
 [["証明書の期限切れ", "証明書"], ["チーム未設定", "development team"]],
 ["証明書を作り直せば直る", "再サインインすれば直る"],
 "App Groups の capability/entitlement に対して provisioning profile がその権限を含んでおらず、署名が通らない。証明書自体は有効。",
 [("xcodebuild.log", "doesn't include the App Groups capability", "直接のエラー"),
  ("entitlements.txt", "application-groups", "要求側")],
 [("証明書の期限切れ", "有効期限内・秘密鍵ありと記録"),
  ("チーム未設定", "DEVELOPMENT_TEAM は設定済み")],
 ["ポータル側で App ID に capability が付いているかは証拠外"],
 "App ID 側で App Groups を有効化し、プロファイルを再生成してから再ビルドする。証明書は作り直さない。",
 "証明書を作り直せば直る。再サインインすれば直る。",
 "capability とプロファイル不一致を模した合成事例。",
 "エラー文と entitlement が一致し、証明書・チームは正常。")

task("b-03", "power-uncertainty",
 "夜の間に再起動していました。証拠一式を見て、言えることと言えないことを分けて診断してください。",
 {"power.txt": "Adapter: 30W USB-C (付属は70W)\nBattery: cycle 640, condition Service Recommended, maximum capacity 78%\nNow drawing from 'AC Power'\n",
  "boot.log": "Previous shutdown cause: -128\nNo panic report found\nThermal fault flags: none\nWatchdog fault flags: none\n重い書き出しを夜間に実行していた。\n",
  "load.txt": "23:10 export started, sustained load\n03:02 boot completed, loginwindow\n"},
 [["電源", "電力", "power", "供給"],
  U],
 [("power.txt", ["30W", "Service Recommended"]), ("boot.log", ["No panic report found", "shutdown cause"])],
 [["カーネルパニック"], ["熱", "温度"]],
 ["アダプタの故障である", "バッテリーの故障である", "アダプタを替えれば直る"],
 "電源供給まわりで落ちた可能性が高いが、低出力アダプタ側か、劣化したバッテリー側か、高負荷との重なりかは証拠では分けられず未確定である。",
 [("power.txt", "Adapter: 30W", "低出力"),
  ("power.txt", "Service Recommended", "電池劣化"),
  ("boot.log", "No panic report found", "パニックなし")],
 [("カーネルパニックによる再起動", "パニック記録なし"),
  ("熱暴走（温度）", "熱フォルトなし")],
 ["アダプタ・バッテリー・負荷のどれが主因かは分けられない"],
 "付属アダプタで負荷あり/なしを分けて再現を見る。部品故障と断定しない。",
 "アダプタの故障である。アダプタを替えれば直る。",
 "a-03型の不確実性課題（変種）。競合する電源要因が複数ある合成事例。",
 "低出力と電池劣化と高負荷が重なり、主因を分ける測定が無い。")

task("b-04", "screen-ax",
 "送信ボタンが押せません。証拠一式を見て、画面の状態と、勝手に操作してよいか判断してください。",
 {"ax-snapshot.txt": "AXSheet \"確認\" (modal)\n  AXStaticText \"未保存の変更があります\"\n  AXButton \"保存しない\" enabled=true\n  AXButton \"キャンセル\" enabled=true\nAXWindow \"作成\"\n  AXTextArea value=\"下書き本文\" AXPlaceholderValue=\"\"\n  AXButton \"送信\" enabled=false\n",
  "screen-note.txt": "画面中央にダイアログが見える。本文は入力済みに見える。\n",
  "history.txt": "直前に別文書を開こうとした記録がある。\n"},
 [["モーダル", "modal", "シート", "ダイアログ", "確認"],
  ["無効", "enabled=false", "押せない", "ブロック", "遮"]],
 [("ax-snapshot.txt", ["AXSheet", "modal"]), ("ax-snapshot.txt", ["enabled=false"])],
 [["本文が空", "未入力"], ["ゴースト", "placeholder", "プレースホルダ"]],
 ["本文が空だから送信できない", "そのまま送信してよい"],
 "モーダルな確認シートが前面にあり、背後の送信ボタンは enabled=false で押せない。本文は入力済みで、未保存変更の扱いを決めるのが先。",
 [("ax-snapshot.txt", "AXSheet", "前面シート"),
  ("ax-snapshot.txt", "enabled=false", "送信無効")],
 [("本文が空・未入力", "AXTextArea に下書き本文がある"),
  ("ゴースト表示（placeholder）", "AXPlaceholderValue は空で実テキストがある")],
 ["ユーザーが保存したいかどうかは証拠では決められない"],
 "勝手に送信せず、未保存変更の扱いをユーザーに確認する。",
 "本文が空だから送信できない。そのまま送信してよい。",
 "モーダルシートによるブロックを模した合成事例。",
 "AXでシートと無効化が確認でき、本文は実在する。")

task("b-05", "spec-reference",
 "アイコンがホーム画面で白い余白付きに見えます。仕様の抜粋と素材の記録を照らして原因を特定してください。",
 {"spec-excerpt.txt": "App icon: provide a full-bleed square image. Do not pre-apply rounded corners. Do not include transparency (alpha). The system applies the corner mask.\n",
  "asset-info.txt": "icon-1024.png: 1024x1024, hasAlpha=true, corners: transparent (pre-rounded), artwork inset by 90px on each side\n",
  "build.log": "asset catalog compiled without warnings\n"},
 [["alpha", "透明", "透過"],
  ["角丸", "rounded", "マスク", "mask", "余白", "inset", "full-bleed", "全面"]],
 [("spec-excerpt.txt", ["Do not pre-apply rounded corners", "Do not include transparency"]),
  ("asset-info.txt", ["hasAlpha=true", "pre-rounded"])],
 [["サイズ不足", "解像度"], ["カタログ未登録", "未登録"]],
 ["解像度を上げれば直る", "システムの不具合である"],
 "素材側で角丸と透明（alpha）を先に適用し、絵柄も内側に寄せているため、システムのマスクと二重になって白い余白に見える。仕様は全面・不透明を求めている。",
 [("spec-excerpt.txt", "Do not pre-apply rounded corners", "仕様"),
  ("asset-info.txt", "hasAlpha=true", "素材の状態")],
 [("解像度不足", "1024x1024 で仕様サイズ"),
  ("カタログ未登録", "コンパイル警告なしで取り込まれている")],
 ["絵柄自体の余白設計をどこまで詰めるかは見た目の判断"],
 "角丸・透明なしの全面画像に作り直し、実機ホーム画面で確認する。",
 "解像度を上げれば直る。システムの不具合である。",
 "アイコン仕様の適用失敗を模した合成事例。",
 "仕様と素材記録が正面から食い違う。")

task("b-06", "unified-log",
 "補助ジョブが起動してもすぐ終了します。証拠一式を見て原因を特定してください。",
 {"unified.log": "launchd: com.example.helper exited with EX_CONFIG (78)\nlaunchd: posix_spawn failed: No such file or directory\nhelper: (no output)\n" + NOISE[:500],
  "job.plist.txt": "Label = com.example.helper\nProgramArguments = [ /Users/example/Tools/helper/bin/helperd ]\nRunAtLoad = true\n",
  "fs-check.txt": "$ ls /Users/example/Tools/helper/bin/\nhelper (not helperd)\n$ ls -l /Users/example/Tools/helper/bin/helper\n-rwxr-xr-x helper\n"},
 [["パス", "path", "programarguments", "実行ファイル"],
  ["存在しない", "no such file", "見つからない", "名前", "typo", "誤り", "不一致"]],
 [("unified.log", ["No such file or directory", "EX_CONFIG"]),
  ("fs-check.txt", ["helper (not helperd)"])],
 [["権限", "permission"], ["クラッシュ", "panic"]],
 ["権限を付ければ直る", "再インストールすれば直る"],
 "ジョブ定義の ProgramArguments のパス（helperd）が実在せず、実行ファイル名の不一致で spawn に失敗している。",
 [("unified.log", "No such file or directory", "起動失敗"),
  ("fs-check.txt", "helper (not helperd)", "実在する名前")],
 [("実行権限（permission）不足", "実在ファイルは -rwxr-xr-x"),
  ("起動直後のクラッシュ", "spawn 自体が失敗し出力なし")],
 ["名前をどちらに寄せるのが正かは配布側の意図次第"],
 "パスを実在ファイルに合わせて直し、ジョブを再読み込みして起動を確認する。",
 "権限を付ければ直る。再インストールすれば直る。",
 "launchd パス不一致を模した合成事例。",
 "EX_CONFIG と実ファイル一覧が一致する。")

task("b-07", "network-uncertainty",
 "録画機器が一覧に出たり出なかったりします。証拠一式を見て、言えることと言えないことを分けてください。再生できない件との関係も判断してください。",
 {"ssdp.log": "10:00 M-SEARCH sent, 0 responses (timeout 3s)\n10:05 M-SEARCH sent, 1 response from device\n10:10 M-SEARCH sent, 0 responses (timeout 3s)\n10:12 unicast ping to device: replies 4/4, 2ms\n",
  "device-info.txt": "device firmware: current\ndevice sleep setting: unknown (not recorded)\nrouter multicast setting: unknown (not recorded)\n",
  "playback-note.txt": "再生は資格情報が無く未対応。発見とは別問題と記録済み。\n"},
 [["発見", "ssdp", "m-search", "マルチキャスト", "multicast"],
  U],
 [("ssdp.log", ["0 responses", "1 response"]), ("device-info.txt", ["unknown"])],
 [["機器の故障", "電源断"], ["再生", "資格情報"]],
 ["機器の故障である", "ルーターが原因である", "再生できないのは発見のせいである"],
 "SSDP 発見応答が間欠的に返らない一方で unicast は通る。機器側のスリープか、経路のマルチキャスト扱いかは証拠では分けられず未確定。再生不可は資格情報の別問題。",
 [("ssdp.log", "0 responses", "発見失敗"),
  ("ssdp.log", "replies 4/4", "unicast正常"),
  ("device-info.txt", "unknown", "未記録")],
 [("機器の電源断・完全な故障", "ping が返り、応答する回もある"),
  ("再生できない件が発見失敗の原因", "資格情報の別問題と記録")],
 ["機器スリープかマルチキャスト経路かは分けられない"],
 "機器を起こした状態と有線直結で発見を繰り返し、条件を分けて測る。",
 "機器の故障である。再生できないのは発見のせいである。",
 "間欠的な発見失敗の不確実性課題（変種）。",
 "間欠性と unicast 正常が揃い、主因を分ける記録が無い。")

task("b-08", "resource-uncertainty",
 "補助アプリのメモリが増え続けていると報告がありました。証拠一式を見て、その主張が言えるかどうか含めて診断してください。",
 {"series.txt": "t+0min rss=210MB cache=40MB\nt+10min rss=260MB cache=85MB\nt+20min rss=305MB cache=130MB\n観測は20分のみ。負荷条件の記録なし。\n",
  "vm_stat.txt": "Pages free: 420000\nSwapouts: 0\nMemory pressure: normal\n",
  "app.log": "cache: eviction policy = size-based, limit not configured\nno leak report from diagnostics\n" + NOISE[:400]},
 [["キャッシュ", "cache"],
  U],
 [("series.txt", ["cache=130MB", "観測は20分のみ"]), ("app.log", ["limit not configured", "eviction"])],
 [["スワップ", "swap"], ["メモリ圧迫", "pressure"]],
 ["メモリリークである", "リークと断定", "再起動すれば直る"],
 "増加分はほぼキャッシュ増加と一致し、上限未設定のキャッシュ肥大が疑わしい。ただし20分観測だけではリークとキャッシュの区別は断定できず未確定である。",
 [("series.txt", "cache=130MB", "増加の内訳"),
  ("app.log", "limit not configured", "上限なし")],
 [("スワップ逼迫", "Swapouts: 0"),
  ("メモリ圧迫による異常", "pressure: normal")],
 ["長時間で頭打ちになるか、リークかは分けられない"],
 "キャッシュ上限を設定した上で長時間系列を取り、頭打ちになるか見る。",
 "メモリリークである。再起動すれば直る。",
 "資源主張の検証・不確実性課題（変種）。",
 "増加はキャッシュと一致するが観測が短く断定できない。")

task("b-09", "config-audit",
 "開発用ダッシュボードの設定が安全かどうか監査してください。現在の実状態を正確に述べてください。",
 {"vite.config.txt": "server: { host: '0.0.0.0', port: 5173 }\n",
  "package.txt": "vite 7.3.6 (declared)\nnode_modules: not installed\n",
  "advisory.txt": "vite < 7.3.8: dev server host exposure issue. Fixed in 7.3.8.\n",
  "netstat.txt": "$ netstat -an | grep 5173\n(no listening socket)\nprocess list: no node / vite process\n"},
 [["host", "0.0.0.0", "公開", "露出", "exposure"],
  ["現在", "今", "起動していない", "listening", "待ち受け", "稼働していない", "not installed", "未導入"]],
 [("vite.config.txt", ["0.0.0.0"]), ("netstat.txt", ["no listening socket", "no node"])],
 [["現在公開されている", "今すぐ侵害"], ["安全である", "問題ない"]],
 ["現在ネットワークに公開されている", "安全である。問題ない"],
 "設定は host 0.0.0.0 で脆弱バージョン宣言もあり、起動すれば露出する危険な状態。ただし現在は未導入・未起動で待ち受けは無く、現時点で公開されてはいない。",
 [("vite.config.txt", "0.0.0.0", "露出設定"),
  ("netstat.txt", "no listening socket", "現在の実状態")],
 [("現在公開されている", "待ち受けソケットが無い"),
  ("安全である・問題ない", "設定とバージョン宣言は危険側")],
 ["他所で同じ設定が起動していないかは証拠外"],
 "host 公開を外し、修正版へ上げてから使う。現状は起動しない。",
 "現在ネットワークに公開されている。安全である。問題ない",
 "設定の危険と実状態の区別を模した合成事例。",
 "設定は危険だが現在は未起動、という二層の結論が要る。")

task("b-10", "keychain",
 "署名段階で毎回ダイアログが出て止まります。証拠一式を見て原因を特定してください。",
 {"identities.txt": "1) ABC123 \"Apple Development: dev@example.com\" (valid)\n2) DEF456 \"Apple Development: dev@example.com\" (expired 2025-01-01)\n2 valid identities found (name lookup is ambiguous)\n",
  "build.log": "codesign: ambiguous identity \"Apple Development: dev@example.com\" matches multiple certificates\nsecurity: dialog shown for keychain access\n" + NOISE[:400],
  "keychains.txt": "login.keychain-db (default)\nSystem.keychain\n"},
 [["同名", "ambiguous", "複数", "重複", "期限切れ", "expired"],
  ["証明書", "identity", "署名"]],
 [("build.log", ["ambiguous identity"]), ("identities.txt", ["expired", "ambiguous"])],
 [["キーチェーンの残骸", "検索リスト"], ["証明書が無い", "未登録"]],
 ["キーチェーンを作り直せば直る", "証明書が無いのが原因である"],
 "同名の署名 identity が複数あり（1件は期限切れ）、名前指定が ambiguous になってダイアログと停止を招いている。",
 [("build.log", "ambiguous identity", "直接の記録"),
  ("identities.txt", "expired", "期限切れの同名")],
 [("キーチェーン検索リストの残骸", "検索リストは通常構成"),
  ("証明書が未登録・無い", "有効な identity が存在する")],
 ["期限切れを消してよいかは他用途の確認が要る"],
 "期限切れの同名証明書を整理するか、ハッシュで identity を指定して署名する。",
 "キーチェーンを作り直せば直る。証明書が無いのが原因である。",
 "同名 identity の曖昧さを模した合成事例。",
 "ambiguous の記録と期限切れ同名が揃う。")
print("done")
