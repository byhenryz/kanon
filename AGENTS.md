# kanon Agent 协作规则（AGENTS.md）

## 1. 构建与测试命令

```bash
moon fmt && moon info
moon check --target all --deny-warn
moon test --target all --deny-warn
moon test --target all --release --deny-warn
moon build --target native --release --deny-warn
python3 scripts/oracle_kanon.py --binary ./_build/native/release/build/cmd/main/main.exe
```

## 2. 架构与编码硬约束（反屎山）

- 严格遵守 `TECH_DESIGN.md` 中的 **根门面 + 4 核心模块 + 1 薄 Native CLI** 划分：`src/`（根门面）/ `model` / `audit` / `mondrian` / `io` / `cmd/main`，不要拆出额外抽象层。
- **零外部 Mooncakes 依赖**：`moon.mod` 仅依赖 `moonbitlang/core`（含 `json` 解析 Schema）；`src/cmd/main` 声明 `supported_targets = "native"` 并使用极小 C 文件桩 `file_io.c`，确保核心库在 Native / JS / Wasm-GC / Wasm 四端零警告编译通过。
- **确定性**：维度选择、中位数切分、分类桶合并与等价类输出必须有固定平局打破规则（列索引/原始行号/字典序），保证三端输出一致。
- **先写测试再写实现**：围绕 R1–R6 编写高信号测试，拒绝无意义样板测试。

## 3. 双对话分权与三闸门交接规则

- **本目录为独立 Git 仓库**：单独 `git init -b main` 并对接独立公开 GitHub 仓；规划与审查文档一并公开提交。
- **严格读写分权**：
  - **策划验收对话**：只写 `PROPOSAL.md`、`PRD.md`、`REVIEW.md`；对 `src/`、`scripts/`、`examples/` **严格只读**。
  - **实现落地对话（Codex 优先，额度耗尽由 Antigravity 接棒）**：写 `src/`、`scripts/`、`examples/`、`TECH_DESIGN.md`、`ROADMAP.md`、`README.md`；**严禁私自修改 `PRD.md`、`PROPOSAL.md` 与 `REVIEW.md`**。
- **3 个固定验收闸门**：`Gate 0`（立项前定稿 `PROPOSAL.md`/`PRD.md`）→ `Gate 1`（M3 核心算法+性质测试交卷审查）→ `Gate 2`（M4 CLI+Python 30 组对拍终验放行）。
- **每里程碑必做**：运行 `moon check && moon test`，把实测结果写入 `ROADMAP.md` 并提交聚焦 commit；接棒方只从首个未完成里程碑续做。
