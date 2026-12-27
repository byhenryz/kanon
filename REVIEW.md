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

- **状态**：通过（2026-11-30），放行 M4。
- **审查基线**：提交 `6223fdfd9d1ec4773bb0d33e938e7901ef23bdb0`。经 `git log --stat` 核实 `PRD.md`、`PROPOSAL.md`、`REVIEW.md` 在 M0 后无任何改动。从该提交导出干净临时快照，独立运行 `moon check --deny-warn`、`moon test --deny-warn`（Native、JS、Wasm-GC）及 `moon build --target native --deny-warn`。Moon CLI 版本 `0.1.20260713`，Native / JS / Wasm-GC 三端均 `18/18` 通过且零警告，Native CLI 骨架构建通过。
- **独立复算**：另以 Python 独立核算 R1–R4 全部解析指标（医疗表 `DM=14`、混合表 `NCP=7/12`、`ties` 表 `0.5/0.25`、支持集 `{0,1,100}` 分类 EMD `2/3` 与秩距 EMD `1/2`、`A,A,A,B` 抑制前后熵与 `NCP=0.625`、`Int64` 极值跨度 `NCP=0.875` 及同频敏感值平局抑制），并独立穷举 500 组固定种子小表验证最大桶逐行抑制与全子集枚举最少抑制数 100% 一致。

