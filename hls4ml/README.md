# hls4ml Jet-Tagger（已归档，移出测试范围）

2026-10-24 用 hls4ml 0.8.1 跑的 Jet-Tagger 示例工程：环境搭建完成、C 仿真通过，综合没有启动；
2026-10-26 随测试窗口收窄移出测试范围，材料保留，不再维护。

## 内容

| 路径 | 内容 |
|---|---|
| `jettagger-prj/` | hls4ml 生成的 HLS 工程（firmware/、weights/、测试平台、tcl） |
| `jettagger_csim.py`、`logs/` | C 仿真脚本与日志（`csim_summary.json` 记录 PASS） |
| `models/jettagger_keras.h5` | 训练好的 Keras 模型 |
| `pyproject.toml`、`uv.lock` | 依赖锁定 |

已删除：Python 环境（`.venv`，1.8 GB）、数据集缓存（`data/`）、上游 `hls4ml-tutorial` 克隆。
要复跑：`uv sync --frozen --project hls4ml`，再按原流程下载数据；环境需要 TensorFlow。
