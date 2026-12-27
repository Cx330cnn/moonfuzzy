# MoonFuzzy

MoonFuzzy 是面向 MoonBit 的模糊推理库原型：把连续数值、语言变量、隶属集合与 IF–THEN 规则组合起来，计算 Mamdani 或 Sugeno 输出。它处理的是模糊逻辑控制，不是 fuzzy string matching（文本模糊搜索）。

> **0.1.12 · 修正面积平分、选峰与边界计算**：面积平分保留段内插值所需的低位，并在双峰间存在微弱正隶属度时复核斜边和垂直边两侧的面积。最大隶属度均值法在端点截顶时比较等价的前件表达式，复核概率和峰高时保留曲线补点的原始位置。线性集合的闭截集保留达到阈值的查询端点；Sugeno 在线性后件内部或规则之间发生强烈抵消时，从前件、权重与后件的原始各项复算。公开接口不变。

> **0.1.11 · 修正非线性等价规则的选峰与面积二分**：高斯和 Sigmoid 的等价前件、概率和规则换序或把一条规则的面积拆到多个区间，都可能因舍入而改变选峰或面积二分的结果。比较时先合并相同指数项，保留 Sigmoid 的分母；比较峰高或分拆后的面积时，先通分再判断差值。在线性斜边上，截顶位置和激活度一起参与面积比较。Gaussian 或 Sigmoid 双峰间的隶属度极低但仍为正时，使用原始网格分数和曲线补点位置复算面积，避免坐标舍入放大成二分点跳变。回归还检查了相邻权重和额外正贡献能否打破并列。非线性截顶的峰位与峰高采用同一校正激活度。Gaussian 与 Sigmoid 的解析截集在十进制网格与相邻浮点数之间保持坐标计算一致，避免漏掉已达到阈值的闭区间端点。公开接口和采样输出类型不变。

> **0.1.10 · 修正采样、并列判定与覆盖统计**：对重叠的镜像后件，二分与选峰比较保留原始网格分数和截断坐标。计算二分面积时，垂直边按两侧极限处理，显示跳变的辅助点不额外分割积分区间。修正 Gaussian 和 Sigmoid 的等距判定、非线性截顶后件的镜像选峰、高斯补集连乘的强度排序、跨前后件的等价高斯乘积和概率或拆分规则的并列比较、概率或与覆盖均值的临界舍入，以及一阶 Sugeno 中相反乘积抵消时的精度损失。
>
> 这些修正不将相近值一概视为相等。高斯与 Sigmoid 混合运算的比较在分子、分母中各最多展开 32 个不同指数项，超过限制时回到逐步计算；不保证任意实数表达式都能精确化简。

> **0.1.9 · 修正面积二分、并列峰与边界采样**：在三角形斜边上叠加常数底座时，概率和仍是直线。`Bisector` 按直线端点比较面积，保留多层底座的舍入余量，不因加密网格跳到空隙另一侧。两条同时变化的斜边形成的非线性概率和仍按采样折线近似。
>
> 同时修正了等价规则拆分后并列峰偏向一侧、截顶斜边在相接处被误计为平台、规则覆盖阈值漏判和均匀网格错过中心单点等问题。对易引发输出跳变的线性斜边和规则组合，内部用 MoonBit 标准库的 `BigInt` 辅助比较分数；公开值仍为 `Double`。能按短十进制分数原样转回同一 `Double` 的常用坐标、权重与直接线性等级，按同一分数尺度处理；不以固定容差把不同权重当成并列。`alpha_cut` 先求解析边界再裁剪，饱和尾部同一个舍入等级不代表存在整段真实平台。长乘积有额外计算上限，非线性形状、极端数值及采样误差仍受浮点和分辨率限制。

