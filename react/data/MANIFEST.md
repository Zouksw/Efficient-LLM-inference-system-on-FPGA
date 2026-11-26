# react/data 数据清单（prepare_data.py 生成）

标注：🟢实测（本机核验）｜📖官方（上游文档/notebook 原文）｜🟡估算
## fever

| 🟢实测 | FEVER 源=F:\FPGA\react\data\official-repo\react_paper_dev.jsonl（9999 行，sha256=41158707810008747946bf23471e82df53e77a513524b9e3ec1c2e674ef5ef8c） |
| 📖官方 | 采样：FEVER.ipynb 原文 `list(range(7405))` + Random(233).shuffle 取前 500（数据 9999 行；notebook 原文即 7405，与计划附录A『FEVER 9,999』表述不一致，以 notebook 为准） |
| 🟢实测 | fever_dev_500.jsonl：500 行原样复制（字节不变），顺序＝官方洗牌运行序 |
| 🟢实测 | fixtures/fever_smoke.json：官方采样前 3 行（idx [3687, 6238, 5388]）原样复制 |
| 🟢实测 | 生成时间 2026-10-24 23:22:08（耗时 0.0s，prepare_data.py） |

## hotpotqa
| 🟢实测 | hotpot dev sha256 与 2026-10-24 首次下载一致（05001dcdeb2b2b2243a88f23daaf8de9237494cd387e13bc25854d3e031101d3） |
| 📖官方 | 采样：hotpotqa.ipynb 原文 `idxs = list(range(7405)); random.Random(233).shuffle(idxs)` 取前 500（变体=ysymyth-trimmed，源=cache:F:\FPGA\react\data\downloads\hotpot_dev_v1_simplified.json） |
| 🟢实测 | hotpotqa_dev_500.json：500 条（sha256 见上），文件顺序＝官方洗牌运行序 |
| 🟢实测 | fixtures/hotpot_smoke.json：official dev sample[:3] (idx [3687, 6238, 5388]) |
| 🟢实测 | 生成时间 2026-10-24 23:22:07（耗时 0.0s，prepare_data.py） |
