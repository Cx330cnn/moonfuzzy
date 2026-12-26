# MoonFuzzy 第三方来源与分发说明

MoonFuzzy 是按模糊推理数学定义编写的 MoonBit 库，项目代码以 [Apache-2.0](LICENSE) 分发。这里区分实际运行依赖、算法对照与构建工具；不以项目总许可证替代各来源的条件。

## 运行依赖：MoonBit core

- 本次验证的 [moonbitlang/core](https://github.com/moonbitlang/core) 版本为 `1.0.0-rc3+59b6157b9`，来自官方工具链的 `lib/core`。项目直接导入 `moonbitlang/core/math`，使用 `exp`、`expm1`、`pow`、`ln`、`ln_1p` 和 `round`；另使用标准库预导出的 `BigInt` 做分数比较。分发的是 MoonFuzzy 源码，未内置 core 实现、工具链或编译产物。
- 随附 core 的 [LICENSE](licenses/moonbit-core-LICENSE.txt)、[完整 NOTICE](licenses/moonbit-core-NOTICE.txt) 与 [数学源文件的许可头](licenses/moonbit-core-source-headers.txt)。保留 International Digital Economy Academy、Sun/fdlibm、FreeBSD、V8、Go、musl 等相关来源声明。上游 NOTICE 可能包含历史路径；完整保留不表示每个组件都进入每个后端。
- 再分发含这些实现的源码或二进制时，应按实际版本及链接组件保留适用的版权、条件、免责、Apache-2.0 许可和 NOTICE；修改上游文件应标明变更。Sun 要求保留原通知，BSD 条款涉及源码与二进制材料中的声明及适用的禁止背书条款，MIT 要求保留版权和许可文本。不能把本清单当作任意下游二进制的完整链接清单。

## 算法、对照材料和生成内容

- Mamdani–Assilian（1975，[DOI](https://doi.org/10.1016/S0020-7373(75)80002-2)）与 Takagi–Sugeno（1985，[DOI](https://doi.org/10.1109/TSMC.1985.6313399)）提供算法背景；未复制论文正文、图表、数据或将论文引用解释为代码授权。
- [scikit-fuzzy 参考实现](https://github.com/scikit-fuzzy/scikit-fuzzy/blob/be7e344f3ce65845e39922aa5fc1af7412d01944/skfuzzy/defuzzify/defuzz.py) 仅用于核对分段线性质心等定义；[根许可](https://github.com/scikit-fuzzy/scikit-fuzzy/blob/be7e344f3ce65845e39922aa5fc1af7412d01944/LICENSE.txt) 含 BSD 三条款及子目录例外。未移植或分发其代码、测试夹具或数据。文本匹配包 fuzzy_match 与 fuzzyscore 仅用于选题对照。
- 测试输入、手算预期及示例由项目构造，无外部数据集、模型权重、字体或媒体资源。AI 辅助设计、编码、测试与文档；接口文件由 `moon info` 生成。构建工具和参考工具的许可不自动成为项目许可。若另行再分发工具、运行时或引入材料，应先核实其来源、版本、授权和应附文本。
