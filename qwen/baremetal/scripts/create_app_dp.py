r"""
Create and build the Qwen3-8B datapath PS application (Vitis 2026.1).

Prerequisites:
  1. scripts/create_platform_dp.py produced <WS>/zcu102_qwen270 (+ BSP, FSBL,
     PMUFW) from build/qwen3-8b/vivado/qwen_bd/qwen_270mhz.xsa with xilffs
     use_lfn=1.
  2. Vitis Embedded 2026.1.1 environment is loaded.

Run:
  call F:\FPGA\scripts\vitis_app_env.bat
  set ZCU102_WS=F:/FPGA/qwen/baremetal/ws/zcu102_qwen270
  vitis -s F:\FPGA\qwen\baremetal\scripts\create_app_dp.py

Environment:
  ZCU102_WS        workspace directory   (default .../ws/zcu102_qwen270)
  ZCU102_XPFM      absolute .xpfm path    (default: searched under WS)
  ZCU102_PLATFORM  platform name          (default zcu102_qwen270)
  ZCU102_APP       application name       (default qwen_dp)

The app uses src/lscript_dp.ld, copied over the component's generated
src/lscript.ld, so every section lands in the free DDR window above the two
model images.  Prints APP_DP_BUILD_OK / APP_DP_BUILD_FAILED and ELF=/TEXT=/BSS=.
"""

import glob
import os
import re
import shutil
import sys

import vitis

APP_DIR = r"F:/FPGA/qwen/baremetal"
SRC = APP_DIR + "/src"
WS = os.environ.get("ZCU102_WS", APP_DIR + "/ws/zcu102_qwen270").strip()
PLATFORM = os.environ.get("ZCU102_PLATFORM", "zcu102_qwen270").strip()
XPFM = os.environ.get("ZCU102_XPFM", "").strip()
APP = os.environ.get("ZCU102_APP", "qwen_dp").strip()
DOMAIN = "standalone_psu_cortexa53_0"

SOURCES = ["platform.c", "qwen_dp_main.c", "qwen_tokenizer.c"]
HEADERS = ["platform.h", "xtime_l.h", "qwen_tokenizer.h"]


def rewrite_user_config(cmp_dir):
    path = os.path.join(cmp_dir, "src", "UserConfig.cmake")
    if not os.path.isfile(path):
        print("UserConfig.cmake not found, leaving as generated: %s" % path)
        return
    with open(path, encoding="utf-8") as fh:
        text = fh.read()

    block = "set(USER_COMPILE_SOURCES\n" + "".join('"%s"\n' % s for s in SOURCES) + ")"
    text, n = re.subn(
        r"set\(USER_COMPILE_SOURCES.*?\n\)", block, text, count=1, flags=re.S
    )
    if n != 1:
        print("WARNING: could not rewrite USER_COMPILE_SOURCES")
    text = text.replace(
        "set(USER_COMPILE_OPTIMIZATION_LEVEL -O0)",
        "set(USER_COMPILE_OPTIMIZATION_LEVEL -O2)",
    )
    with open(path, "w", encoding="utf-8") as fh:
        fh.write(text)
    print("rewrote UserConfig.cmake: sources=%s" % ",".join(SOURCES))


def install_linker_script(cmp_dir):
    dst = os.path.join(cmp_dir, "src", "lscript.ld")
    shutil.copyfile(os.path.join(SRC, "lscript_dp.ld"), dst)
    print("installed lscript.ld from src/lscript_dp.ld (%d B)" % os.path.getsize(dst))


def run():
    client = vitis.create_client(workspace=WS)

    if XPFM:
        platform = XPFM
    else:
        xpfms = glob.glob(
            os.path.join(WS, PLATFORM, "export", "**", "*.xpfm"), recursive=True
        )
        platform = xpfms[0] if xpfms else PLATFORM
    print("platform  = %s" % platform)
    print("workspace = %s" % WS)

    try:
        app_obj = client.create_app_component(
            name=APP,
            platform=platform,
            domain=DOMAIN,
            template="empty_application",
        )
        print("created app component: %s" % APP)
    except Exception as exc:
        print("create_app_component failed (%s); opening existing" % exc)
        app_obj = client.get_component(APP)

    for name in SOURCES + HEADERS:
        try:
            app_obj.import_files(from_loc=SRC, files=[name], dest_dir_in_cmp="src")
            print("imported %s" % name)
        except Exception as exc:
            print("import %s skipped (%s)" % (name, exc))

    cmp_dir = app_obj.component_location
    install_linker_script(cmp_dir)
    rewrite_user_config(cmp_dir)

    build_dir = os.path.join(cmp_dir, "build")
    if os.path.isdir(build_dir):
        shutil.rmtree(build_dir, ignore_errors=True)
        print("removed stale build dir")

    status = app_obj.build()
    print("APP_BUILD_STATUS=%r" % (status,))

    elfs = glob.glob(os.path.join(WS, APP, "build", "*.elf"))
    if not elfs:
        elfs = glob.glob(os.path.join(WS, APP, "**", "*.elf"), recursive=True)
    if not elfs:
        raise RuntimeError("ELF not found under %s/%s" % (WS, APP))
    elf = os.path.abspath(elfs[0])
    print("ELF=%s (%d bytes)" % (elf, os.path.getsize(elf)))

    ok = (status == 0) or ("SUCCESS" in str(status).upper())
    if not ok:
        raise RuntimeError("app build failed: %r" % (status,))
    return app_obj, elf


try:
    run()
    print("APP_DP_BUILD_OK")
except Exception as exc:
    print("APP_DP_BUILD_FAILED: %s" % exc)
    sys.exit(2)
finally:
    try:
        vitis.dispose()
    except Exception:
        pass
