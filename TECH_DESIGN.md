# kanon 技术方案与架构（TECH_DESIGN）

## 1. 技术选型与总体原则

- **语言与运行目标**：4 个核心库包（`src/model`、`src/audit`、`src/mondrian`、`src/io`）100% 纯 MoonBit，仅依赖 `moonbitlang/core`，在 Native / JS / Wasm-GC 三端编译与测试；`src/cmd/main` 设为 `supported_targets = "native"`，仅含极小 C 文件读写桩 `file_io.c`（复用 `tabround` 验证过的零外部依赖模式）。
- **精确数值与确定性**：数值 QID 内部按指定 `decimals ∈ 0..4` 缩放为精确 `Int64` 定点数（避免 `30.1 + 0.2` 边界误差）；所有等价类排序、维度选择与切分平局均按固定列/行索引打破，保证三端输出逐字节一致。

## 2. 包职责与数据流

```text
CSV + Schema JSON
   │
   ▼
[io] 零依赖 CSV 读写 + 极简 Schema JSON 解析 + 报告格式化
   │
   ▼
[model] Schema/Hierarchy 校验（无环、单根、叶计数预计算）+ 定点数值 QID + GenValue/Table 模型
   │
   ├──► [audit] 精确等价类聚合 + (k, distinct-l, entropy-l, 分类/有序 EMD t, NCP, DM)
   │       ▲
   ▼       │（复用于候选切分判定与独立 verify）
[mondrian] Strict/Relaxed Mondrian 多维切分 + 抑制策略 + 独立 verify()
   │
   ▼
[cmd/main] 薄 Native CLI（audit / anonymize / verify，退出码 0/1/2）
```

### 各包核心设计要点
1. `src/model`
   - `Hierarchy`：存节点数组、`parent: Array[Int]`、预计算每个节点的 `depth` 和覆盖叶节点数 `leaf_count`，并提供 `is_ancestor(anc, node)` 与 `lca(nodes)`（最小公共祖先，线性预处理，查询 $O(\text{depth})$）。
   - `GenValue`：`NumRange(Int64, Int64)` | `CatNode(Int)` | `Suppressed` | `Raw(String)`。
   - 数值解析复用精确十进制到 `Int64` 缩放函数（受检溢出），`NumRange(v, v)` 格式化为 `"v"`，否则格式化为 `"[lo, hi]"`。
2. `src/audit`
   - 给定表（原始值或已泛化 `GenValue` 矩阵）与 `Schema`：
     - 识别抑制行（所有 QID 均为 `Suppressed`；若一行部分 QID 抑制部分未抑制则判定为非法泛化）；
     - 将非抑制行按所有 QID 列的规范字符串键分组为等价类（保持键字典序排序，类内行号升序）；
     - 一次遍历计算 `actual_k`、`actual_distinct_l`、`actual_entropy_l`、`actual_t_closeness`、违规等价类列表、`ncp` 与 `dm`。
   - **有序数值 EMD $t$-closeness**：全局收集所有非抑制行的敏感属性排序唯一值 `u_0 < u_1 < ... < u_{m-1}`，记录全局概率分布 $Q$；对每个等价类 $E$ 构造分布 $P$，累加前缀差 `prefix += p[i] - q[i]` 并累加 `abs(prefix)`，最后除以 `(m - 1)`，时间复杂度 $O(m)$，公式精确无近似。
