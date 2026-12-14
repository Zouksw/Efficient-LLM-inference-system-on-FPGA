r"""
Create and build the ZCU102 EdgeLLM Vitis platform (Vitis 2026.1 embedded flow).

Environment overrides:
  ZCU102_WS       workspace directory            (default .../zcu102_app/ws)
  ZCU102_XSA      hardware handoff (.xsa)         (default build/export/edgellm_bd.xsa)
  ZCU102_PLATFORM platform component name        (default zcu102_edgellm)
  ZCU102_NO_BOOT  1 = do not generate FSBL/PMUFW (default 0)
  ZCU102_PMUFW    1 = request PMUFW boot domain  (default 1)

Run:
  call G:\BaiduNetdiskDownload\2026.1.1\Vitis\settings64.bat
  vitis -s F:\FPGA\edgellm\zcu102_app\scripts\create_platform.py

The script prints PLATFORM_SETUP_OK / PLATFORM_SETUP_FAILED because the
`vitis -s` runner does not always propagate Python exceptions as exit status.
"""

import os
import sys
import vitis

APP_DIR = r"F:/FPGA/edgellm/zcu102_app"
WS = os.environ.get("ZCU102_WS", APP_DIR + "/ws").strip()
XSA = os.environ.get("ZCU102_XSA", r"F:/FPGA/build/export/edgellm_bd.xsa").strip()
PLATFORM = os.environ.get("ZCU102_PLATFORM", "zcu102_edgellm").strip()
NO_BOOT = os.environ.get("ZCU102_NO_BOOT", "0") == "1"
PMUFW = os.environ.get("ZCU102_PMUFW", "1") == "1"
DOMAIN = "standalone_psu_cortexa53_0"


def run():
    if not os.path.isfile(XSA):
        raise RuntimeError("XSA not found: %s" % XSA)

    port = os.environ.get("ZCU102_PORT")
    client = vitis.create_client(
        workspace=WS,
        port=int(port) if port else None,
    )
    if port:
        client.log_level(level="DEBUG")

    print(
        "create_platform_component: name=%s no_boot_bsp=%s is_pmufw_req=%s"
        % (PLATFORM, NO_BOOT, PMUFW)
    )
    try:
        platform = client.create_platform_component(
            name=PLATFORM,
            hw_design=XSA,
            desc="ZCU102 EdgeLLM LLaMA2-7B AWQ4 datapath (S00_AXIL @ 0x1000000000)",
            os="standalone",
            cpu="psu_cortexa53_0",
            domain_name=DOMAIN,
            no_boot_bsp=NO_BOOT,
            fsbl_target="psu_cortexa53_0",
            is_pmufw_req=PMUFW,
            generate_dtb=False,
        )
    except Exception as exc:
        print("create_platform_component failed (%s); opening existing component" % exc)
        platform = client.get_component(PLATFORM)

    print("Platform object:", platform)
    dom = platform.get_domain(DOMAIN)

    # UART console. 2026.1.1 uses the 'standalone_' prefix; older 2026.1
    # builds accepted the bare names. Try both, prefixed first.
    for name in ("stdout", "stdin"):
        keys = ("standalone_" + name, name)
        for key in keys:
            try:
                dom.set_config("os", key, "psu_uart_0")
                print("set os %s = psu_uart_0" % key)
                break
            except Exception as exc:
                if key == keys[-1]:
                    raise
                print("set os %s not accepted, trying next" % key)

    # FATFS on the PS SD1 controller (first/only XSDPS instance in this design).
    try:
        dom.set_lib("xilffs")
        print("xilffs library added")
    except Exception as exc:
        print("xilffs already present (%s)" % exc)
    for key, value in (("XILFFS_fs_interface", "1"), ("XILFFS_use_lfn", "0")):
        try:
            dom.set_config("lib", key, value, lib_name="xilffs")
        except Exception:
            dom.set_config("lib", key.replace("XILFFS_", ""), value, lib_name="xilffs")
    print("xilffs configured (fs_interface=SD, use_lfn=0)")

    print("domain report:")
    dom.report()

    status = platform.build()
    print("PLATFORM_BUILD_STATUS=%s" % status)
    if "FAIL" in str(status).upper():
        raise RuntimeError("platform build failed: %s" % status)

    return platform


try:
    run()
    print("PLATFORM_SETUP_OK")
except Exception as exc:
    print("PLATFORM_SETUP_FAILED: %s" % exc)
    sys.exit(2)
finally:
    try:
        vitis.dispose()
    except Exception:
        pass
