# kanon 验收审查记录（REVIEW）

> 本文件仅由策划与验收对话维护，供实现对话核对放行和返工要求。

## Gate 0：立项前审查（PROPOSAL + PRD）

**状态：通过（2026-11-30，America/Phoenix）。放行 M0–M3。** 模块名定为 `z2823253773-p/kanon`。M0 负责初始化独立公开仓库。拟用 GitHub 地址核对时返回 HTTP 404，公开仓库待创建。M3 完成后进入 Gate 1，Gate 1 放行后启动 M4。

### Mooncakes 全量复查

- 2026-11-30 约 01:54（America/Phoenix）下载官方公开索引。4,144 条记录对应 4,144 个不同模块，其中 122 条标记为撤回。模块数与官方统计一致。全量响应 SHA-256 为 `3994520af31bd2085e85da8f533b933c98decb417967ea49c48d8bf4c01a393f`。[全量接口](https://mooncakes.io/api/v0/modules/all) · [统计接口](https://mooncakes.io/api/v0/modules/statistics)
- 工具链官方 Git 索引使用快照 `15be80ed0bf9b164a1e3cf56f2cfd1f8ab58e906`，以 Git 对象树读取全部 `user/**/*.index`。共 4,157 个模块路径、27,604 条版本记录，覆盖全部公开 API 路径，并补查仅见于 Git 索引的 13 个模块。读取对象树涵盖了本机大小写不敏感文件系统无法同时检出的同名路径。[官方 Git 索引](https://mooncakes.io/git/index) · [工具链文档](https://github.com/moonbitlang/moon/blob/main/docs/dev/reference/arch.md)
- 按规范化名称核对完整限定名、末段 `kanon` 与 `k-anonymity`、`moonkanon` 等变体，命中 0。遍历名称、描述、关键词及仓库地址，检索 `k-anonymity`、`l-diversity`、`t-closeness`、`Mondrian`、`Earth Mover`、QID 与等价类等核心术语，命中 0。宽筛 `anonymization/de-identification/redaction/privacy` 与“匿名、脱敏、去标识、隐私”等词，共 20 个相近模块；逐条分辨用途，并核对重叠较大的已发布文档。**在该快照公开元数据和所查候选的公开能力中，未发现同名或直接同类。** 直接同类包括以结构化记录等价类为核心的隐私审计或多维泛化工具。结论适用范围为该快照和公开资料。

| 相近模块 | 已查能力 |
| --- | --- |
| [MedSeal 0.6.0](https://mooncakes.io/docs/001-Elsa/medseal@0.6.0) | 最接近独立核验。检查转换凭证、摘要绑定与逐记录来源。 |
| [MoonDICOM 0.1.2](https://mooncakes.io/docs/CCllff-jpg/moondicom@0.1.2) · [moonbit-fhir 0.2.1](https://mooncakes.io/docs/cxh123-alt/moonbit-fhir@0.2.1) · [MoonEcoGuard 0.1.0](https://mooncakes.io/docs/Duan-lang-dev/moonecoguard@0.1.0) | 分别覆盖 DICOM 元数据脱敏与审计、FHIR 资源级隐私转换、敏感坐标和物种信息保护。 |
| [moonbit-deid 0.1.2](https://mooncakes.io/docs/ljlljl678/moonbit-deid@0.1.2) · [moon_scrub 0.5.2](https://mooncakes.io/docs/123123213weqw/moon_scrub@0.5.2) · [lunasieve 0.1.0](https://mooncakes.io/docs/sujy123456/lunasieve@0.1.0) | 检测 PHI 或敏感字段，并执行文本、JSON 或流式遮蔽。另有 `yyqdbngt/moon_scrub@0.1.0` 指向同一仓库。 |
| [moon-privacy-budget 0.1.1](https://mooncakes.io/docs/ppyq882/moon-privacy-budget@0.1.1) | 差分隐私预算核算。 |

### 申报与规格复核

- [PROPOSAL.md](PROPOSAL.md) 提供一页申报说明，以计划交付的证据对应季度评审四项各 25 分的标准，包含外部基线 ARX、拟建公开仓库、验收命令涉及的样例与验证计划。[赛事官网](https://moonbitlang.github.io/Hackathon2026/)
- [PRD.md](PRD.md) 的 R1–R6 已冻结。R1 审计逐类诊断，R2 两种模式及三端确定性，R3 指标解析解和阈值，R4 非法输入及篡改，R5 小表穷举核实可行性与最少抑制，R6 Python 独立核验与 Native CLI。
- 规格复算核对了 R2 的中位同值样例和 R3 的分类与秩距 EMD；R4 合成表 `A,A,A,B` 的有效 entropy-l 从约 1.754765 提高到 1.889882，跨越 1.85。临时 Python 枚举比较了 4 个敏感值桶各 1–4 条记录的 2,560 个固定留存规模，按最大桶逐行抑制达到各规模的最大熵和最大 distinct 值数。上述为 Gate 0 规格证据，产品运行结果待 Gate 1/2 独立验收。

### M0–M3 实现交接

- **M0** 按冻结名称建模块与公开仓库，沿用四个纯 MoonBit 核心包和薄 Native CLI 的划分。实现方同步其负责的 `TECH_DESIGN.md`、`README.md` 和 `ROADMAP.md`，以冻结 PRD 为准。README 中的全局最优措辞与旧索引数字需更新。
- **M1–M2** 落实行与列的 Schema 投影、全字段抑制标记与合法分类根 `*` 的区别、定点极值、留存表 $Q$ 与损失口径。NCP 需要原表跨度。区间 CSV 编码由 M4 负责，但 M3 数据模型须能按冻结规格表示它。
- **M3** 以确定性的最大桶抑制及单类可行性取代旧设计中的离群删除及整表抑制。核验器按原行位置核对，合规性以最后的输出等价类重算。按 R5 对照小表枚举，并按路线图运行三端验证后交 Gate 1。

## Gate 1：核心算法闭环审查（M3 结束后）
- **状态**：待审
- **检查项**：从提交干净快照独立复跑 `moon check && moon test`（Native / JS / Wasm-GC）；核验 R1–R5（精确 EMD、entropy-$l$、Strict/Relaxed Mondrian、300 组随机表 100% 过独立 `verify`、篡改与非法层级树拒绝）；无多余抽象与屎山代码。
- **结论与返工项**：待填写。

## Gate 2：最终交付模拟评审（M4 结束后）
- **状态**：待审
- **检查项**：R6（30 组大表 Python 独立对拍误差 $< 10^{-12}$ + CLI 端到端样例与退出码 `0/1/2` + 同文件保护 + 无解不写结果）；`README.md` 一键复现有效；按官方 4×25 分维度模拟评审放行。
- **结论与放行决定**：待填写。