> **0.1.8 · 面积二分与等高峰修正**：最大聚合时按共顶点两侧实际形成包络的斜边计算面积。只改后件名称并同步规则引用，不应让控制量跳到另一个峰。回归示例：`(0,3,6)` 与 `(1,3,7)` 的最大包络和 `(93,96,100)` 等面积，完全激活时二分点取 `7`。垂直台阶按两侧的聚合值分别积分，包括非零底座和概率和饱和的情况。最大值均值法保留线性截顶边界的计算余量；积与概率和前件按同类运算分组、以固定顺序求值，跨运算及施加规则权重时保留中间乘积余量，避免仅改括号或插入中性项造成等高峰误选。

> **0.1.7 · 双峰边界修正**：最小蕴涵的分段线性后件在截顶处补点，概率和聚合在选峰时保留舍入余量与近饱和前件的差异。等面积双峰之间有零隶属度区间时，二分点取区间左端；交换规则顺序不改变最大聚合的二分点，垂直边外侧补点不为孤立跳变引入面积。最大值均值保留窄平台的实际宽度。仅因舍入显示为满激活的 Sigmoid 前件，不再与真正满激活的前件并列胜出。

> **0.1.5 · 推理与曲线边界修正**：控制器区分真正的最大值平台与舍入到同一高度的相邻样本。概率和聚合不再因规则换序而丢失并列峰，重复指向同一后件的规则也能保留正确的峰位。分类时区分真正的满分和舍入到满分的尾部。正值 alpha-cut 不再包含零隶属度的斜边端点。闭截集保留与查询域刚好相接的线性与非线性边界。深层前件的校验和求值使用显式栈。质心、二分点与 Jaccard 在极小尺度下减少中间量下溢；Sugeno 加权和与线性后件使用补偿求和。

> **0.1.4 · 复现说明修正**：更正上版文档中的 `moon` 和 `moonrun` 版本号，CI 现在会核对工具链、安装命令和发布链接。推理实现和公开 API 与 0.1.3 相同。

> **0.1.3 · 数值边界与推理一致性**：修复概率和在满激活时的舍入误差、微小补集与分类歧义丢失、闭截集边界和采样节点插值。最大值平台不再因为局部补点较密而偏向一侧。

> **0.1.2 · Mamdani 采样修复**：当规则已激活时，推理器会在基础网格上补入后件的关键点。对于输出域 `[0,10]` 内完全激活的三角形 `(0,5,10)`，即使 `resolution=2`，质心也是 `5`。0.1.1 在这个例子中会误报 `NoFiredRule`。

