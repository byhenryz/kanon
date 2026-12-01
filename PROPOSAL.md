# kanon 项目申报书

**基本信息**

- 项目名称：kanon：结构化表格隐私审计与 Mondrian 脱敏引擎
- 参赛者：张恒瑞；GitHub ID：byhenryz
- 联系方式：2823253773@qq.com
- GitHub 仓库：https://github.com/byhenryz/kanon
- 项目方向：数据处理基础库 / 数据隐私合规工具；许可证：Apache-2.0
- 项目性质：参考 Mondrian 算法与主流隐私指标口径的 MoonBit 独立实现，非 ARX 移植

**项目简介与输出**

我希望解决的问题是：数据表删除姓名后，年龄、邮编、性别等准标识符的组合仍可能唯一指向个人，同组敏感值过于集中也会暴露属性；同时脱敏结果交付后，接收方缺少独立手段逐行核对它未被删行或篡改。因此，我将 kanon 定位为可复用的 MoonBit 隐私审计、脱敏与核验库及原生命令行工具。

项目输入为 UTF-8 CSV 与声明各列角色（直接标识符、数值或分类准标识符、敏感列、忽略列）的 JSON Schema。`audit` 输出文本或 JSON 报告，给出实际 k、distinct/entropy l、t 相近性、DM 及违规等价类和行号；`anonymize` 用确定性 Strict/Relaxed Mondrian 泛化并做预算内最少行抑制，移除直接标识符并输出脱敏 CSV、NCP 与 DM；`verify` 对照原表、候选表和配置重算合规性，退出码区分通过（0）、不合规或无解（1）和配置或文件错误（2）。

**核心功能与通用性**

- 我用全 `Int64` 跨度定点模型解析 0 到 4 位小数，用整数交叉相乘精确计算分类与有序秩距 EMD，实现确定性 Strict/Relaxed Mondrian 与单类最大桶最少行抑制。
- 我提供仅依赖标准库的四个纯 MoonBit 核心包（`model`、`audit`、`mondrian`、`io`）和薄 Native CLI，支持三端字节一致输出、原子落盘、原表与 Schema 软硬链接保护及断管退出码 2。核心计算全用 MoonBit，Python 仅用于对拍与基准。
- 我以“Schema 声明列角色与分类树”为公共抽象，可通用于医疗、科研、政务和企业表格。项目不处理差分隐私、多敏感列联合约束或跨行带引号 CSV，隐私结论仅适用于 Schema 声明的列与阈值。

**三个完整的预期使用场景**

1. **医疗数据发布前审计。** 我提供 6 行合成医疗样例，配置年龄、邮编、性别为准标识符、诊断为敏感列。运行 `audit --k 2 --distinct-l 2` 得到 `actual_k=1`、`actual_distinct_l=1`、`DM=14`，并定位行 `[3]` 与行 `[2, 5]` 两类违规。
2. **混合数值与分类属性脱敏。** 为数值列设小数位、为地区设分类树，运行 `anonymize` 执行 Strict 或 Relaxed 泛化。程序移除直接标识符，输出带区间与祖先节点的 CSV 及 NCP、DM 损失指标，便于比较不同参数。
3. **交付物独立核验与抑制控制。** 在抑制样例中，`A,A,A,B` 要求 `k=3`、`entropy-l=1.85`，预算 0 无解、预算 1 抑制 1 行达标。接收方运行 `verify` 逐行核对区间、祖先、敏感列原值与抑制上限，发现删行或篡改即退出 1 拒绝。

**参考范围与完成情况**

我参考 LeFevre 等人（2006）的 [Mondrian 论文](https://doi.org/10.1109/ICDE.2006.101) 实现分区，并参考 Apache-2.0 许可的 [ARX](https://github.com/arx-deidentifier/arx) 对齐隐私指标口径。Mondrian 与上述模型均为公开领域方法，我不将其作为超过前人的新算法。

我的实现重点是纯 MoonBit 无依赖架构、确定性平局规则、精确整数 EMD、独立 `verify` 核验与三端嵌入，不移植 ARX 的 Java 桌面框架，也不承诺与 ARX 搜索顺序一致。

目前核心库、Native CLI、四组样例、300 组小表子集枚举核验、30 组零依赖 Python `Fraction` 大表对拍（规模/DM/抑制数全一致，`entropy-l` ≤ `8.88e-16`、`EMD=0`、`NCP` ≤ `7.33e-15`）均已通过；macOS arm64（三端均 25/25 零警告，5,000 行 Strict/Relaxed 脱敏中位耗时 24.87 ms / 25.24 ms）与 GitHub Actions Linux CI 均通过。公开仓库共有 13 个提交，并提供重跑命令；合成验证不作为真实用户采用证明。
