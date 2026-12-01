# WiFi7-Lab · Wi-Fi 7 全能力实验室模块

**语言：简体中文（当前） | [English](README_EN.md)**

面向 Xiaomi `pudding`、Qualcomm `peach_v2` 的 KernelSU / Magisk 无线功能实验室模块。v1.5 起从"只读诊断"升级为**全能力开放 + 全参数可调**：监管域（任意 ISO 国家码 / 00 世界域）、发射功率（自动 / 固定 dBm）、WCNSS 驱动配置覆盖、regdb 监管数据库替换，全部做成可配置项，随时修改、随时回滚，**不锁死在任何参数上**。

**当前版本：v1.6.5** · [下载 Release](https://github.com/E3N-glotm/WiFi7-Lab-Safe/releases)

## v1.6.x 实测结论（Xiaomi pudding / qca_cld3_peach_v2，逐项真机验证）

默认配置已改为 **AR**（`COUNTRY_PROFILE=CUSTOM` + `COUNTRY_CODE=AR`）：实测它是本机唯一同时满足「无 DFS、无 NO‑IR、6 GHz 全开」的域。装机重启后的实时回读：

| 频段 | 启用 | DFS | NO‑IR | 说明 |
| --- | --- | --- | --- | --- |
| 2.4 GHz | **13** / 14 | 0 | 0 | ch14 仅日本 MKKA 域有，且该域功率更低、无 6 GHz |
| 5 GHz | **27** / 28 | 0 | 0 | ch120‑144 与 ch149‑173 全部开放，上限 **36 dBm** |
| 6 GHz | **58** / 60 | 0 | 0 | 320 MHz 权限在域内；监管上限 24 dBm（硬件能力 36 dBm） |

- **不靠换国家码解锁**：v1.6.3 起只在 framework 层 `force-country-code`，**不再 rmmod/insmod 重建驱动**。这同时修掉了 v1.5.1 自锁方式导致的「装模块后重启，已保存的 Wi‑Fi 不再自动连接」——重建接口会让 framework 的 saved-network 自动关联失效（已跨 4 次 cold boot 验证自动连接恢复）。
- **regdb 文件改写默认关闭**（`REGDB_UNLOCK=0`）。冷启动 A/B 实测：固件实际加载的是 **`regdb_xiaomi.bin`**（不是 `regdb.bin`），并且会校验其内容——**任何朴素改字节都会让 WLAN 起不来**（两种互不相关的单点改动都复现）。所以上表的能力来自驱动按 alpha2 渲染的内置监管表，而不是编辑文件。校验和仍未破解，细节见 `notes/v1.6-regdb-anomaly-findings.md`。
- **已知未解**：5 GHz ch177（5885 MHz）是记录 flag 抑制（放宽频率边界后仍 disabled），非边界受限。
- **功率语义**：默认 `TX_POWER_MODE=auto`，即**上限拉满、实际发射由驱动按链路自行调节**（实测同一 ch36/80 MHz 链路上读到过 8 与 23 dBm），不是恒满功率。这台 self-managed PHY 的 nl80211 `set txpower`（auto/fixed 都一样）会被驱动拒绝（I/O error ‑5），v1.6.5 起只在模块确实设置过 fixed 时才尝试恢复，并在被拒时如实标注「功率模式无法经该接口验证」，不再谎报成功、也不再产生误导性的每次开机报错。
- `iw reg get` 里会出现一条 `(5490 - 13313 @ 50)` 的异常宽窗规则：它是 stock 固件自带的，且**承重**（ch120/124/128 仅由它覆盖），5 GHz 仍报告支持 160 MHz，故保留不改。

> [!CAUTION]
> **仅用于学习、研究及合规实验。** 开放所有能力后，使用无线频谱应自行遵守当地 DFS、AFC、信道、室内/室外及发射功率规定。模块只负责把能力和参数交到你的手里，最终生效以驱动实际接受的状态为准——诊断导出里的每个数值都是**实时回读**，不是配置文件的回显。

## v1.5 能力层（全部可配置、可回滚）

| 控制项 | 配置键 | 说明 |
| --- | --- | --- |
| 监管域 / 国家码 | `COUNTRY_PROFILE` | `SYSTEM` / `US` / `CA` / `CN` / `JP` / `00`（世界域）/ `CUSTOM` + `COUNTRY_CODE`。哪些 6 GHz / 320 MHz / DFS 信道存在，由所选国家的监管数据库决定 |
| 发射功率 | `TX_POWER_MODE` / `TX_POWER_MBM` | `auto` = 交给监管域/驱动；`fixed` = 用 nl80211 强制固定功率（millibel，100 = 1 dB，24000 = 24 dBm）。自管理 PHY 可能拒绝/钳位，一切以回读为准 |
| WCNSS 驱动配置 | `WCNSS_INJECT` | 把 `$MODDIR/wcnss/*.ini` 合并到 `/data/vendor/wifi/`（qcacld 驱动优先读取的路径），覆盖单个键而不重建整个文件；用户键**插入到 vendor 文件的 `END` 标记之前**（qcacld 不读 END 之后的内容） |
| regdb 监管数据库 | `REGDB_MOUNT` + `$MODDIR/regdb.bin`（bind‑mount）；`REGDB_UNLOCK` + `regdb_unlock.sh`（就地改写） | bind‑mount 不改 vendor 分区、卸载即还原；就地改写默认关闭，因为本机固件校验所加载的 `regdb_xiaomi.bin`，朴素改写会让 WLAN 起不来 |
| 驱动重载（免重启） | `FORCE_WIFI_TOGGLE` | WCNSS/regdb 改动后 Wi-Fi 开关一次让驱动重读配置（只断 Wi-Fi，不断蜂窝/以太网，不重启）；留 0 则下次开机生效 |
| EHT / MLO / 6 GHz 厂商开关 | `KEEP_EHT` / `KEEP_MLO` | 仅当 ROM 暴露对应属性时才应用，不凭空创建 |

默认配置给**最开放的合理基线**（`COUNTRY_PROFILE=US` 保证 6 GHz / 320 MHz 在监管域内），其余能力开关默认打开但保持安全（`TX_POWER_MODE=auto`、`FORCE_WIFI_TOGGLE=0`）。想怎么调就改 `/data/adb/wifi7_lab_safe.conf` 或用 `profile.sh`，然后 `action.sh` 立即生效并导出诊断。

## v1.5.1 修复（均在验证机上先复现再修）

- **发射功率此前被静默跳过**：本机 `iw phy` 输出的是 `Wiphy phy0` 而非 `phy#0`，PHY 序号识别不到，fixed/auto 功率根本没发到驱动。现两种写法都识别；self-managed PHY 的 nl80211 拒绝（I/O error -5）会连同回读值一起如实记录，不再谎报成功。
- `TX_POWER_MODE` 切回 `auto` 现在真正执行 `iw phy <phy> set txpower auto`（之前只返回成功、没调驱动）。
- **WCNSS 覆盖此前追加在 `END` 之后被解析器忽略**；现插入到 `END` 之前，注入键才真正到达驱动。
- regdb 目标识别补上本机的板级目录布局（`/vendor/firmware_mnt/image/<board>/regdb.bin`），bind-mount 现在能找到。
- 信道汇总此前按 `* NNNN MHz` 匹配，对真实小数表（`* 2412.0 MHz`）恒为 0；现已正确计数。
- `ENABLE_DIAGNOSTICS=0` 现在真正跳过诊断导出。
- `REQUEST_DISABLE_DFS_AFC=1` 不再空转：向注入的 WCNSS ini 下发厂商已确认的 DFS 键（驱动保留最终决定权，以导出信道表为准）。
- 诊断导出现新增**逐频段监管功率上限表**（取自 `iw reg get`，含 DFS / NO-IR / NO-OUTDOOR / PASSIVE 标记），00 / US / CN 的功率与限制差异一屏可读。

## 主要功能

- 检测已存在的 EHT（802.11be）/MLO 厂商属性，**只有接口存在才应用对应配置**，不凭空创建其他 ROM 没有的属性。
- 核查 6 GHz、320 MHz、TWT、NAN / Wi-Fi Aware、TDLS、漫游、波束成形和 MLO 等能力。
- 读取 Android Framework 与驱动/PHY 报告的国家码；输出信道、DFS 和 PHY 频率表。
- 支持 `SYSTEM`、`US`、`CA`、`CN`、`JP`、`00`（世界域）和自定义国家码请求，所有结果以设备驱动实际接受的状态为准。
- **Magisk 模块列表直接显示驱动国家码、系统国家码、请求配置、TX 功率回读及一致性状态**；启动和点击操作按钮后刷新，默认每 300 秒进行一次只读刷新。只有值发生变化时才更新显示。

## 配置与用法

运行时配置：`/data/adb/wifi7_lab_safe.conf`。默认仓库配置为：

```ini
COUNTRY_PROFILE=CUSTOM
COUNTRY_CODE=AR            # 实测本机最开放的无 DFS / 无 NO-IR 域
KEEP_EHT=1
KEEP_MLO=1
VERIFY_DRIVER_COUNTRY=1
ENABLE_DIAGNOSTICS=1
COUNTRY_STATUS_REFRESH_SEC=300
TX_POWER_MODE=auto         # 上限拉满，实际发射由驱动按链路调节
TX_POWER_MBM=24000
WCNSS_INJECT=1
REGDB_MOUNT=1              # bind-mount 只有在 $MODDIR/regdb.bin 存在时才动作
REGDB_UNLOCK=0             # 就地改写默认关闭：固件校验 regdb_xiaomi.bin
FORCE_WIFI_TOGGLE=0
DRIVER_COUNTRY_LOCK=0      # 1 = 额外 rmmod/insmod 钉住国家码（会重建接口）
DRIVER_LOCK_PREFER_FRAMEWORK=1
```

Root 终端使用实际支持的配置文件与脚本：

```sh
# 国家 / 监管域
sh /data/adb/modules/wifi7_lab_safe/profile.sh US
sh /data/adb/modules/wifi7_lab_safe/profile.sh 00
sh /data/adb/modules/wifi7_lab_safe/profile.sh CUSTOM US

# 发射功率
sh /data/adb/modules/wifi7_lab_safe/profile.sh tx auto
sh /data/adb/modules/wifi7_lab_safe/profile.sh tx fixed 27000    # 27 dBm

# WCNSS 覆盖 / regdb 替换
sh /data/adb/modules/wifi7_lab_safe/profile.sh wcnss /sdcard/Download/my_keys.ini
sh /data/adb/modules/wifi7_lab_safe/profile.sh regdb /sdcard/Download/regdb.bin

# 驱动重载开关
sh /data/adb/modules/wifi7_lab_safe/profile.sh toggle 1

# 回滚（TX 功率 / WCNSS / regdb 全部还原）
sh /data/adb/modules/wifi7_lab_safe/profile.sh reset

# 查看当前能力控制状态
sh /data/adb/modules/wifi7_lab_safe/profile.sh show

# 应用并导出诊断
sh /data/adb/modules/wifi7_lab_safe/action.sh
```

检查诊断报告时，优先确认 Framework 与驱动是否一致；**界面显示 US 不等于 PHY 实际启用了 6 GHz 或 320 MHz，TX 回读也不等于监管域允许的最大功率**——具体以导出的 PHY 信道表和当地法规为准。

### Magisk 界面直接查看（v1.5）

安装并重启后，进入 Magisk → 模块，模块说明会显示类似：

```text
驱动:US | 系统:US | 请求:US | TX:30dBm [一致]
```

- **驱动**来自 `iw reg get` 中的 self-managed PHY 读取结果，不直接复制配置文件。
- **系统**是 `cmd wifi get-country-code` 的返回值；**请求**表示模块的目标配置，`SYSTEM` 显示"系统自动"，`00` 显示"00(未指定)"。
- **TX** 是 nl80211 接口实时回读的发射功率（dBm）。
- 如果驱动和系统不同、请求尚未落实、或无法读取驱动，会分别显示"不一致""请求未生效""未验证"，不会把请求值假装成生效值。
- 默认 300 秒只读检查一次，不会定时重新应用配置；可设为 `COUNTRY_STATUS_REFRESH_SEC=0` 禁用轮询。

## 限制与回退

v1.5 提供的是**能力与参数的完整控制权**：可请求世界域（00）、可强制固定发射功率、可用 WCNSS 覆盖和 regdb bind-mount 改变驱动看到的监管表。这些操作都是可逆的：

> v1.6 的重要修正是**边界认知**：本机的监管能力上限由「驱动渲染哪个 alpha2」决定，而不是由能否编辑 regdb 文件决定。把 `REGDB_UNLOCK` 打开去做朴素改写，在本机得到的不是解锁而是 WLAN 无法上电（已实测并保留 stock 备份，可回退）。

- `profile.sh reset` 还原 TX 功率 / WCNSS 覆盖 / regdb 挂载。
- `uninstall.sh`（随卸载自动执行）完整回滚上述全部控制并清除国家码 override。
- vendor 分区文件（WCNSS、regdb.bin）从不被直接写入，覆盖走 `/data/vendor/wifi/` 与 bind-mount，卸载即还原。

启用能力开关不代表路由器、天线校准或监管域支持；**超范围发射、禁用 DFS/AFC 的后果由使用者承担**。详细兼容性与迁移说明见 [英文文档](README_EN.md)。
