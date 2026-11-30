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

## MoonBit 库入口

模块名为 `z2823253773-p/kanon`。核心入口为 `audit.audit`、`mondrian.anonymize`、`mondrian.verify`，以及 `io.parse_schema`、`io.parse_original_csv`、`io.decode_csv`、`io.encode_csv`。参见 [技术设计](TECH_DESIGN.md)、[PRD](PRD.md)、[路线图](ROADMAP.md) 和 [审查记录](REVIEW.md)。
