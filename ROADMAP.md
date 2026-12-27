# kanon 实施路线图（ROADMAP）

> 执行规范：按里程碑顺序推进，每个里程碑先写对应验收测试（红）→ 最小实现（绿）→ 更新本表“状态与证据”→ `git commit`。接手方直接从首个非“已完成”行继续。

| 里程碑 | 前置依赖 | 任务与产出 | PRD 验收项 | 验证方式 | 状态与证据 |
| :--- | :--- | :--- | :---: | :--- | :--- |
| **M0 工程初始化** | Gate 0 通过；确认仓库命名 | `moon new` 初始化模块，独立 `git init -b main`，建立 `src/model`、`src/audit`、`src/mondrian`、`src/io`、`src/cmd/main` 骨架与公开 GitHub 仓 | — | `moon check && moon test` + `moon build --target native` | 已完成。标记测试先红后绿；默认 `moon check && moon test` 通过。Native、JS、Wasm-GC 各 1/1，显式 `--deny-warn` 检查和测试通过；Native CLI 骨架构建通过。独立 `main` 与公开仓库已建立。 |
| **M1 Schema、层级树与定点模型** | M0 | 实现 `Schema`、`Hierarchy`（无环/单根校验、叶计数、LCA、祖先判定）、定点数值解析与 `GenValue` 模型 | R4 | `moon test`（覆盖环状层级、未知分类值、定点溢出、LCA 与祖先关系） | 已完成。R4 模型测试先红后绿。`moon check && moon test` 通过；Native、JS、Wasm-GC 各 5/5，显式 `--deny-warn` 通过。覆盖双端 Int64、全域跨度、超精度、层级和列投影。 |
| **M2 精确隐私审计与信息损失引擎** | M1 | 实现 `audit`（等价类聚合、$k$、distinct $l$、entropy $l$、分类/有序数值 EMD $t$-closeness、NCP、DM 与违规定位） | R1, R3 | `moon test`（覆盖经典医疗表违规定位、精确解析解对拍 $< 10^{-12}$、边界空/单值情形） | 已完成。R1、R3、R4 与跨度损失测试先红后绿。`moon check && moon test` 通过；Native、JS、Wasm-GC 各 10/10，显式 `--deny-warn` 通过。EMD、熵、NCP 手算用例绝对误差均小于 10⁻¹²，DM 与违规行号精确匹配。 |
| **M3 Mondrian 泛化、独立核验与性质测试** | M2 | 实现 Strict/Relaxed Mondrian 多维切分、抑制上限处理与独立 `verify`；编写 300 组固定种子随机混合表性质测试与篡改拒绝测试 | R2, R3, R4, R5 | `moon test` 全绿（Native / JS / Wasm-GC 三端全通过；300 组与枚举一致，全部成功结果通过独立 `verify`） | 已完成。R2–R5 测试先红后绿。`moon check && moon test` 通过；Native、JS、Wasm-GC 各 18/18，显式 `--deny-warn` 通过，Native 骨架构建通过。R5 300/300 与枚举一致，153 个成功结果全部通过独立核验（11 个抑制正例），147 个无解结果均由枚举确认。R2 两组夹具各模式的规范 CSV 字节断言三端一致，使用测试专用编码。 |
| **M4 CSV/JSON IO、Native CLI、Python 对拍与文档** | M3 | 实现 `src/io`、`src/cmd/main`（`audit`/`anonymize`/`verify` + `file_io.c`）、4 组 `examples/`、`scripts/oracle_kanon.py`（30 组 `50×5`–`500×8` 大表对拍）与 `README.md` | R6 | `moon check && moon test`（三端）+ `moon build --target native` + `python3 scripts/oracle_kanon.py` 全通过 | 已完成。IO 与 CLI 验收先红后绿。`moon check && moon test` 通过；Native、JS、Wasm-GC 各 22/22，显式 `--deny-warn` 通过，Native 构建通过。R2 两组夹具用正式 IO 编码并逐字节比较 UTF-8，随后读回独立核验。R6 四组样例与错误场景通过，30/30 大表逐行核验及指标对拍通过，含 6 组抑制正例。最大绝对误差为 entropy-l 8.88×10⁻¹⁶、EMD 0、NCP 7.33×10⁻¹⁵。 |

## 下一步及阻塞项

- **当前状态**：M0–M4 已完成，项目内部 Gate 2 已通过。验收基线与结果见 [REVIEW.md](REVIEW.md#gate-2最终交付模拟评审m4-结束后)，公开分支和持续验证见 [GitHub Actions](https://github.com/byhenryz/kanon/actions/workflows/ci.yml)。
- **2026-12-03 复现维护**：在全新检出中按 README 安装固定工具链。Native、JS、Wasm-GC 均通过 `--deny-warn` 检查与 25/25 项测试，Native 构建、四组 CLI 样例和 30/30 组 Python 对拍通过。
- **2026-12-27 12 月验收标准升级（`moonc >= 1.0.0-rc3` & `mooncakes.io`）**：从旧版 `v0.10.4` / `moon.mod.json` 全面迁移至 `moonc v1.0.0-rc3+59b6157b9` 与 `moon.mod`，补齐 `keywords`、`.moonignore`、全包 `pkg.generated.mbti`、根门面 `src/kanon.mbt`、可执行文档 `README.mbt.md`（`README.md -> README.mbt.md`）与 CLI `--version`/`-V`；CI 升级为 `ubuntu-24.04` + `macos-latest` 双平台矩阵并断言 `moonc >= 1.0.0-rc3`。本机实测四端（`wasm`/`wasm-gc`/`js`/`native`）debug & release 均 28/28 零警告通过，R6 30/30 对拍与 `moon package --list` 打包通过。
- **CLI 验收证据**：`verify` 区分坏 CSV（2）与可解析的非法候选（1）。原表和 Schema 的同路径、相对路径别名、软硬链接均受保护。无解、参数或输入错误、文件发布错误均覆盖；还用文件大小限制触发实际写入失败，验证新输出未创建、旧字节保留、临时文件清理。

## 最终交付物及复现入口

- 纯 MoonBit 核心库（`moon check && moon test` 在 Native / JS / Wasm-GC 零外部依赖一键验证）
- Native CLI 与 `examples/` 下的医疗风险表、混合层级脱敏表、$t$-closeness 样例与抑制样例
- 独立 Python 审计与核验对拍脚本（`scripts/oracle_kanon.py`）
