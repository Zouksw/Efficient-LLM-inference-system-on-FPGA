#!/usr/bin/env python3
"""verify_net_image.py — 镜像侧核验 image.ub 的网络配置是否随构建生效（2026-11-12 网络上板）。

【历史工具】只针对已归档的 llama.cpp/PetaLinux 镜像；当前 EdgeLLM 裸机主线不用网络。
见 docs/archive/llama-backend/README.md。

检查两件事（复用同目录 tools/verify_fit_python3.py 的 FIT/cpio 解析）：
  1) DTB 分量：gem3 节点带固定 local-mac-address（00:0a:35:00:1e:53）、phy-handle、
     mdio 子节点 + ethernet-phy@c（compatible ethernet-phy-id2000.a231，即 TI DP83867——
     根因：dp83867 驱动无 OF 节点时 probe 返回 -ENODEV，兜底绑 Generic PHY，
     RGMII 延迟无人编程导致双向全错帧）；
  2) ramdisk 分量：etc/systemd/network/10-end0.network 在位且含 Name=end0 / 192.168.137.50/24
     （systemd-networkd 镜像内本已启用，此前只是无配置文件）。

用法：python3 tools/verify_net_image.py [image.ub 路径]   # 默认 WSL 侧 images/linux/image.ub
退出码：0 = 全部 PASS；1 = 任一 FAIL；2 = 结构错误。
"""

import gzip
import struct
import sys

sys.path.insert(0, __file__.rsplit("\\", 1)[0] if "\\" in __file__ else ".")
from verify_fit_python3 import parse_fdt, cpio_newc_names  # noqa: E402

EXPECT_MAC = "00:0a:35:00:1e:53"
EXPECT_IP = "192.168.137.50/24"


def main():
    image = (
        sys.argv[1]
        if len(sys.argv) > 1
        else "/home/ulin/plnx/zcu102_llm/images/linux/image.ub"
    )
    blob = open(image, "rb").read()
    fit = parse_fdt(blob)
    ok = True

    # --- ① DTB 分量：gem3 节点 ---
    fdts = [(p, props) for p, props in fit if "fdt" in p and "data" in props]
    nodes = parse_fdt(fdts[0][1]["data"])
    gem3 = [(p, pr) for p, pr in nodes if "ethernet@ff0e0000" in p]
    if not gem3:
        print("FAIL: gem3 节点不存在")
        return 1
    _, pr = gem3[0]
    print(f"[DTB] {gem3[0][0]}")
    mac = ":".join("%02x" % b for b in pr.get("local-mac-address", b""))
    print(f"  local-mac-address = {mac}")
    if mac == EXPECT_MAC:
        print("  PASS: MAC 已固定")
    else:
        print(f"  FAIL: MAC 期望 {EXPECT_MAC} 实得 {mac}")
        ok = False
    ph = pr.get("phy-handle")
    if ph:
        print(f"  phy-handle = <{struct.unpack('>I', ph)[0]:#x}>")
    else:
        print("  FAIL: 无 phy-handle")
        ok = False
    mdio = [
        q
        for q, _ in nodes
        if q.count("/") > 2 and q.rstrip("/").split("/")[-1] == "mdio"
    ]
    phy = [(q, qp) for q, qp in nodes if "ethernet-phy@" in q]
    print(f"  mdio 子节点: {mdio[0] if mdio else '无'}")
    if phy:
        comp = phy[0][1].get("compatible", b"").decode(errors="replace")
        print(f"  PHY 子节点: {phy[0][0]}  compatible = {comp}")
        if "ethernet-phy-id2000.a231" not in comp:
            print("  FAIL: PHY compatible 不是 ethernet-phy-id2000.a231")
            ok = False
    else:
        print("  FAIL: 无 ethernet-phy 子节点")
        ok = False

    # --- ② ramdisk 分量：networkd 配置 ---
    data = [props["data"] for p, props in fit if "ramdisk" in p and "data" in props][0]
    rootfs = gzip.decompress(data)
    entry = None
    for name, payload in cpio_newc_names(rootfs):
        if name.lstrip("./") == "etc/systemd/network/10-end0.network":
            entry = payload.decode(errors="replace")
            break
    if entry is not None:
        print("\n[rootfs] etc/systemd/network/10-end0.network: 在位")
        print("  " + entry.rstrip().replace("\n", "\n  "))
        if "Name=end0" in entry and EXPECT_IP in entry:
            print("  PASS: 持久 IP 配置正确")
        else:
            print(f"  FAIL: 内容异常（期望含 Name=end0 与 {EXPECT_IP}）")
            ok = False
    else:
        print("\n[rootfs] FAIL: 10-end0.network 不在镜像内（overlay 未生效）")
        ok = False

    print("\nRESULT:", "PASS" if ok else "FAIL")
    return 0 if ok else 1


if __name__ == "__main__":
    try:
        sys.exit(main())
    except SystemExit as exc:
        if exc.code not in (0, 1):
            print(f"ERROR: {exc}", file=sys.stderr)
            sys.exit(2)