| 验收项 | 判定 | 复核证据 |
| --- | --- | --- |
| R1 | 通过 | 6 行医疗表报 `compliant=false`、`actual_k=1`、`actual_distinct_l=1`、`dm=14`、`ncp=None`；精准列出 `["24","500","F"]`（行 `[3]`，触 `K/DistinctL`）与 `["31","510","F"]`（行 `[2,5]`，触 `DistinctL`）。[审计测试](src/audit/audit_test.mbt#L2) |
| R2 | 通过 | 混合表与中位同值表均移除 `direct_id`，Strict/Relaxed 结果均通过独立 `verify`，三端测试夹具规范 CSV 字节一致；`ties` 表 Strict 一类（`NCP=0.5, DM=36`）、Relaxed 两类（`NCP=0.25, DM=18`）；混合表 `NCP=7/12, DM=18`；另覆盖 LCA 记录归桶与 `Int64` 全跨度损失。[泛化测试](src/mondrian/mondrian_test.mbt#L50) · [损失测试](src/audit/audit_test.mbt#L193) |
| R3 | 通过 | 分类 EMD `2/3`、有序秩距 EMD `1/2`、同分布与单值 `0.0`、EMD 与熵空间 `1e-12` 容差边界全部通过；`t=0` 阻止合法 `k=2` 切分保留父类（`DM=16`）；不可满足的规模与熵目标返回 `Err(Unsatisfiable)`。[EMD与熵测试](src/audit/audit_test.mbt#L45) · [切分阻止测试](src/mondrian/mondrian_test.mbt#L101) |
| R4 | 通过 | `A,A,A,B`（`k=3, entropy_l=1.85`）在预算 0 无解、预算 1 抑制最早的 `A` 行（全字段遮蔽，`NCP=0.625, DM=13`）；合法根 `*` 核验通过；全抑制不合规、部分抑制拒绝；环/断链/重名/保留字层级树及越界/超精度定点拒绝；`verify` 全面拒绝删行、改列、篡改敏感/忽略列、超域/反转/不覆盖区间、非祖先/越界节点 ID 与超额抑制；全 `Int64` 极值跨度零溢出。[模型测试](src/model/model_test.mbt#L7) · [抑制与核验测试](src/mondrian/mondrian_test.mbt#L134) |
| R5 | 通过 | 300 组固定种子混合小表在 Native / JS / Wasm-GC 三端均通过：153 组可行结果全部通过 `verify` 且抑制数与独立子集枚举一致（含 11 组抑制正例），147 组无解均由枚举确认，逐行区间包含、分类祖先与保留列文本均核对。[性质测试](src/mondrian/properties_test.mbt#L61) |

- **架构与反屎山审查**：包结构严格遵循 `model` / `audit` / `mondrian` / `io` + `cmd/main`（`supported_targets = "native"`），核心包零外部 Mooncakes 依赖；`UInt64` 定点解析与无符号跨度、`Int64` 交叉相乘 EMD（`N <= 2^31 - 1` 无溢出）、确定性平局规则及无外部状态 `verify` 实现紧凑干净，未发现冗余抽象或逻辑漏洞。[定点数](src/model/fixed.mbt) · [敏感度量](src/audit/sensitive.mbt) · [切分](src/mondrian/partition.mbt) · [抑制](src/mondrian/suppression.mbt) · [核验](src/mondrian/verify.mbt)
- **M4 交接提示**：实现对话可启动 M4。需重点落实：① 用正式 `src/io` 编码器覆盖 R2 三端规范 CSV 字节断言，并支持 `"[lo,hi]"` 区间引号封装与读入时逗号后可选 ASCII 空格；② `verify` 严格区分退出码 `1`（可解析但超域区间/未知分类节点等核验失败）与 `2`（坏 CSV/Schema/原表错误）；③ `--out` 同文件保护需同时检查原始 CSV 与 Schema 文件（含符号链接与硬链接），失败时不创建新文件也不改写已有输出；④ 交付 4 组 `examples/` 与标准库 Python `scripts/oracle_kanon.py`（30 组 `50×5`–`500×8` 对拍）。

## Gate 2：最终交付模拟评审（M4 结束后）

- **状态**：通过（2026-11-30）。R6 与全部交付条件达标，放行将本地 Gate 1 + Gate 2 验收记录提交并推送到公开仓库。
- **审查基线**：提交 `f4a010f7f10c3e28c3cf16c8fc55fa77732c9041` 的干净导出快照。核实 `PRD.md`、`PROPOSAL.md`、`src/model`、`src/audit` 与 `src/mondrian` 实现文件均未被篡改（仅更新 `mondrian_test.mbt` 使用正式 `@io.encode_csv`/`@io.decode_csv` 做 R2 三端字节断言）。环境为 macOS arm64、Moon CLI `0.1.20260713`、Python 3 标准库（零第三方依赖）。
- **构建与三端测试**：在干净快照独立运行 `moon check --target <backend> --deny-warn` 与 `moon test --target <backend> --deny-warn`，Native / JS / Wasm-GC 三端均 **22/22 通过且零警告**，`moon build --target native --deny-warn` 通过。
- **R6 CLI 与对拍复跑**：
  - `python3 scripts/oracle_kanon.py` 全通过：4 组样例（`medical`、`mixed`、`t-closeness`、`suppression`）及全部错误场景通过；30 组固定种子大表（50–500 行、5–8 列，覆盖分类/有序数值敏感列、Strict/Relaxed 与 6 组抑制正例）经 Python `Fraction` 精确独立重算，规模、distinct 值数、抑制数与 DM 完全一致，最大绝对误差 `actual_entropy_l=8.88e-16`、`actual_t_closeness=0`、`ncp=7.33e-15`。[对拍脚本](scripts/oracle_kanon.py)
  - 逐条实跑 [README.md](README.md) 中的 CLI 复现命令，全部通过。
  - 另做独立对抗性 CLI 检查：无敏感列 Schema（`actual_distinct_l`/`entropy_l`/`t_closeness` 为 `null`）、CRLF 输入 + 中文 UTF-8 标签转 LF 输出、无末尾换行 CSV、`audit` 对脱敏结果返回退出码 `0` 且 `ncp=null`、Schema JSON 重复键返回退出码 `2`、`--help` 返回退出码 `0`，全部符合 PRD。
  - 审查 `src/cmd/main/file_io.c` 与 `src/io/schema.mbt`：`mkstemp` + `fsync` + `rename` 原子落盘、`O_NONBLOCK`/`S_ISREG` 保护、双重同 inode 检查原始 CSV 与 Schema（含软硬链接与路径别名）及 `RLIMIT_FSIZE` 写入失败回滚清理，实现严谨干净。
- **交付状态**：`f4a010f` 已在公开仓库 `origin/main`；本次验收后可将本地 [REVIEW.md](REVIEW.md)（含 Gate 1 与 Gate 2 结论）提交并推送到 [公开仓库](https://github.com/z2823253773-p/kanon) 完成交付。

### 季度赛模拟评分

按官方四项各 25 分标准作内部模拟评分，合计 **93/100**。[赛事评分标准](https://moonbitlang.github.io/Hackathon2026/)

| 官方维度 | 模拟分 | 证据与判断 |
| --- | ---: | --- |
| 工程深度与实现强度 | 24/25 | 纯库与 Native CLI 完整贯通，覆盖审计、脱敏、独立核验、文本/JSON 报告、原子落盘与软硬链接保护，四组样例一键复现。Native 实测覆盖 macOS arm64。 |
| 技术贡献与攻关 | 24/25 | 零外部包实现确定性 Strict/Relaxed 混合 Mondrian、无符号全 `Int64` 跨度定点、整数交叉相乘精确分类/秩距 EMD、最优最少最大桶抑制与独立核验，无冗余抽象。 |
| 生态增量 | 21/25 | 经 4,144/4,157 全量索引核查无同名及直接同类，填补 MoonBit 表格隐私审计与脱敏空白，核心库三端可嵌入；目前以标准样例与合成大表为主。 |
| 开发与验证能力 | 24/25 | 全程 Lean SDD、聚焦提交与三轮独立快照验收，兼具解析小表、300 组子集枚举、30 组零依赖 Python 精确对拍与 `RLIMIT_FSIZE` 故障注入测试。 |

Apache-2.0 许可证与方法来源已随仓库提供。[许可证](LICENSE) · [项目说明](PROPOSAL.md)

## 12 月验收准备复核（2026-12-27，`moonc >= 1.0.0-rc3`）

- **工具链迁移**：完成从 `v0.10.4` / `moon.mod.json` 到 `moon 0.1.20261218` / `moonc v1.0.0-rc3+59b6157b9` 与 `moon.mod` 的迁移，适配 `struct` 可见性、`Json` 显式构造及 `StringBuilder()`，使用 `z2823253773-p/kanon` 模块命名空间（对齐绑定至 `byhenryz` 的 Mooncakes 账号），新增 `.moonignore` 与全包 `pkg.generated.mbti`。
- **根门面与可执行文档**：新增 `src/kanon.mbt` 根门面包与 `README.mbt.md` 可执行 `mbt check` 示例，CLI 补充 `--version`/`-V`。
- **四端全量验证**：`moon fmt && moon info` 干净，`moon check --target all --deny-warn`、`moon test --target all --deny-warn` 与 `moon test --target all --release --deny-warn` 四端均 **28/28** 通过零警告；`scripts/oracle_kanon.py` 在 Native `--release` 构建上 30/30 大表与全部样例/异常回归通过；CI 升级为 `ubuntu-24.04` + `macos-latest` 双平台工作流。