3. `src/mondrian`
   - **递归分区**：维护当前分区内的原始行索引数组 `indices: Array[Int]`，以及每个分类 QID 当前所处的层级节点（初始为根 `*`）与每个数值 QID 的当前覆盖范围：
     - 若 `indices.length() < 2 * target.k`，当前分区无法再一分为二，直接封箱为一个等价类（数值 QID 取组内 `[min, max]`，分类 QID 取组内所有值的最小公共祖先 `lca`）；
     - 否则按所有 QID 的归一化跨度降序（数值：`(max - min) / global_span`；分类：`(leaf_count(lca) - 1) / (total_leaves - 1)`，平局按列索引升序）逐个尝试切分：
       - **数值 QID 切分**：按该列值升序（平局按原始行号）排序；
         - `Strict`：找中位值 `med`，将 `<= med` 放左、`> med` 放右（若全归左则尝试 `< med` 与 `>= med`），确保左右非空且数值区间严格不相交；
         - `Relaxed`：直接在中间索引 `len / 2` 处切分；
       - **分类 QID 切分**：找到当前 `lca` 的直接子节点，将组内记录按其所属直接子节点分桶；若某桶不满足约束，按确定性顺序（桶规模升序）将小桶合并回保留桶，至少保留 2 个合法桶才算有效切分；
       - **约束校验**：所有子分区必须同时满足 `k`、`distinct_l`、`entropy_l` 和 `t_closeness`（均复用 `audit` 的单分区核验函数，保证定义 100% 同源！）；
       - 找到第一个合法切分维度即递归各子分区；若所有维度均无合法切分，则将当前分区整体封箱。
   - **抑制兜底**：若整表初始就不满足 $(k, l, t)$（或存在无法被吸收的小离群组）且 `max_suppression > 0`：
     - 当整表总行数 `< k` 且 `n <= max_suppression`（或按离群度移除最多 `max_suppression` 行使剩余行满足全局前置条件），明确记录抑制行索引；若无法在 `max_suppression` 内满足则直接返回 `Err(Unsatisfiable(reason))`。
   - **独立核验器 `verify`**：
     - 仅接收原始 `Table`、脱敏 `GenTable`、`Schema` 和 `PrivacyTarget`；
     - 逐行验证行数、列集合（`direct_id` 已移除）、每条非抑制记录的数值原值 $\in [lo, hi]$、分类原值为输出节点后代、敏感属性和忽略列原值不变；
     - 验证抑制行总数 $\le$ `max_suppression`；
     - 调用 `audit` 独立验证脱敏表满足全部 $(k, l, t)$ 目标。
4. `src/io`
   - CSV 读写（支持 LF/CRLF、表头校验、拒绝引号/空行/空值/缺列）；
   - Schema JSON 解析（利用 `moonbitlang/core/json` 解析，零外部包依赖！）；
   - 泛化区间解析（`"[20, 29]"` / `"25"` / `"*"`）与审计/摘要文本格式化。
5. `src/cmd/main`
   - 薄 Native CLI：`kanon audit`、`kanon anonymize`、`kanon verify`，退出码 `0/1/2`，同文件读写保护，失败不写 `--out`。

## 3. 关键接口约定

```moonbit
pub fn audit(table : GenTable, schema : Schema, target : PrivacyTarget) -> Result[AuditReport, KanonError]
pub fn anonymize(table : RawTable, schema : Schema, target : PrivacyTarget, mode : PartitionMode) -> Result[AnonymizeResult, KanonError]
pub fn verify(original : RawTable, anonymized : GenTable, schema : Schema, target : PrivacyTarget) -> Result[AuditReport, VerifyError]
```

## 4. 关键技术取舍

- **取舍 1：使用 `moonbitlang/core/json` 解析 Schema 与层级树**
  - 理由：标准库自带稳定 JSON 解析器，无需自己手写 DSL 或引入外部依赖，且可读性、可测试性最好。
- **取舍 2：Mondrian 同时支持数值区间 + 分类层级树，但不做指数级 Incognito 格点穷举**
  - 理由：Mondrian 是数据隐私领域最经典、速度最快的多维泛化算法（$O(N \log N)$），500 行大表毫秒级收敛，同时分类层级 LCA 与数值中位数切分能在一套框架里统一处理。
- **取舍 3：审计与切分共享同一套 $(k, l, t)$ 单分区判定函数，但 `verify` 完全独立于 `mondrian` 切分逻辑**
  - 理由：避免切分和审计口径不一致，同时确保 `verify` 能够审查任意第三方生成的脱敏 CSV。
