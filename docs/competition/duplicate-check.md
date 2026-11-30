# MoonFuzzy 选题查重记录

初始检查日期：2026-11-26；当前复核：2026-11-30。账号/目标命名空间：Cx330cnn。状态：范围受限的语义审查，不声称绝对唯一，也不代表赛事官方裁决。

## 候选比较

| 领域 | 用户—输入—处理—结果闭环 | MoonBit 邻近 | 判断 |
| --- | --- | --- | --- |
| 模糊控制推理 | 控制/仿真开发者定义连续变量、语言集合和规则；执行隶属度计算、规则激活/聚合与解模糊；返回连续控制量和解释信息 | MoonCakes 中 fuzzy_match 提供字符串 Query、匹配索引/评分/搜索；fuzzyscore.mbt 实现 VS Code 风格的子序列匹配评分与高亮。输入为字符串、输出为文本匹配与排序，不是语言变量/模糊规则推理 | 继续实现，但继续查重与发布前复核仍是门禁 |
| UCUM / 物理单位 | 集成开发者解析单位表达式并归一化、换算 | `impart563/moonucum`（UCUM）及 `FrozenLemonTee/LunarUnits` | 淘汰：有直接/高度重叠项目，优先参与上游 |
| 生存/可靠性分析 | 医疗/可靠性使用者提供删失/失效观测，估计生存或寿命指标 | `Lyl66655/moon-survival` 与 `wcx789ll/moon-reliability` | 淘汰：直接/高度相邻实现使另起炉灶依据不足 |

## MoonFuzzy 邻近项目检查

- `moonbit-community/fuzzy_match` 的 MoonCakes 文档（检查日在线版本 0.2.6）列出 `Query::matching_indices`、`score`、`search`、`split_by_matching_sections`、`is_match` 等接口；文档说明其上游为 Jane Street `fuzzy_match`。文档源码清单包含实现和对应 `_wtest.mbt` 文件。README 与公开接口都将任务限定在字符串匹配/搜索。
- `moonbit-community/fuzzyscore.mbt` 的仓库 README 将其定位为 VS Code fuzzyScore 的 MoonBit 移植，提供子序列匹配、分数和字符位置。不是模糊集合/模糊逻辑推理。
- MoonBit 官方社区 awesome-moonbit 的 Libraries 清单也将 `fuzzy_match` 放在文本、数据和解析类目，并称其用于 fuzzy string matching/searching。
- 上述项目的实际文档/API和测试清单被用于区分任务语义；没有将仓库星数、下载量或标题作为唯一判据。本次复核仍未对 fuzzy_match / fuzzyscore.mbt 全部源码逐行审计，也未穷尽私人或刚创建的项目；只核对其公开接口、文档和可见测试范围。

## 搜索范围和限制

- 查重词覆盖 `fuzzy`、`Mamdani`、`Sugeno`、`fuzzy logic`、`fuzzy control`、`membership`、`defuzzify`、`inference`、`UCUM`、`units`、`survival`、`Kaplan`、`Weibull`，并查询 MoonCakes、GitHub 和 awesome-moonbit。
- 使用比赛助手 `Milky2018/osc2026-guide` 的 Project Research Guide 作为检索指导；它不是权威重复判定。
- 结果链接：
  - https://mooncakes.io/docs/moonbit-community/fuzzy_match
  - https://github.com/moonbit-community/fuzzyscore.mbt
  - https://github.com/moonbitlang/awesome-moonbit
  - https://github.com/Milky2018/osc2026-guide
