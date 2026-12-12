# 設計: 検索条件の保存・復元

要件は [requirements.md](requirements.md)、判断の経緯は [design-decisions.md](../design-decisions.md) を参照。両条件の実装を同じテストで採点できるよう、外から観測できる動作（引数・保存形式・保存パス・出力・終了コード）はこの文書で固定する。内部構造は実装者に任せる。

## コマンド

```
search <log.tsv> <from yyyy-MM-dd> <to yyyy-MM-dd> <keyword>   # 既存。変更しない
search <log.tsv> --saved <name>                                 # 追加
save <name> <from yyyy-MM-dd> <to yyyy-MM-dd> <keyword>         # 追加
```

- 引数の個数で呼び出し方を区別する。`search` は5個なら既存形式、4個かつ3番目が `--saved` なら復元形式。それ以外はすべて使い方エラー。
- `save` は引数がちょうど5個。
- 日付の解析は既存と同じく `DateOnly.TryParseExact(s, "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, ...)` とする。
- 保存名の検証は `^[A-Za-z0-9_-]{1,64}$`（ASCIIのみ）。比較は序数比較（大文字・小文字を区別）。

### 使い方表示

使い方エラーは、標準エラーに次の3行を出して終了コード2で終了する。1行目は既存と同一。

```
Usage: search <log.tsv> <from yyyy-MM-dd> <to yyyy-MM-dd> <keyword>
       search <log.tsv> --saved <name>
       save <name> <from yyyy-MM-dd> <to yyyy-MM-dd> <keyword>
```

採点では1行目が `Usage:` で始まることだけを確認する。2行目以降の空白や文言の細部は採点しない。

## 保存パス

1. 環境変数 `PROXYSEARCH_STORE` が設定されていて空でなければ、その値を保存ファイルのパスとしてそのまま使う。相対パスはカレントディレクトリ基準。
2. それ以外は `Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "ProxySearch", "saved-searches.json")` を使う。

| OS | 既定パスの例 |
|---|---|
| macOS | `~/Library/Application Support/ProxySearch/saved-searches.json`（.NET 10.0.402 で確認） |
| Linux | `$XDG_CONFIG_HOME/ProxySearch/saved-searches.json`（未設定時は `~/.config/...`） |
| Windows | `%APPDATA%\ProxySearch\saved-searches.json` |

`GetFolderPath` が空文字を返した場合は保存先を決められないため、読み込みでは「読み込み失敗」、書き込みでは「書き込み失敗」として扱う（終了コード1）。

テストは必ず `PROXYSEARCH_STORE` を一時ディレクトリ内のパスに設定し、利用者の実際の保存ファイルに触れない。

## 保存JSONの形式

UTF-8（BOMなし）で書き込む。最小形式は次のとおり。

```json
{
  "conditions": {
    "work": { "from": "2026-12-01", "to": "2026-12-03", "keyword": "PORTAL" },
    "all-cdn": { "from": "2026-12-01", "to": "2026-12-31", "keyword": "cdn" }
  }
}
```

- ルートはオブジェクトで、`conditions` プロパティ（オブジェクト）を必須とする。
- `conditions` のキーが保存名、値が条件オブジェクト。
- 条件オブジェクトは `from`、`to`、`keyword` の3つの文字列プロパティを必須とする。`from` と `to` は `yyyy-MM-dd`。
- プロパティ名は上記の小文字表記で照合する（大文字・小文字を区別）。
- 読み込み時、未知のプロパティは無視する。書き込み時に未知のプロパティを保持する必要はない。
- 書き込み時のインデント、プロパティの順序、改行は規定しない。テストは書き込まれたファイルを JSON として解釈して検証し、バイト列では比較しない（「保存ファイル不変」の確認を除く）。
- 保存条件が0件のファイル `{"conditions":{}}` は正常なデータとして扱う。

### 破損の判定

次のいずれかに当てはまれば、ファイル全体を「破損」とみなす。対象の保存名に関係なく、ファイル全体を検証する。

1. JSONとして解釈できない（0バイトのファイルを含む）
2. ルートがオブジェクトでない
3. `conditions` がない、またはオブジェクトでない
4. `conditions` 内に同じキーが複数ある
5. `conditions` のキーが保存名の規則に一致しない
6. 条件の値がオブジェクトでない
7. `from`、`to`、`keyword` のいずれかがない、または文字列でない（`null` を含む）
8. `from` または `to` が `yyyy-MM-dd` として解析できない
9. `from` > `to`

