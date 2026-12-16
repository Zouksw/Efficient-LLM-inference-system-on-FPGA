r"""
Create and build the ZCU102 Qwen3-8B datapath platform (Vitis 2026.1 embedded).

This is a *private* platform for the Qwen datapath PS app.  It uses its own
workspace (default qwen/baremetal/ws/zcu102_qwen270) so it cannot collide with
edgellm/zcu102_app/ws, and it enables xilffs long file names so the SD card can
keep the names qwen_core0.bin / qwen_embed_fp16.bin / tokenizer.bin.

Hardware: the Qwen 270 MHz post-implementation XSA
(F:/FPGA/build/qwen3-8b/vivado/qwen_bd/qwen_270mhz.xsa).  The old default
build/export/edgellm_bd.xsa is the LLaMA2-7B EdgeLLM netlist and must never be
used for this platform (different BD / address map / FSBL).  Override with
ZCU102_XSA only when you intentionally build from another Qwen XSA.

Run:
  call F:\FPGA\scripts\vitis_app_env.bat
  set ZCU102_WS=F:/FPGA/qwen/baremetal/ws/zcu102_qwen270
  vitis -s F:\FPGA\qwen\baremetal\scripts\create_platform_dp.py

Environment:
  ZCU102_WS        workspace directory
  ZCU102_XSA       hardware handoff (default .../qwen_bd/qwen_270mhz.xsa)
  ZCU102_PLATFORM  platform component name (default zcu102_qwen270)
  ZCU102_NO_BOOT   1 = skip FSBL/PMUFW (default 0)

Prints PLATFORM_DP_SETUP_OK / PLATFORM_DP_SETUP_FAILED.
"""

import os
import sys

import vitis

APP_DIR = r"F:/FPGA/qwen/baremetal"
WS = os.environ.get("ZCU102_WS", APP_DIR + "/ws/zcu102_qwen270").strip()
XSA = os.environ.get(
    "ZCU102_XSA",
    r"F:/FPGA/build/qwen3-8b/vivado/qwen_bd/qwen_270mhz.xsa",
).strip()
PLATFORM = os.environ.get("ZCU102_PLATFORM", "zcu102_qwen270").strip()
NO_BOOT = os.environ.get("ZCU102_NO_BOOT", "0") == "1"
DOMAIN = "standalone_psu_cortexa53_0"


def run():
    if not os.path.isfile(XSA):
        raise RuntimeError("XSA not found: %s" % XSA)

    client = vitis.create_client(workspace=WS)
    print("workspace = %s" % WS)
    print("xsa       = %s" % XSA)

    try:
        platform = client.create_platform_component(
            name=PLATFORM,
            hw_design=XSA,
            desc="ZCU102 Qwen3-8B EdgeLLM datapath PS runtime",
            os="standalone",
            cpu="psu_cortexa53_0",
            domain_name=DOMAIN,
            no_boot_bsp=NO_BOOT,
            fsbl_target="psu_cortexa53_0",
            is_pmufw_req=True,
            generate_dtb=False,
        )
        print("created platform component: %s" % PLATFORM)
    except Exception as exc:
        print("create_platform_component failed (%s); opening existing" % exc)
        platform = client.get_component(PLATFORM)

    dom = platform.get_domain(DOMAIN)

    for name in ("stdout", "stdin"):
        for key in ("standalone_" + name, name):
            try:
                dom.set_config("os", key, "psu_uart_0")
                print("set os %s = psu_uart_0" % key)
                break
            except Exception as exc:
                if key == name:
                    raise
                print("set os %s not accepted, trying next" % key)

    try:
        dom.set_lib("xilffs")
        print("xilffs library added")
    except Exception as exc:
        print("xilffs already present (%s)" % exc)

    # fs_interface=SD, long file names on (qwen_core0.bin, ...).
    for key, value in (
        ("XILFFS_fs_interface", "1"),
        ("XILFFS_use_lfn", "1"),
    ):
        try:
            dom.set_config("lib", key, value, lib_name="xilffs")
        except Exception:
            dom.set_config("lib", key.replace("XILFFS_", ""), value, lib_name="xilffs")
    print("xilffs configured (fs_interface=SD, use_lfn=1)")

    status = platform.build()
    print("PLATFORM_BUILD_STATUS=%r" % (status,))
    if "FAIL" in str(status).upper():
        raise RuntimeError("platform build failed: %r" % (status,))

    xpfms = []
    for root, _dirs, files in os.walk(os.path.join(WS, PLATFORM, "export")):
        for f in files:
            if f.endswith(".xpfm"):
                xpfms.append(os.path.join(root, f))
    for p in xpfms:
        print("XPFM=%s" % os.path.abspath(p))
    if not xpfms:
        raise RuntimeError("no .xpfm exported under %s/export" % PLATFORM)

    return platform


try:
    run()
    print("PLATFORM_DP_SETUP_OK")
except Exception as exc:
    print("PLATFORM_DP_SETUP_FAILED: %s" % exc)
    sys.exit(2)
finally:
    try:
        vitis.dispose()
    except Exception:
        pass
