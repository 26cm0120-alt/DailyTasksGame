# 個別リセット追加前の移行テスト用ストア

`TaskResetLegacy.sqlite` はコミット `789d0d2` の Game・TaskItem・CompletionRecord・ModelValues から、モジュール名 DailyTasksGame、macOSのSwiftDataで作成したストア。個別リセット属性は含まない。実ユーザーのデータは含めていない。

ゲーム1件（日次4:30、週次水曜6:15）、デイリー・ウィークリー各1件、各タスクの完了記録1件（periodKeyは2026-11-29、completedAtはUnix時刻1800000000）を保存した。旧プロセスの終了後、WALが空であることを確認して本体のみ収録した。

`TaskResetTests.legacyStoreMigratesWithUnsetOverridesAndPreservesData` が一時領域へコピーし、現行スキーマで開いて軽量移行・設定未指定・既存データと関連の保持を検証する。バンドル内の原本には書き込まない。
