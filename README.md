# kanon

**kanon** 是一个纯 MoonBit 实现的**结构化表格 $k$-匿名性、$l$-多样性、$t$-相近性隐私审计与 Mondrian 多维泛化脱敏引擎**（Native CLI 计划在 M4 交付）。

## 目标与使用者

- **解决什么问题**：在医疗、金融、科研与开放数据发布场景中，即使删掉了姓名和身份证号，攻击者仍可通过年龄、邮编、性别等**准标识符（Quasi-Identifiers, QID）**组合实现重识别，或在同一等价类中推断敏感属性（如疾病、薪资）。`kanon` 既能审计任意 CSV 表的真实 $(k, l, t)$ 隐私风险并定位违规等价类与行号，也能通过经典 **Mondrian 多维泛化**生成满足目标约束的脱敏表，并提供独立核验器证明发布结果合规。
- **使用者**：需要嵌入离线隐私校验/脱敏能力的 MoonBit 开发者，以及在数据发布前做批处理脱敏与合规检查的数据工程师。

## 本版交付物（v0.1）

1. **纯 MoonBit 核心库（零外部包依赖）**：支持数值型与层级分类 QID、分类与有序数值敏感属性、等价类 $(k, l, t)$ 风险审计、信息损失（NCP / DM）计算、Strict/Relaxed Mondrian 多维泛化与记录抑制、独立合规核验器 `verify`。核心库在 Native / JS / Wasm-GC 三端编译测试。
2. **Native CLI**：`audit`（审计原始表或脱敏表的实际 $(k, l, t)$ 与违规等价类）、`anonymize`（执行 Mondrian 泛化输出脱敏 CSV 与信息损失摘要）、`verify`（对照原始 CSV 与 Schema 独立核验脱敏 CSV 合规性）。
3. **验证套件**：小表精确指标与边界测试 + 300 组固定种子随机表性质测试 + `scripts/oracle_kanon.py`（Python 独立审计与合规核验器对拍 30 组大表）。

## 模块与默认模式

- **MoonBit 仓库包名**：`z2823253773-p/kanon`。Gate 0 复核的公开 API 快照含 4,144 个模块，详情见 REVIEW.md。
- **默认切分模式**：`anonymize` 默认使用 `Strict` Mondrian（区间互不重叠，更易读），通过 `--relaxed` 切换到 `Relaxed` 模式。

## Gate 1 核心库复现

```bash
moon check
moon test
for backend in native js wasm-gc; do
  moon check --target "$backend" --deny-warn
  moon test --target "$backend" --deny-warn
done
moon build --target native --deny-warn
```

核心库入口为 `audit.audit`、`mondrian.anonymize` 和 `mondrian.verify`。当前 Native 可执行文件是 M0 骨架。CSV 与 Schema JSON、三个 CLI 命令和 30 组 Python 对拍由 M4 交付。

## 文档入口

- 需求与验收标准：[PRD.md](PRD.md)
- 技术方案与架构：[TECH_DESIGN.md](TECH_DESIGN.md)
- 实施路线图与状态：[ROADMAP.md](ROADMAP.md)
- 验收审查记录：[REVIEW.md](REVIEW.md)
- 协作者与 Agent 规则：[AGENTS.md](AGENTS.md)
