# kanon

[![CI](https://github.com/byhenryz/kanon/actions/workflows/ci.yml/badge.svg)](https://github.com/byhenryz/kanon/actions/workflows/ci.yml)

**kanon** 是一个纯 MoonBit 实现的**结构化表格隐私审计与脱敏引擎**（含 Native CLI）。它按 Schema 声明的准标识符聚合等价类，精确报告 $k$-匿名性、distinct 与 entropy $l$-多样性以及分类/有序数值 EMD $t$-相近性，通过确定性 Strict/Relaxed Mondrian 与最少最大桶抑制泛化数据，并提供零信任独立核验器与 NCP / DM 信息损失指标。

- **Package Registry**: [z2823253773-p/kanon on mooncakes.io](https://mooncakes.io/docs/z2823253773-p/kanon)
- **GitHub Repository**: [https://github.com/byhenryz/kanon](https://github.com/byhenryz/kanon)
- **Toolchain**: MoonBit `moonc >= 1.0.0-rc3` · 零外部 Mooncakes 依赖（仅依赖 `moonbitlang/core`）· `Apache-2.0`

## 安装方式

### 作为 MoonBit 库引入

```bash
moon add z2823253773-p/kanon
```

在 `moon.pkg` 中引入根门面包 `"z2823253773-p/kanon"`（或按需直接引入子包 `model` / `audit` / `mondrian` / `io`）。

### 从源码构建 Native CLI

安装 MoonBit 工具链（`moonc >= 1.0.0-rc3`，[下载说明](https://www.moonbitlang.com/download)）后构建：

```bash
git clone https://github.com/byhenryz/kanon.git
cd kanon
moon build --target native --release --deny-warn
```

构建产物位于 `_build/native/release/build/cmd/main/main.exe`（也可通过 `moon run --target native src/cmd/main -- <args>` 直接运行）。

## 功能矩阵

| 类别 | 能力范围 |
| :--- | :--- |
| **Schema、层级树与定点模型 (`model`)** | 支持 `direct_id` / `numeric_qid`（0–4 位定点 `Int64` + 无符号全域跨度）/ `categorical_qid`（单根 `*` 无环层级树、叶计数、LCA 与祖先判定）/ `categorical_sensitive` / `ordered_numeric` / `ignore` |
| **精确隐私审计与损失 (`audit`)** | 等价类聚合与违规行号定位；精确 $k$-匿名性、distinct/entropy $l$-多样性、分类总变差与有序秩距 EMD（整数交叉相乘无消去误差）、NCP 与整数 DM |
| **Mondrian 泛化与独立核验 (`mondrian`)** | 确定性 Strict / Relaxed 多维切分、最少最大桶抑制预算处理，以及独立于泛化过程的零信任逐行核验 `verify` |
| **规范 IO 与原子发布 CLI (`io` / `cmd/main`)** | 重复键检测 JSON Schema、LF/CRLF 与 `"[lo,hi]"` 区间 CSV 编解码、文本/JSON 报告；POSIX `mkstemp + fsync + rename` 原子落盘、软硬链接同文件保护与 `SIGPIPE` 退出码 `2` |

## MoonBit 库快速上手（可执行示例）

以下示例由 `moon test` 直接编译并执行验证：

```mbt check
///|
test "kanon quickstart: anonymize mixed table, encode CSV, and independently verify" {
  let schema_json =
    #|{"columns":[
    #|  {"name":"id","role":"direct_id"},
    #|  {"name":"age","role":"numeric_qid","decimals":0},
    #|  {"name":"area","role":"categorical_qid","parent":{"*":null,"east":"*","west":"*"}},
    #|  {"name":"diagnosis","role":"categorical_sensitive"}
    #|]}
  let csv =
    #|id,age,area,diagnosis
    #|1,21,east,flu
    #|2,24,east,cold
    #|3,41,west,flu
    #|4,45,west,cold
    #|
  let target = @kanon.privacy_target(2, distinct_l=Some(2))
  let (released_csv, report) = @kanon.anonymize_csv(csv, schema_json, target).unwrap()
  inspect(report.compliant, content="true")
  assert_eq(report.actual_k, Some(2))
  assert_eq(report.actual_distinct_l, Some(2))
  inspect(report.dm, content="8")

  // 独立逐行核验导出的 CSV，确保所有指标与泛化边界一致
  let verified = @kanon.verify_csv(csv, released_csv, schema_json, target).unwrap()
  inspect(verified.compliant, content="true")
  inspect(verified.dm, content="8")
}
```

## CLI 使用与可复现样例

退出码约定：`0` = 审计合规、脱敏成功或核验通过；`1` = 审计不合规、脱敏无解或候选未通过核验；`2` = 参数、Schema、CSV 语法、原始数据、同文件别名、文件读写或断管（`SIGPIPE`）错误。

```bash
moon build --target native --release --deny-warn
KANON=./_build/native/release/build/cmd/main/main.exe
out=$(mktemp -d)

"$KANON" --version

# 1. 医疗表风险审计（预期退出码 1，精准定位 2 个违规等价类）
"$KANON" audit examples/medical/input.csv --schema examples/medical/schema.json \
  --k 2 --distinct-l 2 --json || test "$?" -eq 1

# 2. 混合 QID 脱敏与独立核验（退出码 0）
"$KANON" anonymize examples/mixed/input.csv --schema examples/mixed/schema.json \
  --k 3 --distinct-l 2 --out "$out/mixed.csv"
"$KANON" verify examples/mixed/input.csv "$out/mixed.csv" \
  --schema examples/mixed/schema.json --k 3 --distinct-l 2 --json

# 3. t-相近性约束（t = 0 阻止不均匀切分，退出码 0）
"$KANON" anonymize examples/t-closeness/input.csv --schema examples/t-closeness/schema.json \
  --k 2 --t-closeness 0 --out "$out/t-closeness.csv"

# 4. 最小抑制预算（max-suppression = 1 跨越 entropy-l = 1.85 阈值，退出码 0）
"$KANON" anonymize examples/suppression/input.csv --schema examples/suppression/schema.json \
  --k 3 --entropy-l 1.85 --max-suppression 1 --out "$out/suppression.csv"
```

三个子命令均要求 `--schema` 和 `--k`，并接受 `--distinct-l`、`--entropy-l`、`--t-closeness`、`--max-suppression`、`--json`。`anonymize` 要求 `--out`，默认使用 Strict，传递 `--relaxed` 切换模式。独立 `audit` 的 `ncp` 为 `null`（因为仅有单表）。

### Schema 与 CSV 格式

Schema 使用一个 `columns` 数组，覆盖原表全部列：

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

CSV 使用 UTF-8、表头和逗号分隔，接受 LF/CRLF，输出 LF。泛化数值区间写成 `"[20.0,29.0]"`（读入时兼容逗号后 ASCII 空格）；抑制行保留行位，全部保留列写 `__SUPPRESSED__`。

## 架构概览

| 包路径 | 职责 | 目标后端 |
| :--- | :--- | :--- |
| `src/`（根门面 `z2823253773-p/kanon`） | 面向 `moon add` 用户的统一高层 API、CSV 端到端接口与可执行文档示例 | Wasm / Wasm-GC / JS / Native |
| `src/model` | Schema、层级树（无环/单根/LCA）、定点数与 `GenTable` 模型 | Wasm / Wasm-GC / JS / Native |
| `src/audit` | 等价类风险审计（$k$/distinct-$l$/entropy-$l$/EMD $t$-closeness）与 NCP/DM | Wasm / Wasm-GC / JS / Native |
| `src/mondrian` | Strict/Relaxed Mondrian 泛化、最少最大桶抑制与独立零信任 `verify` | Wasm / Wasm-GC / JS / Native |
| `src/io` | JSON Schema 校验、规范 CSV 编解码与文本/JSON 报告渲染 | Wasm / Wasm-GC / JS / Native |
| `src/cmd/main` | 薄 Native CLI（`audit`/`anonymize`/`verify`/`--version`）与 POSIX 原子发布 `file_io.c` | Native |

## 完整验证与外部对拍

```bash
moon version --all
moon fmt && moon info && git diff --exit-code
moon check --target all --deny-warn
moon test --target all --deny-warn
moon test --target all --release --deny-warn
moon build --target native --release --deny-warn

# 外部零依赖 Python 标准库 R6 对拍（4 组样例 + 错误场景 + 30 组大表精确 Fraction 重算）
python3 scripts/oracle_kanon.py --binary ./_build/native/release/build/cmd/main/main.exe
```

实测结果（`moonc v1.0.0-rc3+59b6157b9`）：
- **全后端检查与单测（debug & `--release`，`--deny-warn`）**：`wasm`、`wasm-gc`、`js`、`native` 四端均 **28/28** 通过、0 警告（含 300 组小表子集枚举性质测试、`README.mbt.md` 与 `src/kanon.mbt` 可执行文档测试、三端逐字节规范 CSV 断言）。
- **外部 Python R6 对拍（`scripts/oracle_kanon.py`）**：4 组样例、全部错误/路径别名/原子发布/断管回归、以及 30/30 组大表（50–500 行、5–8 列、6 组抑制正例）全部通过，最大绝对误差：`actual_entropy_l = 8.88e-16`、`actual_t_closeness = 0`、`ncp = 7.33e-15`。

GitHub Actions 工作流（[.github/workflows/ci.yml](.github/workflows/ci.yml)）在 `ubuntu-24.04` 与 `macos-latest` 上自动校验 `moonc >= 1.0.0-rc3`、格式与 `.mbti` 接口一致性、全后端 debug/release 单测、Native release 构建以及完整 Python R6 对拍。

## 性能基准

```bash
moon build --target native --release --deny-warn
python3 scripts/benchmark.py --binary ./_build/native/release/build/cmd/main/main.exe
```

脚本仅使用 Python 标准库。固定种子 `20261130 + 行数`，每表六列，目标为 $k=5$、distinct $l=2$、$t=0.35$，每种命令预热 1 次后取 5 次端到端中位数（含进程启动、文件读写与报告输出）。

实测环境为 macOS arm64、MoonBit `moonc v1.0.0-rc3+59b6157b9`、Native `--release` 构建：

| Rows | Command | Median (ms) | Rows/s | NCP | DM |
| ---: | --- | ---: | ---: | ---: | ---: |
| 100 | audit (raw) | 2.06 | 48,442 | - | 100 |
| 100 | anonymize (Strict) | 2.31 | 43,214 | 0.328108 | 752 |
| 100 | verify (Strict) | 2.12 | 47,273 | 0.328108 | 752 |
| 100 | anonymize (Relaxed) | 2.26 | 44,197 | 0.321064 | 742 |
| 100 | verify (Relaxed) | 2.14 | 46,778 | 0.321064 | 742 |
| 1,000 | audit (raw) | 3.75 | 266,750 | - | 1,000 |
| 1,000 | anonymize (Strict) | 3.84 | 260,078 | 0.105214 | 8,700 |
| 1,000 | verify (Strict) | 3.93 | 254,340 | 0.105214 | 8,700 |
| 1,000 | anonymize (Relaxed) | 3.90 | 256,696 | 0.111010 | 9,214 |
| 1,000 | verify (Relaxed) | 3.95 | 253,199 | 0.111010 | 9,214 |
| 5,000 | audit (raw) | 12.18 | 410,477 | - | 5,000 |
| 5,000 | anonymize (Strict) | 12.08 | 414,046 | 0.047835 | 45,270 |
| 5,000 | verify (Strict) | 13.17 | 379,722 | 0.047835 | 45,270 |
| 5,000 | anonymize (Relaxed) | 12.30 | 406,539 | 0.044831 | 41,116 |
| 5,000 | verify (Relaxed) | 13.22 | 378,249 | 0.044831 | 41,116 |

## 许可证与方法来源

- 本项目全部源码采用 [Apache-2.0](LICENSE) 开源许可证（OSI 认可）。
- 多维分区算法参考 LeFevre、DeWitt 与 Ramakrishnan 的 [Mondrian 论文](https://doi.org/10.1109/ICDE.2006.101)，隐私指标口径参考 [ARX](https://github.com/arx-deidentifier/arx) 公开文档；核心实现 100% 原创 MoonBit，运行时仅依赖 `moonbitlang/core`。
- 详细文档：[参赛项目说明](PROPOSAL.md) · [需求与验收标准](PRD.md) · [技术方案](TECH_DESIGN.md) · [实施路线图](ROADMAP.md) · [验收记录](REVIEW.md) · [协作规则](AGENTS.md)