[Release](https://github.com/Cx330cnn/moonfuzzy/releases/tag/0.1.12) · [MoonCakes 中文文档](https://mooncakes.io/docs/Cx330cnn/moonfuzzy) · [CI](https://github.com/Cx330cnn/moonfuzzy/actions/workflows/moonbit.yml)

## 适用场景与用户

- 控制/仿真开发者：将温度、误差、负载等传感器值映射为“低/中/高”，再用规则推导连续控制量。
- MoonBit 应用开发者：在业务代码中内嵌小型、确定性的规则推理，而不是为几条规则自己维护一套隶属度、聚合及加权平均逻辑。
- 教学与算法验证：逐条检查前件激活强度，观察输入扰动和规则权重对结果的影响。

这些是根据库功能界定的目标使用者，不是已经完成访谈或生产部署的用户证据。

## 当前功能

- 三角形、梯形、单点、Gaussian、Sigmoid、左肩形和右肩形隶属函数；形状参数拒绝 NaN/Infinity 和无效顺序。
- 有界语言变量、批量 fuzzify、并列最大标签查询、归一化 Gini 模糊分类歧义度，以及网格化语言分区缺口扫描/域归一化。
- `AND`、`OR`、`NOT` 前件树；minimum-AND/maximum-OR、product-AND/probabilistic-sum-OR，以及明确标注为非标准 max-max 的连接策略。
- 独立的 `variable` 按传入顺序保留各个集合。`classify` 和 `maximizers` 不合并同名集合，分类歧义按集合而不是按名称计算。教学时请为每个集合使用不同的名称。
- 加权规则；构造 `system` 时检查变量/集合重名、规则前件/后件引用与 Sugeno 系数维度；按规则索引返回原始与加权激活值，并可对调用方提供的输入样本集计算经验覆盖率；Sugeno API 可逐条报告激活度、后件值及加权项；Mamdani trace API 可导出每条规则的采样蕴涵曲线、聚合曲线与清晰值；同一模型支持输入域校验和批量推理。
- Mamdani：默认采样输出域、最小蕴涵/最大聚合与分段线性采样质心；扩展 API 可选择积蕴涵、概率和聚合及多种解模糊策略。
- Sugeno：零阶常数与一阶线性后件的加权平均。
- 采样曲线提供面积、离散 alpha-cut、线性插值及质心/面积平分近似/最大隶属度均值；模糊集合还支持解析 alpha-cut 和采样 fuzzy-Jaccard 比较。

`defuzzify` 是采样数组工具；`infer_mamdani` 默认采用质心，`infer_mamdani_with` / `infer_mamdani_trace` 可传入公开的 `SampledCentroid`、`Bisector`、`MeanOfMaximum`。质心按相邻样本之间的线性曲线计算面积与一阶矩，而非简单样本加权均值。解模糊工具中的 Bisector 通过离散梯形段面积累计，并在线性坐标比例上近似段内位置，不声称解析精确。

`classify` 与 `maximizers` 返回并列最高的标签。若多个隶属度都舍入为 `1`，用能区分它们的对数补集比较；例如 `x=50` 时，右肩形 `(0,1)` 已达满分，Sigmoid `(1,0)` 只是趋近满分。原始隶属度和 Gini 仍使用 Double。

## Mamdani 采样与错误语义

- `resolution >= 2` 是**均匀基础网格**的点数，不是推理 trace 最终轴长的保证。推理会合并**正激活 Mamdani 后件**在输出域内的支撑端点、峰值/平台节点；三角形与梯形的垂直边在外侧补一个相邻可表示坐标，避免把跳变拉成贯穿空域的斜坡；单点后件在两侧加入相邻坐标。Gaussian 与 Sigmoid 在中心两侧先按标准差或斜率绝对值的倒数补 1–8 个局部步长，再按倍距延伸至 64 或 1024 步，避免将微小尾部拉成横跨输出域的斜坡。排序并去重后计算蕴涵、聚合和解模糊。零权重、未激活后件及 Sugeno 规则不补点。
- 例如输出域 [0,10]、三角后件 (0,5,10)、前件完全激活、`resolution=2`，现在补入峰值 5，质心输出 **5**，不再将两个零端点误判为未激活。域内窄三角后件也不再因均匀点恰好错开而消失。
- 普通、配置、trace 和批量 Mamdani 入口共用计算路径；trace 的曲线长度须读取 `axis.length()`，每条 contribution 与对应输出的轴对齐，顺序仍为输出顺序、然后原规则顺序。不要按 `resolution` 固定索引整条 trace。
- `Bisector`：比较两侧的梯形面积时保留乘法与加法的舍入余量，不以固定容差判定等面积。控制器在同一条直线斜边上用端点核算总面积，不跨越截顶拐点，仍按原采样段近似段内位置。数组工具只依据传入的 Double 样本，无法还原生成样本之前的解析斜边。
- `MeanOfMaximum`：控制器对最高平台取并集，按各段的**区间长度**加权求中点；只有孤立最高点时对不同位置取算术平均。最大聚合按后件的解析峰位和截顶区间确定最高点，不把两个相邻的等高采样点直接连成平台。最小蕴涵时额外补入截顶平台两端。例如三角形 `(0,2,10)` 在激活度 `0.5` 时，最高平台是 `[1,6]`，结果为 `3.5`。独立数组工具 `defuzzify_mean_of_maximum` 仍是**离散**最大样本点的算术平均，不按间距加权。
- 概率和聚合在每个采样点按固定顺序合并正贡献，不改变 trace 中的规则顺序。若轴长为 `n`、该输出有 `r` 条规则，按点排序和聚合的最坏时间开销为 `O(n·r·log(r+1))`。例如两个独立峰各由权重 `0.1、0.2、0.4` 的规则作用，峰高均为 `0.568`，调换右侧规则顺序不应改变结果。
- 对概率和的 `MeanOfMaximum`，只有一个有效后件时使用该后件的峰；存在真正达到 1 的蕴涵结果时使用所有达到 1 的区间并集。否则在最高样本处检查正贡献：若各自存在共同峰顶，使用相应峰区间的交集；遇到峰位错开的竞争贡献，仍按采样折线近似，因为真实聚合峰可能位于两个峰之间。前件或后件舍入为 1 时，峰值比较用对数补集区分接近饱和的值。例如 Sigmoid `(1,0)` 与右肩形 `(0,1)` 在输入 `50` 时分别激活同权重、等高的两个独立三角后件，只有右肩形对应的峰胜出。trace 保存的是 Double 样本，不能只凭其中相等的数值重建解析峰位。例如递增 Sigmoid 在 `[0,100]` 的尾部可能显示多个 `1`，但完全激活时峰位只有 `100`。
- 面积法不把仅在域端点接触的三角形或梯形算成正面积；这些后件对面积法 trace 的蕴涵贡献为零，最大值法仍可选该点。空批次同样要求 `resolution >= 2`。
- 前件取反使用对偶运算与稳定补函数，不设统一的激活阈值。Sugeno 推理跳过未激活的线性后件，其加权贡献为零；诊断仍列出原始后件值。推理会对同一输出的一组极小正激活做同比缩放，贡献明细则保持原始尺度；若乘积小于 Double 能表示的最小正数，单项明细可舍入为零，不能据此判定规则未激活。Mamdani 也保留原始尺度的明细，因此极小正激活时，trace 的采样值可能全部舍入为零而推理仍有结果。已激活的 Sugeno 后件值无法表示时，推理和贡献查询均返回 `ValueOutsideDomain(输出名)`；未激活的线性后件原始诊断值仍可能溢出。
- `NoFiredRule(output)`：该输出没有正激活的 Mamdani 规则；`NoMembershipArea`：已触发，但后件在该输出域的采样面积为零（如后件支撑全部在域外）。不再用前者吞掉全部解模糊错误。
- `sample_set`、`partition_gaps`、`fuzzy_jaccard` 仍按请求的**恰好 resolution 个均匀点**工作，不自动补形状点。首末点精确等于请求边界；若分辨率过密导致 Double 坐标重复，返回 `InvalidResolution`，而不是产出非法采样轴或误报规则未触发。
- 补点防止漏掉形状，并非任意粗网格的精度保证。非线性形状、minimum 截顶、不同后件相交及概率和聚合仍是采样折线近似；提高基础分辨率并检查收敛。单点后件在 Mamdani 中仍按采样尖峰折线近似，**不是连续 Dirac 积分**，其面积/质心会依赖相邻网格；需要确定的常量输出时使用 Sugeno 常数后件。

## 本地运行

本版在本地验证并在 CI 中固定了官方工具链 `1.0.0-rc3+59b6157b9`（`moonc v1.0.0-rc3+59b6157b9`，`moon/moonrun 0.1.20261218`）。Unix 安装：`curl -fsSL https://cli.moonbitlang.com/install/unix.sh | bash -s -- '1.0.0-rc3+59b6157b9'`。Windows 使用官方安装脚本并指定同一版本。已验证 WASM、wasm-gc 和 JS（JS 需要 Node.js）。在仓库根目录运行：

```sh
moon info
moon fmt
moon check --target wasm --deny-warn
moon test --target wasm --deny-warn
moon run --target wasm cmd/main
```

示例构造一个温度到风扇命令的 Sugeno 控制器；输入 `5.0` 时，两条规则等强激活，输出 `50`。示例源代码位于 [`cmd/main/main.mbt`](cmd/main/main.mbt)。当前源码 255 项测试（38 项白盒、217 项公开入口黑盒）覆盖形状边界与不变量、参数错误、模型引用、Mamdani/Sugeno 独立数值预期、批量等价、规则覆盖/trace、分类、alpha-cut、采样工具、非有限数值与数组快照。将上述命令中的 `wasm` 替换为 `wasm-gc` 或 `js` 可复验其它受测目标。

## 下游接入

**使用本地源码**：先在独立目录运行 `moon new fuzzy-consumer`，使用下方同一模块依赖和包导入，在消费者根目录创建 `moon.work`，内容为 `members = [".", "../MoonFuzzy",]`（相对路径按实际位置调整）。工作区用本地模块覆盖同名注册表模块；用下面的示例和命令检查、构建并运行。如需验证注册表安装，请使用没有工作区覆盖的新目录。

**从 MoonCakes 安装 0.1.12**：不创建上述 `moon.work`。

创建独立目录，运行 `moon new fuzzy-consumer` 并进入该目录，再运行 `moon add Cx330cnn/moonfuzzy@0.1.12`。模块名为 `Cx330cnn/moonfuzzy`，版本固定为 `0.1.12`。也可在消费者的 `moon.mod` 中固定依赖：

```moonbit
import {
  "Cx330cnn/moonfuzzy@0.1.12"
}
```

在使用库的包（例如 `cmd/main/moon.pkg`）导入：

```moonbit
import {
  "Cx330cnn/moonfuzzy" @fuzzy,
}
```

最小建模流程（省略包级导入，完整文件可直接参考下方示例）：

```moonbit
fn main {
  let low = match @fuzzy.triangle("low", 0.0, 0.0, 10.0) {
    Ok(value) => value
    Err(_) => abort("could not construct low set")
  }
  let high = match @fuzzy.triangle("high", 0.0, 10.0, 10.0) {
    Ok(value) => value
    Err(_) => abort("could not construct high set")
  }
  let temperature = match @fuzzy.variable("temperature", 0.0, 10.0, [low, high]) {
    Ok(value) => value
    Err(_) => abort("could not construct input")
  }
  let fan = match @fuzzy.variable("fan", 0.0, 100.0, []) {
    Ok(value) => value
    Err(_) => abort("could not construct output")
  }
  let cool = match @fuzzy.rule(@fuzzy.is_set("temperature", "low"), @fuzzy.sugeno_constant("fan", 20.0), 1.0) {
    Ok(value) => value
    Err(_) => abort("could not construct rule")
  }
  let warm = match @fuzzy.rule(@fuzzy.is_set("temperature", "high"), @fuzzy.sugeno_constant("fan", 80.0), 1.0) {
    Ok(value) => value
    Err(_) => abort("could not construct rule")
  }
  let controller = match @fuzzy.system([temperature], [fan], [cool, warm], @fuzzy.min_max_connective()) {
    Ok(value) => value
    Err(_) => abort("could not construct controller")
  }
  match controller.infer_sugeno([5.0]) {
    Err(_) => abort("inference failed")
    Ok(outputs) => println(outputs[0].to_string())
  }
}
```

它输出 `50`。完整源代码（含包配置）位于 [`cmd/main/main.mbt`](cmd/main/main.mbt) 与 [`cmd/main/moon.pkg`](cmd/main/moon.pkg)。上面代码放入消费者的 `cmd/main/main.mbt` 后执行 `moon check --target wasm --deny-warn`、`moon build --target wasm --deny-warn` 和 `moon run --target wasm cmd/main`，输出 `50`。仓库自带示例会额外打印说明文字，CI 逐目标执行。

## API 与错误边界

| 任务 | 公开入口 | 行为 |
| --- | --- | --- |
| 定义模型 | 形状构造器、`variable`、`rule`、`system` | Result 返回参数/名称/引用/系数维度错误；构造器复制外部数组 |
| 规则推理 | `infer_sugeno`、`infer_mamdani[_with]` | 输入数量、非有限输入、无规则激活或无输出面积返回错误 |
| 解释与批处理 | `activations`、`coverage`、`sugeno_contributions`、`infer_mamdani_trace`、`infer_*_batch` | 保留规则/样本顺序；批处理中首个错误直接返回 |
| 语言诊断 | `fuzzify[_many]`、`classify`、`partition_gaps`、`normalize` | 分类歧义是归一化 Gini，不是概率置信度 |
| 曲线分析 | `sample_set`、`area`、`alpha_cut`、`membership_at`、`defuzzify_*`、`fuzzy_jaccard` | 先验证整个采样轴与 grades，再查询/积分；采样 alpha-cut 是网格范围 |

- 模型构造器拒绝非有限形状、域、规则权重及 Sugeno 系数。`membership(NaN/Infinity)` 为 `0`；无需 Result 的隶属函数和低层连接词不是通用数值验证器。
- 推理接受**有限**域外输入（集合计算/线性后件可外推）；要强制传感器域约束，请先调用 `validate_input`。推理并不自动截断到声明输出域。
- 采样轴须有限、严格升序，隶属度须有限且在 [0,1]；`NonIncreasingAxis` 也表示非有限坐标/查询，`GradeOutOfRange` 也表示非有限 grade。
- `variable` / `system` 保存传入数组及嵌套集合/系数的快照；但公开结构可读取的数组仍可被持有者修改。将已建模型与其 trace/curve 视为只读，不承诺恶意修改模型自身数组后仍合法。

## 限制与非目标

- 不支持 FCL / IEC 61131-7 文件导入导出、持久化模型格式、规则学习/优化、统计不确定性或自动校准。
- 目前没有实时性、数值稳定性或嵌入式内存用量保证；Mamdani 运行成本随规则数、输出变量数和实际轴长增长；补点还需排序，trace 保存逐规则曲线。
- CI 覆盖 WASM、wasm-gc、JS 的检查、构建、测试与示例；Windows 本机 native 仅类型检查通过，运行因缺少 C 编译器未验证，因此 native 不列为当前支持目标。
- 不提供不可信输入沙箱：规则树深度、规则数量、批大小和采样分辨率由调用方限制；超大有限数仍可能发生浮点上溢/下溢，不提供全数域数值稳定性或硬实时保证。
- 当前示例是集成路径演示，不是硬件控制器或工业安全验证。

## 许可、设计来源与 AI 使用

项目代码使用 Apache-2.0，见 [`LICENSE`](LICENSE)。实现按公开的 Mamdani/Sugeno 模糊推理概念编写；没有复制 `fuzzy_match` 或 `fuzzyscore.mbt` 的代码。数学设计参考 Mamdani 与 Assilian 的模糊逻辑控制实验（[DOI](https://doi.org/10.1016/S0020-7373(75)80002-2)），以及 Takagi 与 Sugeno 的系统辨识模型（[DOI](https://doi.org/10.1109/TSMC.1985.6313399)）；这些是算法背景来源，不是复制代码的许可。项目不依赖 scikit-fuzzy 或 MoonBit fuzzy string-matching 包，也未移植其实现。AI 辅助参与了原型实现、测试和文档编写；代码仍需独立维护审阅。

运行依赖、许可义务和未分发的算法参考见 [第三方来源与分发说明](THIRD_PARTY_NOTICES.md)，含本次验证所用 MoonBit core 的 LICENSE、NOTICE 和数学源文件版权头。

有限查重范围、相邻项目比较和限制见 [`docs/competition/duplicate-check.md`](docs/competition/duplicate-check.md)。
