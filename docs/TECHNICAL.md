# H3C RT3000 / RW3000 / RC3000 / NX30 原厂 UU 加速插件移植到 OpenWrt QSDK 技术文档

本文记录从 H3C 原厂 UBI 固件拆包分析、软/硬浮点 ABI 隔离运行机制、原厂 SN 提取、LuCI 原厂页面集成到 `.ipk` 打包验证的完整技术细节。

**实测硬件与固件**：H3C RT3000 / RW3000 / RC3000 / NX30，刷入 [FlyFish-go/H3C-RT3000-Product-R1](https://github.com/FlyFish-go/H3C-RT3000-Product-R1)（OpenWrt 21.02.7 QSDK）。

---

## 1. 背景与问题

在 H3C NX30 / RT3000（高通 IPQ5018 / `ipq50xx`）刷入第三方 OpenWrt 21.02.7（QSDK）后，虽然可以直接安装网易 UU 官方通用版插件（`type=openwrt-arm`），但网易服务端会根据插件上报的 `type` 与机型标识下发不同的功能集：
- 通用 `openwrt-arm` 版存在功能阉割（如不支持通过 App 跨公网远程唤醒局域网计算机 WoL、部分 PC 游戏加速入口受限）；
- H3C 原厂 `h3c-bx54` 合作机型版内置完整的 `uu_router_messages.Wol` / `WolReply` 模块以及合作机型加速权限。

本项目的目标是在**不修改 OpenWrt 原生系统库**的前提下，将 H3C 原厂 `h3c-bx54` 版 UU 插件完整移植回 OpenWrt QSDK。

---

## 2. 原厂固件拆包与机制分析

### 2.1 UBI 固件结构
原厂固件（例如 `RT3000V100R015.bin.*.ubi`）为标准 **UBI v1 镜像**：
- PEB 大小：`128 KiB`（`131072` 字节），`vid_hdr_offset = 2048`，`data_offset = 4096`，LEB 大小 `126976` 字节；
- 包含 4 个有效卷：
  - `0: kernel`（FIT/DTB 内核镜像）
  - `1: wifi_fw`（SquashFS v4.0 xz）
  - `2: bt_fw`（SquashFS v4.0 xz）
  - `3: ubi_rootfs`（SquashFS v4.0 xz，OpenWrt Chaos Calmer 15.05.1 `ipq/ipq50xx`）

可使用本项目自带的纯 Python 脚本 `scripts/unpack_ubi.py` 直接解出所有卷，无需安装 `ubi_reader`。

### 2.2 原厂 UU 插件加载链路
拆包 `3_ubi_rootfs.bin` 后确认，原厂固件**并未静态打包 `uuplugin` 可执行文件**，而是通过以下链路动态拉取与守护：

1. `/bin/mainproc`（`mp_UU_gamebooster_init`）与 `/lib/libmwopenrpc.so` 创建 `/var/tmp/uu/`、写入 `/var/tmp/uu/h3c_info`，并将 `/etc/monitor.sh` 复制到 `/var/tmp/uu/monitor.sh` 后后台启动；
2. `/etc/monitor.sh` 读取 `manucode`（优先 `/var/tmp/uu/h3c_info`，其次 `/proc/manufactory/factoryinfo`），请求网易接口：
   ```text
   https://router.uu.163.com/api/plugin?type=h3c-bx54&sn=<manucode>
   ```
3. 下载返回的 `uu.tar.gz`（含 `uuplugin`、`xuplugin-guardian`、`uu.conf`），校验 MD5 后解压至 `/var/tmp/uu/` 并运行 `uuplugin /var/tmp/uu/uu.conf`；
4. 原厂 Web 服务器 `/bin/webs` 中的 `GetUUBoosterURL` 拼接出 H3C 专属网易 UU 管理页：
   ```text
   https://router.uu.163.com/h3c/#/acce?type=h3c&gwSn=<manucode>
   ```

> 注：原厂固件中的 `/bin/h3cgamebooster` 是 H3C 自身的本地游戏加速列表检测进程（强依赖 `libmwopenrpc.so`），与网易 UU 插件无关，无需移植。

---

## 3. 核心难题与解决：ARM 软/硬浮点 ABI 隔离

### 3.1 ABI 冲突原因
- **原厂固件与 `h3c-bx54` 的 `uuplugin`**：
  - `ELF 32-bit LSB shared object, ARM, EABI5, soft-float ABI`
  - 动态链接器：`/lib/ld-musl-arm.so.1`
- **目标 OpenWrt 21.02 QSDK**：
  - `armv7l`, `arm_cortex-a7_neon-vfpv4`, **hard-float ABI**
  - 动态链接器：`/lib/ld-musl-armhf.so.1`

由于软浮点与硬浮点在函数调用时的浮点参数传递约定不同，原厂 `uuplugin` 不能直接链接 OpenWrt 的 `armhf` 共享库。

### 3.2 零冲突隔离方案
在 Linux ARMv7 内核上，**系统调用（syscall）ABI 对软/硬浮点是完全一致的**，差异仅限于用户态动态链接器与共享库。利用 musl libc 的架构隔离机制：

| 组件 | OpenWrt 原生（armhf） | 移植的 H3C UU（soft-float arm） |
| --- | --- | --- |
| 动态链接器 | `/lib/ld-musl-armhf.so.1` | `/lib/ld-musl-arm.so.1` → `/usr/share/uu_h3c/lib/libc.so` |
| 库搜索配置 | `/etc/ld-musl-armhf.path`（默认 `/lib:/usr/lib`） | `/etc/ld-musl-arm.path`（仅 `/usr/share/uu_h3c/lib`） |
| 共享库目录 | `/lib`, `/usr/lib`（完全不动） | `/usr/share/uu_h3c/lib/` |

经 `readelf -d` 检查，`uuplugin` 与其派生的 `xuplugin-guardian` 两个二进制的全部传递依赖仅包含 **5 个软浮点 `.so` 文件**（未压缩约 4.4MB，打包成 `.ipk` 仅 1.8MB）：
1. `libc.so`（musl 1.1.16 arm）
2. `libgcc_s.so.1`
3. `libstdc++.so.6.0.21`（+ 软链 `libstdc++.so.6`）
4. `libssl.so.1.1`
5. `libcrypto.so.1.1`

由于两者动态链接器路径与 `.path` 文件名完全不同：
- OpenWrt 所有系统进程继续走 `/lib/ld-musl-armhf.so.1`，**零影响**；
- `uuplugin` 以及由它 `exec` 启动的子进程 `xuplugin-guardian` 会自动走 `/lib/ld-musl-arm.so.1` 并仅加载 `/usr/share/uu_h3c/lib/` 中的软浮点库。

---

## 4. 原厂 SN（`manucode`）自动提取

刷入 OpenWrt QSDK 后，原厂内核导出的 `/proc/manufactory/factoryinfo` 不再存在，但闪存中的 U-Boot 环境变量分区 **`0:APPSBLENV`**（通常为 `mtd10`）仍然保留着原厂烧录的 `manucode=...`。

本项目的 `/etc/init.d/uuplugin` 在启动时执行 `ensure_h3c_info()`：
1. 若 `/usr/share/uu_h3c/h3c_info` 中已存在非空 `manucode=`，直接使用（支持用户手动覆写）；
2. 否则尝试从 `/proc/manufactory/factoryinfo` 读取；
3. 否则解析 `/proc/mtd` 定位 `"0:APPSBLENV"` 对应的 `mtdX`，通过 `strings`（或 `grep -ao`）自动提取 `manucode=` 并持久化写入 `/usr/share/uu_h3c/h3c_info`；
4. 启动时将其复制到 `/var/tmp/uu/h3c_info`，供 `monitor.sh` 与 `uuplugin` 读取。

同时对原厂 `monitor.sh` 做了两处微调：
- 将插件备份目录从易失的 `/var/tmp/plugmnt/uu` 调整为持久化的 `/usr/share/uu_h3c/plugmnt/uu`（并在 `/var/tmp/plugmnt` 建立软链兼容），避免每次重启路由器重复从公网下载；
- 修复了原厂脚本自动更新清理时的 `grep -v "${H3C_INFO}"` 缺陷（改为 `grep -v "h3c_info"`），防止在线更新插件时误删 `/var/tmp/uu/h3c_info`。

---

## 5. LuCI 与原厂页面集成

`luci-app-h3c-uuplugin` 提供 3 个标准 LuCI 文件：
- `/usr/share/luci/menu.d/luci-app-uuplugin.json`：注册菜单 `admin/services/uuplugin`（标题 `网易 UU 加速`）。在 `luci-theme-7dollar` 主题下，`admin/services/*` 会自动作为应用磁贴出现在 `cgi-bin/luci/admin/apps` 中；在标准 Bootstrap 主题下则出现在 `Services` 菜单中；
- `/usr/share/rpcd/acl.d/luci-app-uuplugin.json`：授予读取运行状态、版本、SN 及执行 `/etc/init.d/uuplugin` 启停的最小 `rpcd` 权限；
- `/www/luci-static/resources/view/uuplugin/index.js`：前端视图，展示实时 PID / 版本 / SN、启停重启按钮、内嵌原厂 `https://router.uu.163.com/h3c/#/acce?type=h3c&gwSn=<SN>` 的 `<iframe>` 以及新标签页直达按钮。

---

## 6. 远程唤醒（WoL）与 QCA NSS/ECM 说明

- **跨公网远程开机原理**：`uuplugin` 启动后与网易 UU 云端维持长连接并在局域网监听控制端口（`16363`、`14554`）。当手机在移动网络下通过 UU App 下发唤醒指令时，指令经网易云端下发至路由器上的 `uuplugin`（`uu_router_messages.Wol`），再由路由器在局域网广播 Magic Packet 唤醒目标主机，无需路由器拥有公网 IP。
- **高通 NSS / ECM 硬件加速兼容性**：QSDK 默认加载 `qca_nss_drv` 与 `ecm`。`uuplugin` 通过 `iptables` 与 `/dev/net/tun` 接管被加速终端的指定游戏流量。若个别游戏出现加速未命中，可在「硬件加速」页面排查 ECM 规则或检查 `iptables -t mangle -L -nv` 中的 UU 规则命中计数。

---

## 7. Linux 客户端被识别为 Android 的原理与伪装

`uuplugin` 内部的设备识别模块（`device_manager.cpp` / `dhcp_record.cpp`）综合 `dhcp_vendor_id`、`dhcp_hostname` 以及 IP 包 TTL（`dhcp_ttl` / `dns_ttl` / `tcp_ttl`）判断终端操作系统类型：
- **TTL = 128** 或 DHCP Vendor Class ID 含 `MSFT` → 识别为 `windows` / `may_be_windows`；
- **TTL = 64**（且无 Windows DHCP 特征）→ 推断为 `android` / `may_be_android`。

Linux 桌面系统默认 `net.ipv4.ip_default_ttl = 64`，若同时使用静态 IP 未发送 DHCP 报文，就会被归类为 Android。在 Linux 客户端设置 `net.ipv4.ip_default_ttl = 128`（可选配合 DHCP Vendor ID `MSFT 5.0`）并刷新 UU 设备列表，即可被正确识别为 Windows 并开启 PC 游戏加速。

---

## 8. 排查与常用调试命令

```sh
# 查看服务与守护进程状态
ps | grep -E 'monitor\.sh|uuplugin|xuplugin' | grep -v grep

# 查看插件版本与硬件标识（正常应显示 hw: h3c）
/var/tmp/uu/uuplugin -v

# 查看提取到的原厂 SN
cat /usr/share/uu_h3c/h3c_info

# 查看监听端口（16363 / 14554）
netstat -tulnp | grep -E 'uuplugin|xuplugin'

# 查看运行日志
logread | grep -iE 'uu|monitor'
```
