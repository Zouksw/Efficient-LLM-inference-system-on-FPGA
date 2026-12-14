# Cross-core combine semantics (Qwen3-8B fork, numOfCore = 2)

Static RTL audit, 2026-12-12. Read-only: no netlist change resulted, because no
wrong wiring was found. This file records the property so it is not re-derived,
and so a future change to the packer or the tag lists can be checked against it.

Related: `qwen/baremetal/docs/ddr-map.md` (DDR layout), `qwen/edgellm/config/Qwen3_8B.json`.

## How the split is defined

The packed DDR image (`qwen/edgellm/scripts/pack_weights.py`) is
**column-split** for the dense GEMMs `attnO`, `mlpDenseG`, `lgDenseHead` and for
the sparse `mlpDenseU`: every core holds **all** out rows but only its own 2048
input columns, so each core computes a partial dot that must be summed.

Exceptions:

- `attnQKV` / `attnKV` are **head-split** (16 Q heads, 4 KV heads per core), each
  head carrying the full 4096 input columns — heads are independent, so no sum.
- `mlpDenseD` rows are the input-column index and its columns are the core's out
  half, so it is **out-split** and must not be summed.

## The RTL's reduce mechanism

`c2c/AllReduce.scala:28-62` filters the beats whose `tuser` is in `listOfTag`,
accumulates them with `acc_func` (`fp16acc16`) and emits one beat every
`numOfCore`-th **matching** beat. It **sums** — there is no division. The ring
(`c2c/AllGatherNode.scala`) interleaves the cores beat-by-beat, so consecutive
matching beats are the same logical element from core 0 and core 1.

`top/AllGatherSubModNew.scala:75` builds the reduce list as
`dotOut2NodeTag ++ List(resOut2NodeTag)` =

```
{ MLP_PRED_U_OUT 27, MLP_U_PROJ_OUT 24, MLP_G_PROJ_OUT 22,
  LOGITS_LN_SQR_OUT 32, LOGITS_PROJ_OUT 35, ATTN_PROJ_OUT 16 }
```

## Per-tag verdict

| tag | tensor / stream | split | summed | verdict |
|---|---|---|---|---|
| 0/1/2 | token in / prefill / decode | local half, frame-gathered | no | correct |
| 3 | `ATTN_LN_SQR_OUT` | never emitted (see below) | no | inert |
| 4 | `ATTN_LN_OUT` | full 4096, rolled per core | no | correct |
| 5/6/7 | Q / K / V | head-split, full 4096 in-cols | no | correct |
| 16 | `ATTN_PROJ_OUT` (attnO) | column-split partial | **yes** | correct |
| 20 | `MLP_LN_SQR_OUT` | never emitted | no | inert |
| 21 | `MLP_LN_OUT` | own 2048 half | no | correct |
| 22 | `MLP_G_PROJ_OUT` | column-split partial | **yes** | correct |
| 24 | `MLP_U_PROJ_OUT` | column-split partial | **yes** | correct |
| 25 | `MLP_UG` | full 12288, identical on both cores | no | correct |
| 27 | `MLP_PRED_U_OUT` | would be column-split | **yes** | correct, never emitted (sparse path disabled, `GenCfg.scala:114-117`) |
| 28 | `MLP_PRED_D_OUT` | out-split | no | correct, never emitted |
| 31 | `MLP_OUT` (active down proj + residual) | out-split, own 2048 | no | correct |
| 32 | `LOGITS_LN_SQR_OUT` | never emitted | yes | inert |
| 34 | `LOGITS_LN_OUT` | own 2048 half, plain order | no | correct |
| 35 | `LOGITS_PROJ_OUT` | column-split lm head | **yes** | correct |

No tag is summed when it must not be, and none that must be summed is missing.

## How the full-dim RMSNorm gets a full-dim sum of squares

This was the main open question, because a 4096-dim norm split across two cores
could silently normalise by 2048 (a √2 error per layer, compounding 36×).

- `top/NormSubModNew.scala:38-45` keeps only `lnInTagMap.last._1` (= 16) from
  `allReduceOut` and retags it `MLP_LN_OUT`; it keeps {0,1,2,31} from
  `allGatherOut` and retags them `ATTN_LN_OUT`. Both are muxed into **one**
  `norm/RMSNormFp32`.
- The streams carry **4096 beats** in both cases (attn-LN: a frame-level gather
  of the two 2048-column halves, `busdemux/BusInSubModNew.scala:232-244`,
  `c2c/AllGatherNode.scala:59-69`; MLP-LN: the reduce output, which is 4096 beats
  because attnO has 4096 out rows).
- `norm/RMSNormFp32.scala:31-52` accumulates all 4096 beats (`sqrCntOvf =
  sqrCnt === dim - 1`) and divides by `log2Up(dim)` = 4096.

So each layer normalises with the true 4096-element sum of squares. The
`[own][other]` gather order for attn-LN and the lm head is a deliberate packed
convention (core 1's attn scale and QKV columns are rolled by −2048,
`pack_weights.py:1048-1056`), verified against GGUF by the host executor.

## Residual and SwiGLU

- `attnO` (tag 16) partials are summed by the node; the residual is injected into
  exactly one core's channel group before the sum
  (`mlp/SerialResAdd.scala:80-83`, `flag = idCnt === id`), and the summed result
  is written back to the residual buffer once (`SerialResAdd.scala:88,105-113`).
  The un-summed gathered copies are discarded — the LN gather gate keeps only
  {0,1,2,31}. No double add.
- SwiGLU (`mlp/UGMul.scala:59,111-113`) taps tags 24 and 22 from
  `node.io.allReduceOut`, i.e. **post-reduce**. Correct.

## Latent traps (do not re-enable blindly)

1. Tags 3 (`ATTN_LN_SQR_OUT`) and 20 (`MLP_LN_SQR_OUT`) are **not** in the reduce
   list, and today they are never emitted: `GenCfg.scala:263-264` throws the
   `attnLnCfg` / `logitsLnCfg` packets, so no beat can carry 3 or 32. If the old
   `SquareSum` / `NormSubMod` path is ever re-enabled, a half-dim sum of squares
   would appear with no error message. `dotSqrTensorTag`
   (`cfgGen/Qwen3_8B.scala:148`) currently has no consumer.
2. The inert entries 32 and 27 in the reduce list cost nothing but signal intent
   that no longer holds. They were left in place deliberately: editing the list
   changes the netlist and would cost another 7.5 h synthesis for zero functional
   gain.
3. The `allgather_roll` convention is only enforced by the packer. If it changed,
   `NormSubModNew.scala:85` (attn-LN emits `dim` beats) and
   `norm/RMSNormFp32.scala:88` (`coreCnt === 0` for the lm head) would disagree
   silently — there is no RTL check.
