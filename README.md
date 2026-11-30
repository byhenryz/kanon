# kanon

kanon 是一个结构化表格隐私审计与脱敏工具。它按 Schema 声明的准标识符聚合等价类，报告 $k$ 匿名性、distinct 与 entropy $l$ 多样性，以及 $t$ 相近性。它用确定性的 Mondrian 泛化准标识符，并以 NCP 和 DM 量化信息损失。独立核验器逐行对照原表，再从候选表重算合规性。

## 安装与复现

需要 MoonBit 工具链、POSIX Native 环境和 Python 3.10 或更新版本。核心库仅使用工具链标准库，支持 Native、JS 和 Wasm-GC。

```bash
moon check && moon test
for backend in native js wasm-gc; do
  moon check --target "$backend" --deny-warn
  moon test --target "$backend" --deny-warn
done
moon build --target native --deny-warn
python3 scripts/oracle_kanon.py
```

Python 脚本运行四组 CLI 样例和错误场景，对 30 组固定种子大表逐行核验并独立重算全部指标。自定义构建路径时，可向脚本传 `--binary <path>`。

## CLI 样例

在仓库根目录运行以下命令。医疗审计预计返回 `1`，并列出两个违规等价类。

```bash
kanon=./_build/native/debug/build/cmd/main/main.exe
out=$(mktemp -d)

"$kanon" audit examples/medical/input.csv --schema examples/medical/schema.json \
  --k 2 --distinct-l 2 --json || test "$?" -eq 1

"$kanon" anonymize examples/mixed/input.csv --schema examples/mixed/schema.json \
  --k 3 --distinct-l 2 --out "$out/mixed.csv"
"$kanon" verify examples/mixed/input.csv "$out/mixed.csv" \
  --schema examples/mixed/schema.json --k 3 --distinct-l 2 --json

"$kanon" anonymize examples/t-closeness/input.csv --schema examples/t-closeness/schema.json \
  --k 2 --t-closeness 0 --out "$out/t-closeness.csv"

"$kanon" anonymize examples/suppression/input.csv --schema examples/suppression/schema.json \
  --k 3 --entropy-l 1.85 --max-suppression 1 --out "$out/suppression.csv"
```

三个子命令均要求 `--schema` 和 `--k`，并接受 `--distinct-l`、`--entropy-l`、`--t-closeness`、`--max-suppression`。抑制上限默认是 0 行。`anonymize` 要求 `--out`，默认使用 Strict，传递 `--relaxed` 可切换模式。报告默认以文本输出到 stdout，传递 `--json` 输出 JSON。独立 `audit` 的 NCP 为 `null`，因为该命令只有一份输入表。

| 退出码 | 含义 |
| --- | --- |
| `0` | 审计合规、脱敏成功或核验通过 |
| `1` | 审计不合规、脱敏无解或候选未通过核验 |
| `2` | 参数、Schema、CSV 语法、原始数据或文件错误 |

`anonymize` 完成核验后才发布输出，并保护原始 CSV 和 Schema 的路径及软硬链接。核验和审计含等价类键与原始行号，应按源数据的访问规则管理。

## Schema 与 CSV

Schema 使用一个 `columns` 数组。每一项声明 `name` 和 `role`，覆盖原表的所有列。以下配置包含数值和分类 QID、敏感列以及将被移除的直接标识符。

```json
{
  "columns": [
    {"name": "id", "role": "direct_id"},
    {"name": "age", "role": "numeric_qid", "decimals": 1},
    {"name": "area", "role": "categorical_qid", "parent": {"*": null, "east": "*"}},
    {"name": "diagnosis", "role": "categorical_sensitive"}
  ]
}
```

`ordered_numeric` 表示有序数值敏感列，需声明 `decimals`。`ignore` 表示保留原文本的列。数值角色的 `decimals` 为 0–4。`categorical_qid` 的 `parent` 以 `*` 为唯一根，根的父节点为 `null`。

CSV 使用 UTF-8、表头和逗号分隔，接受 LF 或 CRLF。输出使用 LF。普通字段无引号，泛化区间写成 `"[20.0,29.0]"`，读入时支持区间逗号后的 ASCII 空格。抑制行保留位置，所有保留列均写 `__SUPPRESSED__`。

