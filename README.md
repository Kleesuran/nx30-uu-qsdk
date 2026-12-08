# nx30-uu-qsdk

将 **H3C 原厂固件（`h3c-bx54` 合作机型完整版）** 的网易 UU 加速器插件移植回 **OpenWrt QSDK（`ipq50xx/arm`, `armhf`）** 的完整方案、构建脚本与 `.ipk` 安装包。

**适用型号**：`H3C RT3000` / `H3C RW3000` / `H3C RC3000` / `H3C NX30`（IPQ5018 同平台方案）  
**已实测配套固件**：[FlyFish-go/H3C-RT3000-Product-R1](https://github.com/FlyFish-go/H3C-RT3000-Product-R1)（OpenWrt 21.02.7 QSDK）

相比网易官方通用的 `openwrt-arm` 插件，本项目保留了 **H3C 原厂合作机型完整权限**，已实测支持：
- 手机在移动网络下**跨公网远程唤醒（WoL）**局域网内计算机；
- PC / 主机游戏加速；
- 在 OpenWrt LuCI（`admin/apps` 及 `admin/services/uuplugin`）中直接访问 **H3C 原厂网易 UU Web 管理页**与本地服务启停控制；
- 与 OpenWrt 原生 `armhf` 运行环境完全隔离，零侵入、可一键完整卸载。

---

## 适用环境与版本兼容性

| 组件 / 条件 | 兼容要求 | 说明 |
| --- | --- | --- |
| **硬件平台** | **H3C RT3000 / RW3000 / RC3000 / NX30** | 基于高通 IPQ5018（`ipq50xx/arm`），闪存 `0:APPSBLENV` 分区保留原厂 `manucode` |
| **推荐 OpenWrt 版本** | **OpenWrt 21.02.x QSDK**（如 [H3C-RT3000-Product-R1](https://github.com/FlyFish-go/H3C-RT3000-Product-R1)） | 已实测完整通过，架构 `arm_cortex-a7_neon-vfpv4`，Kernel 5.4，`iptables` |
| **核心包 `h3c-uuplugin`** | `arm_cortex-a7_neon-vfpv4` + `kmod-tun` + `iptables` | 自带独立 musl 1.1.16 软浮点运行时，不挑宿主机 libc；若用于 OpenWrt 22.03+ 需确保已安装 `iptables-nft` 兼容层 |
| **界面包 `luci-app-h3c-uuplugin`** | OpenWrt **21.02+** 新版 JS LuCI | 基于 `menu.d` + `rpcd/acl.d` + `view/*.js`，兼容 21.02 / 22.03 / 23.05 / 24.10；不兼容 18.06 / 19.07 Lua LuCI |

---

## 目录结构

```text
nx30-uu-qsdk/
├── LICENSE                                    # MIT License（脚本与 LuCI 视图）
├── README.md                                  # 项目说明、安装指南与 FAQ
├── docs/
│   └── TECHNICAL.md                           # 固件拆包、ABI 隔离与移植技术详解
├── dist/
│   ├── h3c-uuplugin_1.0.0-1_arm_cortex-a7_neon-vfpv4.ipk
│   ├── luci-app-h3c-uuplugin_1.0.0-1_all.ipk
│   └── SHA256SUMS
├── packages/
│   ├── h3c-uuplugin/                          # 核心包（软浮点运行库 + 守护脚本 + procd 服务）
│   └── luci-app-h3c-uuplugin/                 # LuCI 控制界面与原厂 UU 管理页集成
└── scripts/
    ├── unpack_ubi.py                          # 纯 Python UBI v1 镜像拆包工具
    ├── extract_libs.sh                        # 从原厂 .ubi 固件重新提取依赖库与 monitor.sh
    └── build_ipk.sh                           # 一键打包 dist/*.ipk
```

---

## 快速安装（IPK）

1. 将 `dist/` 下的两个 `.ipk` 文件上传到路由器 `/tmp/`：
   ```sh
   scp dist/h3c-uuplugin_1.0.0-1_arm_cortex-a7_neon-vfpv4.ipk \
       dist/luci-app-h3c-uuplugin_1.0.0-1_all.ipk \
       root@192.168.10.1:/tmp/
   ```
2. 登录路由器执行安装：
   ```sh
   opkg install /tmp/h3c-uuplugin_1.0.0-1_arm_cortex-a7_neon-vfpv4.ipk \
                /tmp/luci-app-h3c-uuplugin_1.0.0-1_all.ipk
   ```
   > 如之前手动部署过同名文件，可加 `--force-overwrite` 覆盖由 `opkg` 统一接管。

3. **使用与绑定**：
   - 安装完成后服务会自动从 `0:APPSBLENV` 分区读取本机原厂 `manucode`（SN），从网易官方接口下载最新版 `h3c-bx54` `uuplugin` 并启动开机自启；
   - 打开 LuCI 的 `http://<路由器IP>/cgi-bin/luci/admin/apps` 即可看到 **「网易 UU 加速」** 入口（首次安装如未立即显示，退出 LuCI 重新登录刷新 `rpcd` 权限即可）；
   - 手机连接路由器 Wi-Fi，打开「网易 UU 加速器」App 绑定路由器，即可在移动网络下跨公网远程开机或加速 PC/主机。

---

## 常见问题（FAQ）

### 1. Linux 电脑被 UU 加速器识别成 Android（只能加速手游）怎么办？
由于 Linux 与 Android 内核的 IPv4 默认 TTL 均为 `64`，而 Windows 为 `128`，且部分 Linux 桌面使用静态 IP 未发送 Windows 的 DHCP Vendor ID（`MSFT 5.0`），`uuplugin` 会将 TTL=64 的设备推断为 Android。

在 **Linux 电脑本机** 将 IPv4 默认 TTL 改为 `128` 即可被识别为 Windows（对正常上网无任何副作用）：
```sh
echo 'net.ipv4.ip_default_ttl = 128' | sudo tee /etc/sysctl.d/99-uu-windows-ttl.conf
sudo sysctl --system
```
如果使用 DHCP 自动获取 IP，还可在 NetworkManager 中补充发送 `MSFT 5.0`：
```sh
nmcli connection modify "<你的连接名>" ipv4.dhcp-send-hostname yes ipv4.dhcp-vendor-class-identifier "MSFT 5.0"
```
修改后在路由器重启插件（`/etc/init.d/uuplugin restart`）并在手机端 UU App 刷新或重新绑定该设备即可。

### 2. 手动指定原厂 SN（`manucode`）
若路由器的 `0:APPSBLENV` 分区已被清空导致无法自动提取 `manucode`，可手动写入后重启服务：
```sh
echo "manucode=你的H3C原厂SN" > /usr/share/uu_h3c/h3c_info
/etc/init.d/uuplugin restart
```

---

## 卸载

```sh
opkg remove luci-app-h3c-uuplugin h3c-uuplugin
```
卸载脚本会自动停止并禁用服务，同时安全清理 `/lib/ld-musl-arm.so.1`、`/etc/ld-musl-arm.path` 及运行时缓存目录，不影响 OpenWrt 原有系统。

---

## 从源码重新构建 IPK

```sh
# （可选）从原厂 UBI 固件重新提取 5 个软浮点库与 monitor.sh
./scripts/extract_libs.sh /path/to/RT3000V100R015.bin.ubi

# 重新构建 dist/*.ipk 并刷新 SHA256SUMS
./scripts/build_ipk.sh
```

更多逆向分析细节与实现原理请参阅 [docs/TECHNICAL.md](docs/TECHNICAL.md)。

---

## 开源协议与声明

- 本项目自研的构建脚本、init 脚本与 LuCI 视图代码采用 [MIT License](LICENSE) 开源；
- `packages/h3c-uuplugin/files/usr/share/uu_h3c/lib/` 中包含的 5 个软浮点共享库为 **musl libc**（MIT）、**GCC Runtime**（GPLv3 + GCC Runtime Library Exception）及 **OpenSSL 1.1.1**（OpenSSL License）的预编译开源库产物，提取自 H3C RT3000 原厂固件；
- 网易 UU 加速器二进制程序（`uuplugin`、`xuplugin-guardian`）未包含在本仓库中，由路由器在安装启动后直接从网易官方服务器下载。本项目仅用于个人学习研究与自有硬件设备在开源固件下的合法功能恢复。
