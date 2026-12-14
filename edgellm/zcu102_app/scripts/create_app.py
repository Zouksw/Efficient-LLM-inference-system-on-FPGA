r"""
Create and build the ZCU102 EdgeLLM bare-metal application component.

Prerequisites:
  1. scripts/create_platform.py has produced <ws>/zcu102_edgellm and its
     standalone BSP (stdout/stdin = psu_uart_0, xilffs enabled).
  2. Vitis Embedded toolchain present (aarch64-none-elf-gcc).

Run:
  call G:\BaiduNetdiskDownload\2026.1.1\Vitis\settings64.bat
  vitis -s F:\FPGA\edgellm\zcu102_app\scripts\create_app.py

Environment overrides:
  ZCU102_WS       workspace directory   (default .../zcu102_app/ws)
  ZCU102_PLATFORM platform name         (default zcu102_edgellm)
  ZCU102_XPFM     absolute path to an exported .xpfm; bypasses workspace lookup
  ZCU102_APP      application name      (default zcu102_edgellm_app)

Prints APP_BUILD_OK / APP_BUILD_FAILED so the caller has a stable marker.
"""

import glob
import os
import shutil
import sys
import vitis

APP_DIR = r"F:/FPGA/edgellm/zcu102_app"
WS = os.environ.get("ZCU102_WS", APP_DIR + "/ws").strip()
PLATFORM = os.environ.get("ZCU102_PLATFORM", "zcu102_edgellm").strip()
XPFM = os.environ.get("ZCU102_XPFM", "").strip()
APP = os.environ.get("ZCU102_APP", "zcu102_edgellm_app").strip()
DOMAIN = "standalone_psu_cortexa53_0"
SRC = APP_DIR + "/src"


def run():
    port = os.environ.get("ZCU102_PORT")
    client = vitis.create_client(
        workspace=WS,
        port=int(port) if port else None,
    )

    # The app component is created against the platform's exported .xpfm.
    # Prefer an explicit absolute path so the app can live in a clean workspace
    # while the platform stays in the build workspace.
    platform_dir = os.path.join(WS, PLATFORM)
    platform_export = os.path.join(platform_dir, "export", PLATFORM)
    xpfm_path = os.path.join(platform_export, PLATFORM + ".xpfm")
    if os.path.isdir(platform_export):
        # After a Vitis server restart the workspace repo file is not enough;
        # the server needs the exported platform directory registered again.
        try:
            client.add_platform_repos(platform_export)
            client.rescan_platform_repos(platform_export)
            print("platform repo added: %s" % platform_export)
        except Exception as exc:
            print("add_platform_repos failed (%s)" % exc)
        platform = xpfm_path if os.path.isfile(xpfm_path) else PLATFORM
    elif XPFM:
        platform = XPFM
    else:
        xpfms = glob.glob(
            os.path.join(platform_dir, "export", "**", "*.xpfm"), recursive=True
        )
        platform = xpfms[0] if xpfms else PLATFORM
    try:
        print("platforms = %s" % client.list_platforms())
    except Exception as exc:
        print("list_platforms failed (%s)" % exc)
    print("platform = %s" % platform)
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
        print("create_app_component failed (%s); opening existing component" % exc)
        app_obj = client.get_component(APP)

    # Source files. platform.c/h come from the 2026.1.1 hello_world template:
    # the standalone BSP no longer generates platform.h.
    for name in ("zcu102_sdk.c", "platform.c", "platform.h", "xtime_l.h"):
        try:
            app_obj.import_files(from_loc=SRC, files=[name], dest_dir_in_cmp="src")
            print("imported %s" % name)
        except Exception as exc:
            print("import %s skipped (%s)" % (name, exc))

    # Ship our linker script: 2 GiB low DDR, 1.79 GiB .bss, high DDR reserved.
    dst_ld = os.path.join(app_obj.component_location, "src", "lscript.ld")
    shutil.copyfile(os.path.join(SRC, "lscript.ld"), dst_ld)
    print("lscript.ld -> %s" % dst_ld)

    # Force a fresh CMake configure so aux_source_directory() sees new files.
    build_dir = os.path.join(app_obj.component_location, "build")
    if os.path.isdir(build_dir):
        shutil.rmtree(build_dir, ignore_errors=True)
        print("removed stale build dir")

    status = app_obj.build()
    print("APP_BUILD_STATUS=%r" % (status,))

    elfs = glob.glob(os.path.join(WS, APP, "build", "*.elf"))
    if not elfs:
        elfs = glob.glob(os.path.join(WS, APP, "**", "*.elf"), recursive=True)
    if elfs:
        for e in elfs:
            print("ELF=%s (%d bytes)" % (os.path.abspath(e), os.path.getsize(e)))
    else:
        print("ELF not found under %s/%s" % (WS, APP))

    ok = (status == 0) or ("SUCCESS" in str(status).upper()) or bool(elfs)
    if not ok:
        raise RuntimeError("app build failed: %r" % (status,))
    return app_obj


try:
    run()
    print("APP_BUILD_OK")
except Exception as exc:
    print("APP_BUILD_FAILED: %s" % exc)
    sys.exit(2)
finally:
    try:
        vitis.dispose()
    except Exception:
        pass
