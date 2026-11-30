# kanon 项目申报书

## 基本信息

- **项目名称** kanon（结构化表格隐私审计与 Mondrian 脱敏）
- **参赛者** `[你的昵称或GitHub ID]`
- **联系方式** `[你的手机号或邮箱]`
- **GitHub 仓库** [z2823253773-p/kanon](https://github.com/z2823253773-p/kanon)

## 项目简介与通用性说明

项目方向为数据处理与隐私工具库。公开表格删掉姓名后，年龄、邮编等字段的组合仍可能指向个人，同组记录的敏感值过于集中也可能暴露个人属性。kanon 根据 JSON 配置识别列角色，用同一套规则审计、泛化和核验 CSV。医疗、科研、政务及企业样本可配置各自的字段和分类树。纯 MoonBit 核心库可嵌入 Native、JS 和 Wasm-GC，批处理可使用 Native CLI。

## 预期使用场景

1. 医疗研究者拟公开病例 CSV，配置年龄、邮编和诊断列，运行 `audit`，用违规等价类和行号定位发布前需要处理的记录。
2. 政务数据工程师导出含年龄、行政区和人员编号的样本，为行政区配置层级树，运行 `anonymize`。程序移除编号并泛化年龄与行政区，输出 CSV、NCP 和 DM，供工程师比较数据损失。
3. 科研数据管理员在受控环境中取得原表、候选脱敏表和配置，运行 `verify`，逐行核对泛化、原样保留字段与抑制预算，拒绝篡改或不满足隐私阈值的候选。

## 拟实现的核心功能

- 等价类审计计算 k 匿名性、distinct 与 entropy l 多样性，以及基于精确 EMD 的 t 相近性。
- 确定性 Strict 和 Relaxed Mondrian 支持定点区间、分类层级与预算内最少行抑制，报告信息损失。独立核验器根据原表与候选表重新检查约束。
- GitHub Actions 在 Linux 运行三端测试及 30 组 Python 独立对拍。MacBook Air M5 上的 5,000 行基准中，Strict 和 Relaxed 脱敏中位数分别为 24.87 和 25.24 毫秒，复现方法见 [README](README.md)。

## 原创性与参考说明

本项目为 MoonBit 原创实现，许可证为 Apache-2.0，未移植外部代码。分区算法参考 LeFevre 等 2006 年的 [Mondrian 论文](https://doi.org/10.1109/ICDE.2006.101)（IEEE 出版）。隐私模型与指标口径参照 [ARX](https://github.com/arx-deidentifier/arx)（Apache-2.0）。
