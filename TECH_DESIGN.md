# kanon 技术方案与架构

冻结的 [PRD](PRD.md) 定义 R1–R6 和外部行为。

## 包与数据流

| 包 | 职责 | 目标 |
| --- | --- | --- |
| `src/`（根门面 `z2823253773-p/kanon`） | 面向 `moon add` 用户的统一高层 API、CSV 端到端接口与可执行文档示例。 | Native、JS、Wasm-GC、Wasm |
| `src/model` | 校验 Schema、层级、目标和原始表。提供定点数、角色与泛化值。 | Native、JS、Wasm-GC、Wasm |
| `src/audit` | 按规范的 QID 元组聚类，计算隐私指标与信息损失。提供单分区指标供切分使用。 | Native、JS、Wasm-GC、Wasm |
| `src/mondrian` | 寻找最少抑制行数，执行 Strict 或 Relaxed 泛化，逐行独立核验候选。 | Native、JS、Wasm-GC、Wasm |
| `src/io` | 标准库 JSON Schema、规范 CSV 和文本/JSON 报告。 | Native、JS、Wasm-GC、Wasm |
| `src/cmd/main` | 参数与退出码映射，C 桩读取文件并原子发布输出。 | Native |

模块名为 `z2823253773-p/kanon`。四个核心包纯 MoonBit，仅使用工具链自带的 `moonbitlang/core`。调用方构造 `Schema`、`RawTable` 和 `PrivacyTarget` 后，可向 `anonymize` 提交原表，或把原表和任意候选 `GenTable` 一并交给 `verify`。独立审计接受类型化的 `GenTable`。原表调用方可先用 `model.encode_original` 将原表编码为去除直接标识符的类型化表。

## 模型与审计

- `Hierarchy` 以根为起点遍历显式父表。根可达性同时检查断开的环，再倒序计算叶子数量。LCA 沿父链对齐深度后向上查找。分类根 `*` 是正常节点。
- 数值 QID 以 `Int64` 保存精确缩放后的整数。解析时用受检的 `UInt64` 幅值接纳两个有符号极值。跨度先按无符号减法精确求差，再转换为浮点数计算比值。
- `GenValue` 的 QID 单元格为 `NumRange` 或 `CatNode`。敏感列与忽略列保留原文本。抑制行所有保留单元格均为 `Suppressed`，行位置保持原样。完整表头和去除全部直接标识符的表头均可提交独立审计。
- 审计按物理列顺序构造 QID 规范字符串元组，逐列对键排序。报告含 1 起始违规行号、触发项、全抑制与超预算状态、最小类规模、最小 distinct 与 effective entropy，以及最大 EMD。
- 敏感分布的参照为全体留存行。分类 EMD 为总变差，数值 EMD 按排序唯一值的秩累积前缀差。概率差先以整数交叉相乘，避免同分布的消去误差。熵约束在对数空间判断，报告返回其指数。熵与 EMD 判断均使用 PRD 的 `10^-12` 容差。
- 独立审计返回整数 DM。核验和泛化报告还以全体原表行的数值跨度及声明的分类树计算 NCP。每个抑制行的各 QID 贡献均为 1。

## 分区与核验

1. 先检验原表能否作为单类。必要时，逐步从当前最大敏感桶抑制一行。桶同频按规范敏感值排序，桶内按原行号升序。首次可行时固定留存集合，按该集合重建参照分布。预算内找不到合规非空集合时返回 `Unsatisfiable`。
2. 每个分区先计算 QID 的最小覆盖范围或 LCA。按归一化跨度降序试切，跨度相同按列序。Strict 把同一中位值放在同一侧。Relaxed 按排序中点分开，数值相同按原始行号。
3. 分类沿当前 LCA 的直属子节点分桶。桶按行数、节点名、最早行号排序。无法独立合规的桶和位于 LCA 的行组成待合并集合。该集合能独立合规时可以成为子组，否则依次尝试并入一个合法桶。只有形成至少两个合规子组时才切分。
4. 子组共用留存参照分布。所有维度都无法切分时，以当前分区的最小数值区间和分类 LCA 封箱。结果写回原行位置。工作栈处理递归分区。
5. 核验只依据原表、候选表、Schema 和目标。先校验候选行数、列投影、抑制标记、数值区间的包含和原域边界、分类祖先与保留文本，再按实际候选键重做审计和损失计算。

## 库入口

```moonbit
pub fn audit(table : GenTable, schema : Schema, target : PrivacyTarget) -> Result[AuditReport, KanonError]
pub fn anonymize(table : RawTable, schema : Schema, target : PrivacyTarget, mode : PartitionMode) -> Result[AnonymizeResult, KanonError]
pub fn verify(original : RawTable, candidate : GenTable, schema : Schema, target : PrivacyTarget) -> Result[AuditReport, VerifyError]
```

## IO 与 Native CLI

`io` 分开识别 CSV 语法和类型化单元格内容。前者检查表头与行宽、引号和换行，后者按 Schema 解析定点区间与分类层级。候选内容非法时 `verify` 返回 1。CSV 语法、原表、参数、Schema 或文件错误返回 2。报告中 DM 作为十进制整数输出，缺失指标使用 JSON `null`。

Native CLI 由 MoonBit 执行参数校验、三种操作和格式化。POSIX C 文件桩用设备号与 inode 检测原始 CSV 和 Schema 的路径别名，在目标同目录写入临时文件，完整写入并同步后通过 `rename` 一次发布。发布前再次核对目标路径，失败时清理临时文件。