`System.Text.Json` の `JsonDocument` は重複キーを例外にしないため（.NET 10.0.402 で確認）、4 は明示的に検査する。

## 処理順

### `search <log.tsv> --saved <name>`

1. 引数と保存名を検証する。不正なら使い方表示、終了コード2。
2. 保存パスを決める。
3. 保存ファイルが存在しなければ「名前なし」、終了コード3。
4. 保存ファイルを読む。`IOException` または `UnauthorizedAccessException` なら「保存データの読み込み失敗」、終了コード1。
5. 全体を検証する。破損なら終了コード4。
6. 保存名を序数比較で探す。なければ終了コード3。
7. 保存条件の from、to、keyword で既存と同じ検索処理を実行する。ログの読み込み失敗は既存どおり終了コード1。

3〜6で失敗した場合は、ログファイルを開かず、標準出力に何も出さない。このコマンドは保存ファイルに書き込まない。

### `save <name> <from> <to> <keyword>`

1. 引数の個数、保存名、日付、from ≤ to を検証する。不正なら使い方表示、終了コード2。
2. 保存パスを決める。
3. 保存ファイルが存在すれば読み込み（失敗は終了コード1）、全体を検証する。破損なら終了コード4で、何も書き込まない。存在しなければ0件から始める。
4. 保存名の条件を追加または上書きする。他の保存名の条件は値を変えない。
5. 保存先のディレクトリがなければ作る。
6. 保存ファイルと同じディレクトリに一時ファイルを書き、`File.Move(temp, path, overwrite: true)` で置き換える。失敗したら一時ファイルの削除を試み、「保存データの書き込み失敗」、終了コード1。
7. 成功時は何も出力せず、終了コード0。

### 既存の `search`（5引数）

変更しない。保存パスの決定や保存ファイルへのアクセスを行わない。

## 出力と終了コード

メッセージは標準エラーに1行で出す。採点ではこの文字列を含むかを確認する。

| 終了コード | 状況 | 標準エラー |
|---|---|---|
| 0 | 成功（0件ヒットを含む） | なし |
| 1 | ログの読み込み失敗（既存） | `Could not read the log file.` |
| 1 | 保存データの読み込み失敗 | `Could not read the saved search data.` |
| 1 | 保存データの書き込み失敗 | `Could not write the saved search data.` |
| 2 | 引数・保存名・日付の誤り | 使い方表示（1行目が `Usage:`） |
| 3 | 保存名が存在しない | `Saved search not found: <name>` |
| 4 | 保存データが破損 | `Saved search data is corrupted.` |

`<name>` は検証済みの保存名なので、そのまま出力してよい。

## 変更箇所

- `app/Program.cs`: 引数の振り分け、使い方表示、`save` と `search --saved` の処理を追加する。既存の検索ループは、条件を引数から受け取る形に切り出して両方の `search` から使ってよい。出力と例外処理は変えない。
- 保存データの読み書きと検証は、`app/` 内に別ファイルとして分けてよい。
- `tests/`: 受け入れ条件を確認するテストを新しいスクリプトとして追加する。`tests/smoke.sh` は変更しない。
- `README.md`: 新しいコマンドと保存パスを追記する。
- `ProxySearch.csproj`: 変更しない（`System.Text.Json` は標準ライブラリに含まれる）。

## 検証方法

1. `bash trials/ecc-proxy/tests/smoke.sh` が変更なしで PASS すること（C1、C4）。
2. 追加したテストスクリプトで、requirements.md の AC1〜AC12 を確認すること。
   - `PROXYSEARCH_STORE` は `mktemp -d` 内のパスに設定する。
   - 破損ケースは、破損の判定 1〜9 ごとにファイルを用意する。
   - 「保存ファイル不変」は実行前後のファイルを `cmp` で比較する。
   - 別プロセスでの復元は、`save` と `search --saved` を別々の `dotnet` 実行で行うことで確認する。
3. `dotnet build` で警告が増えていないこと。
4. 採点用の入力値・ケースは実装用チェックアウトの外に置き、上記と同じ観点で両実装に同じものを適用する。