## 性能基准

```bash
moon build --target native --deny-warn
python3 scripts/benchmark.py
```

以下为 2026-11-30 在 MacBook Air（Apple M5、32 GB、macOS 26.4）上使用 Moon CLI `0.1.20260713` 和 Python 3.14.6 测得的 Native Debug 数据。每种命令预热一次，取五次中位数。计时包含进程启动、文件读写和报告输出。固定种子为 `20261130 + 行数`，每表六列，目标为 $k=5$、distinct $l=2$、$t=0.35$。原表的分数列每行唯一，`audit` 预期退出 `1`，NCP 缺失。两种模式分别核验各自产物，`verify` 的 NCP 与 DM 应与脱敏报告一致。

| Rows | Command | Median (ms) | Rows/s | NCP | DM |
| ---: | --- | ---: | ---: | ---: | ---: |
| 100 | audit (raw) | 2.61 | 38,384 | - | 100 |
| 100 | anonymize (Strict) | 2.60 | 38,497 | 0.328108 | 752 |
| 100 | verify (Strict) | 2.57 | 38,895 | 0.328108 | 752 |
| 100 | anonymize (Relaxed) | 2.53 | 39,470 | 0.321064 | 742 |
| 100 | verify (Relaxed) | 2.44 | 40,933 | 0.321064 | 742 |
| 1,000 | audit (raw) | 6.39 | 156,433 | - | 1,000 |
| 1,000 | anonymize (Strict) | 6.37 | 157,054 | 0.105214 | 8,700 |
| 1,000 | verify (Strict) | 6.86 | 145,859 | 0.105214 | 8,700 |
| 1,000 | anonymize (Relaxed) | 6.32 | 158,321 | 0.111010 | 9,214 |
| 1,000 | verify (Relaxed) | 6.78 | 147,409 | 0.111010 | 9,214 |
| 5,000 | audit (raw) | 24.39 | 205,015 | - | 5,000 |
| 5,000 | anonymize (Strict) | 24.87 | 201,017 | 0.047835 | 45,270 |
| 5,000 | verify (Strict) | 26.91 | 185,785 | 0.047835 | 45,270 |
| 5,000 | anonymize (Relaxed) | 25.24 | 198,116 | 0.044831 | 41,116 |
| 5,000 | verify (Relaxed) | 27.29 | 183,217 | 0.044831 | 41,116 |

## MoonBit 库入口

模块名为 `z2823253773-p/kanon`。核心入口为 `audit.audit`、`mondrian.anonymize`、`mondrian.verify`，以及 `io.parse_schema`、`io.parse_original_csv`、`io.decode_csv`、`io.encode_csv`。参见 [技术设计](TECH_DESIGN.md)、[PRD](PRD.md)、[路线图](ROADMAP.md) 和 [审查记录](REVIEW.md)。

使用本地检出的 `kanon` 时，可在消费方的 `moon.mod.json` 中添加路径依赖。以下示例假设两个项目目录并列。

```json
{
  "name": "example/kanon-consumer",
  "deps": { "z2823253773-p/kanon": { "path": "../kanon" } }
}
```

在应用包的 `moon.pkg` 中导入核心包。以下为可直接运行的应用包。

```moonbit
import {
  "z2823253773-p/kanon/io",
  "z2823253773-p/kanon/model",
  "z2823253773-p/kanon/mondrian",
}

pkgtype(kind: "executable")
```

将下列代码保存到同一包的 `main.mbt`。示例使用合成数据，核验通过后输出 JSON 报告。

```moonbit
fn main {
  let schema_json =
    #|{"columns":[{"name":"age","role":"numeric_qid","decimals":0}]}
  let schema = @io.parse_schema(schema_json).unwrap()
  let original = @io.parse_original_csv("age\n21\n22\n").unwrap()
  let target = @model.PrivacyTarget::new(2)
  let released = @mondrian.anonymize(original, schema, target, Strict).unwrap()
  let csv = @io.encode_csv(released.table, schema).unwrap()
  let candidate = @io.decode_csv(csv, schema).unwrap()
  let verified = @mondrian.verify(original, candidate, schema, target).unwrap()
  println(@io.format_report(verified, json=true))
}
```
