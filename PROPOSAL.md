# kanon｜结构化表格隐私审计与 Mondrian 脱敏

**MoonBit Hackathon 2026 · 新项目**  
**GitHub ID** `z2823253773-p` · **拟建公开仓库** `z2823253773-p/kanon`（M0 创建）

公开数据删除姓名后，年龄、邮编和性别的组合仍可能唯一指向一人，同组人员的疾病若完全相同，也可能暴露敏感信息。kanon 面向数据发布人员和 MoonBit 开发者，用一份 Schema 指定列角色，在本地完成 `audit → anonymize → verify`。演示用六行合成医疗表定位风险，再用混合数值与分类层级的样例展示脱敏、信息损失和独立核验。

| 季度评分维度（各 25 分） | 计划提交的可复现证据 |
| --- | --- |
| 工程深度与实现强度 | 交付纯 MoonBit 核心库和 Native CLI。展示 $k$ 匿名性、两种 $l$ 多样性与 $t$ 相近性审计，包含成功脱敏、无解及篡改拒绝。 |
| 技术贡献与攻关 | 实现确定性的 Strict/Relaxed Mondrian、定点数值区间、分类层级泛化及精确 EMD。以 NCP 和 DM 量化损失，由 `verify` 直接依据原表、输出和配置重算结果。 |
| 生态增量 | 以 ARX 为同领域外部基线，为 MoonBit 提供仅依赖标准库的表格隐私模型 API，可嵌入 Native / JS / Wasm-GC。Gate 0 的 Mooncakes 公开索引筛查未发现同名或直接同类，证据见 [REVIEW.md](REVIEW.md)。 |
| 开发与验证能力 | 公开里程碑、提交和复现步骤。用解析小表、300 组固定种子性质测试和 30 组独立 Python 对拍验证。保留验收复跑与 AI 辅助开发中发现的边界问题及修复记录。 |

M0–M3 交付核心闭环，M4 补齐 CSV、CLI、对拍和可运行演示。v0.1 聚焦受限 CSV、单敏感列和可核验的启发式泛化。隐私结论适用于 Schema 声明的列和统计约束。公开仓库、README、示例、测试及运行命令随交付提供。

[赛事官网](https://moonbitlang.github.io/Hackathon2026/) · [ARX 框架](https://arx.deidentifier.org/development/framework/) · [Mondrian 原论文](https://research.cs.wisc.edu/techreports/2005/TR1521.pdf)