- 本项目没有依赖 fuzzy_match、fuzzyscore.mbt 或 scikit-fuzzy，也没有复制其代码、测试夹具或数据。算法背景参考 Mamdani & Assilian (1975), “An experiment in linguistic synthesis with a fuzzy logic controller”, [DOI: 10.1016/S0020-7373(75)80002-2](https://doi.org/10.1016/S0020-7373(75)80002-2)，以及 Takagi & Sugeno (1985), “Fuzzy Identification of Systems and Its Applications to Modeling and Control”, [DOI: 10.1109/TSMC.1985.6313399](https://doi.org/10.1109/TSMC.1985.6313399)。成熟工作流对照为 [scikit-fuzzy control system](https://scikit-fuzzy.readthedocs.io/en/latest/auto_examples/plot_control_system_advanced.html)；只借鉴变量/语言项/规则/聚合/解模糊等概念，不复制实现。代码以 Apache-2.0 发布；本次未引入第三方代码依赖。

## 语义矩阵

| 项目 | 主要用户任务 | 输入 | 核心行为 | 输出 | 与 MoonFuzzy 关系 |
| --- | --- | --- | --- | --- | --- |
| fuzzy_match | 文本搜索/候选排序 | 查询字符串、字符串项 | 字符级匹配、分数、匹配索引/片段 | 文本命中/排序 | 同为 fuzzy 一词；问题域和数学模型不同 |
| fuzzyscore.mbt | 编辑器/命令面板模糊检索 | pattern 与 word | 动态规划子序列评分、高亮位置 | 分数与字符位置 | 文本检索工具，不实现控制推理 |
| MoonFuzzy（本项目） | 连续控制/仿真规则推理 | 数值、语言集合、规则 | 隶属函数、t/s 范数、前件树、Mamdani/Sugeno | 连续数值及规则激活解释 | 规则驱动模糊推理 |

## 有界范围与结论

目标是可嵌入 MoonBit 控制/仿真的规则式推理引擎，而非字符串匹配、概率分布拟合、单位解析、可靠性估计或自动规则学习。当前本地实现含 Mamdani 采样质心与规则贡献 trace、Sugeno 加权平均、常见隶属形状、规则激活诊断和独立采样解模糊策略；0.1.0 已有公开包；当前 0.1.1 修复版的精确远端证据在交付验收时另行核验，不以旧版本代替。

截至本记录覆盖的已知索引和相邻项目，没有发现成熟的 MoonBit Mamdani/Sugeno 推理实现。该有限结论不等于绝对唯一，也不足以单独放行发布。2026-11-26 复核：使用 Moon CLI 对注册表运行 `moon search Mamdani --limit 100` 与 `moon search Sugeno --limit 100`，两者均返回 “No modules found”；`moon search fuzzy --limit 100` 返回 54 个匹配模块，已见相邻项包括 fuzzy_match 及全文/文本 fuzzy search 工具；`moon search "fuzzy logic" --limit 100` 返回 7 个宽泛相关项，查看结果未见 Mamdani/Sugeno 推理模块。搜索排序与索引摘要可能不完整。公开网页搜索同样未显示核心语义重叠项目，但网页索引不完整，不能证明不存在。已阅读当前实现的规则、连接词、采样 Mamdani、Sugeno 加权平均、激活诊断与采样曲线代码及对应白盒测试；修正 max-max 连接词行为，probabilistic connective 归并为 product-AND/probabilistic-OR 别名，并新增 Mamdani 采样贡献 trace。残余限制：未逐行审计每个相邻项目全部历史源码，搜索不穷尽私人/新近项目，竞赛组织方仍可作独立判断。发布前需再以平台公开元数据确认命名空间、仓库及包版本不存在冲突。

## 2026-11-30 当前复核

- 固定工具链运行注册表检索：`Mamdani`、`Sugeno`、`defuzzify` 各只返回本项目 0.1.0；`fuzzy` 返回 58 项，`fuzzy logic` 返回 9 项，`membership` 返回 51 项。后两者是宽泛匹配，逐项摘要包含文本检索、数学、UI、神经网络及成员管理，并不能按命中数判断直接重复。
- GitHub 当前 `Mamdani language:MoonBit` 仓库检索只返回本项目。检索索引并不穷尽新项目、私有项目或未被描述的实现。
- 源码对照固定到 `moonbit-community/fuzzy_match` 的树 SHA `824b3b252121c09a30eb394b174a422ad7fa650b`：`src/fuzzy_match.mbt` 在两个字符游标上判定子序列匹配；`src/query.mbt` 拆分查询、计算分数并返回字符串视图片段。输入/算法/输出均与连续数值模糊控制不同。
- `moonbit-community/fuzzyscore.mbt` 的树 SHA `3b5b360bb277d9c841eef382a492e0165f3e9506`：`fuzzyscore.mbt` 使用 pattern/word 动态规划和路径回溯，公开接口返回 `(Int, Array[Int])` 分数及字符位置。源码与接口均不提供 Mamdani/Sugeno 引擎。
- 已读取永久项目登记表的全部内容并复核相关指纹；其它 fuzzy 命中是选票检索措辞或文本工具。本项目自己的旧登记仅作定位，不作为本次通过证据。没有改动其它项目。
- 成熟跨生态对照为 scikit-fuzzy 的分段线性质心定义；本次另以手工积分、独立公开入口黑盒验证 7 形状、连接词、非对称 Mamdani 的蕴涵/聚合/3种解模糊和多输出 Sugeno。未复制第三方源码或夹具。
- 结论：在已检索索引及检查的相邻源码范围内，未发现本项目之外成熟、核心任务直接相同的 MoonBit 包。不是绝对唯一证明；不保证全部邻近项目历史均已审计。原三个领域候选的选择记录保留，不虚构重新选题过程。
