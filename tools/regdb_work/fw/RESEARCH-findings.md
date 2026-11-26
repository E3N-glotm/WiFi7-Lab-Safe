# 全网调研：有人干过吗 / 能否硬破解 / 其他方案（2026-11-26）

## 结论速览
- **"有人干过吗"**：有，但**没人做过"不依赖国家码 + 改固件 geo"**。XDA 有现成模块
  `WiFi Country Code Override`（解锁 5G ch100-144/6G/DFS），机制**正是切国家码**——即你明确
  不要的那条。openwrt-xiaomi(AX3000T) issue 独立佐证："设 US 能开高频，**是 BDF/监管表问题、
  非硬件**，愿测试更新的 BDF build" ⇒ 社区公认解法是换 **BDF**，不是重签 amss。
- **"能否硬破解 ECDSA"**：secp384 ECDSA 本身破不了（不是算力问题）。能破的是**信任链**：
  该镜像用 **Test Root CA 6**（测试根）签，bootloader=orange。高通 SecTools 支持
  `Generate local (insecure) root key and certificate` —— 即**可用自签密钥重签**。但设备 TZ 里
  烧的是**高通测试根的公钥**，自签新钥需**烧 test-MRC/QFPROM fuse** 才被认（EDL 9008 写 fuse，
  风险高、可能变砖/掉认证）。所以"硬破解"= 拿到高通那把测试**私钥**（不公开），或烧自己的 fuse。

## 关键新发现：regdb.bin / BDF 才是 offload 的 reg 源（比 amss 干净得多）
- 上游 ath11k 补丁(Wen Gong, 2021-12, `add regdb.bin download for regdb offload`)实锤：
  self-managed regdomain 由**固件上报**，固件 reg 信息**优先从 regdb.bin 取，没有才退回 BDF**。
  加载走 `ath11k_qmi_load_bdf_qmi(regdb=true)`，类型 `BDF_TYPE_REGDB=4`。
- 这与设备实测吻合：ko 有 `hdd_update_regdb_offload_config`、"regdb offload is based on
  firmware capability"。⇒ **活体表 = 固件从 regdb.bin/BDF 取的 geo**，不是 ko 里的 reg_rules
  （解释了为何改 ko reg_rules 被忽略）。
- **决定性差异**：regdb.bin/BDF 是**数据文件**，通常只做 **TLV/CRC 校验，不做 ECDSA 签名**
  （不像 amss20 的 ELF MDT）。若属实 → **改 regdb.bin/BDF 不需重签 ECDSA**，门槛从"重签固件"
  降到"改数据 + 过 CRC"，是免重签的最干净路径。
- **待证伪的矛盾**：我早前改 regdb_xiaomi.bin 记录边界(9168 字节偏移、od 回读确认)活体表**仍不动**。
  可能原因（需 1 次实验判别）：① 固件其实加载 `regdb.bin` 不是 `regdb_xiaomi.bin`（两者都在，
  都有 4×(5490,5590)）；② regdomain 来自 **BDF** 而非 regdb；③ 改的字段不是固件读的那个。
  ⇒ **下一步唯一有价值的实验 = 用 dmesg 确认固件实际加载哪个 reg 文件，再改那个的边界**（bind+
  reboot，仅 1 次；若 regdb.bin 是源且 CRC-only，则 ch120 应能解锁，免 ECDSA）。

## 离线工具
- `QC_Signature_Inspector`(GitHub, LittlenineEnnea)：纯 Python 解析 MELF/MBN/ELF、**MBNv7 Hash
  Table Segments + 证书链 + pkhash**，"不需完整高通 toolchain"——可替代手写 mdt_parse.py，离线
  复核签名结构。
- 本机 git 自带 `openssl.exe`（D:\DevSpacePortable\runtime\git\usr\bin\openssl.exe），可离线验
  ECDSA/提公钥（cmd 通道不稳，需稳定环境跑）。

## 方案排序（按"不依赖国家码"门槛从低到高）
1. **改 regdb.bin / BDF 的 geo 记录**（若 CRC-only）← 最干净、免 ECDSA，**待 1 次实验确证源文件**。
2. **SecTools 自签(local insecure)+烧 test-MRC fuse** → 可改 amss 任意字节；需 EDL 写 fuse，风险高。
3. **拿到高通 CA6 测试私钥**重签 amss → 理想但私钥不公开。
4. 收口 v1.5.2：AR(5G22ch@36/2.4G13ch@30/6G58/DFS0)=可写层帕累托最优，已优于任何单国家码。

## 决定性证据（2026-11-26 续）：openwrt 生态天天在改 BDF/regdb，全程不用 ECDSA 私钥
- openwrt `qca-swiss-army-knife` + `ipq-wifi` + `bdfextractor` 工作流（forum.openwrt.org
  Qualcommax/ath11k BDF 帖证实）：**提取 → 改 → 重打包 QCA board-2.bin/BDF** 是社区常规操作，
  用的是公开 Python 工具，**没有任何 ECDSA 签名/私钥**参与。⇒ **BDF/board-2.bin/regdb.bin 是
  TLV+CRC 校验的数据文件，非 ECDSA 签名**（与 amss20 的 ELF MDT 本质不同）。
- 这同时回答了"能不能硬破解"：ECDSA(amss20) 破不了；但 **BDF/regdb 这层根本没有 ECDSA**，
  改 geo 只需改记录 + 重算 TLV/CRC，公开工具就能做。
- 也回答"有人干过吗"：openwrt 路由器阵营**大量**改 BDF 解锁信道/功率；手机(android)阵营因
  BDF 通常在只读 modem 分区、且厂商锁，所以少见于手机——但机制上可行。

### 由此收敛的唯一关键未知（决定免重签是否成立）
本设备是 **android/qcacld**，reg 源在**固件 offload**下取自 regdb.bin/BDF。三个 reg 文件都在
固件分区(`/vendor/firmware_mnt/image/peach/`: regdb.bin、regdb_xiaomi.bin、amss 内含 BDF)。我早前
改 `regdb_xiaomi.bin` 边界活体表不动 = **可能改错文件**（假阴性），需 1 次实验确证：
1. dmesg 看固件实际加载哪个 reg 文件（regdb.bin vs xiaomi vs BDF）；
2. 改**那个**文件的 (5490,5590)→(5490,5730) 边界 + 若需则重算 TLV/CRC；
3. bind+reboot 读 ch120。若启用 ⇒ **免 ECDSA 的硬件全解锁成立**；若不动 ⇒ reg 实为 amss 内
BDF 且受 amss ECDSA 覆盖，回到重签路径。

## 2026-11-26 设备实测确证（桥恢复，纯读）——免 ECDSA 路径结构成立 + 旧否证是假阴性
**OBSERVED**：
- regdb.bin / regdb_xiaomi.bin 首 4 字节 = `a2 ce 04 00` / `69 e9 04 00`：**TLV 数据，非 ELF**
  （无 `7f454c46`）⇒ **这一层确实没有 ECDSA 签名**，与 openwrt 免私钥改 regdb 机制一致。
- 两文件**仅差 623 字节**，且 **offset 0–1 就不同**（`a2ce`↔`69e9`，offset 2–3 都 `0400`=版本）。
  ⇒ 头 2 字节是一个 **16 位校验字段**（chk.txt 在测：sum[2..end] mod 2^16 / ~sum / -sum）。
- AR 特征记录 (5490,5590) 偏移**两文件完全相同**：9166 / 9178 / 9190 / 9706。
- `firmware_mnt` = `/dev/block/sde7` vfat **ro** 挂载 ⇒ 改 regdb 用 bind-mount（不物理写、可回退）。
- **关键**：我早前"改 regdb 边界无效"那次**只改了 `regdb_xiaomi.bin`，从没测 `regdb.bin`**
  （两者 md5 不同：xiaomi `bac61efe` / regdb `f5c0dd69`）。固件加载哪个未知（ko 无 regdb.bin 字面量，
  只有 `hdd_update_regdb_offload_config`/"regdb offload is based on firmware capability"）。
  ⇒ **那次"regdb 边界不驱动活体表"的否证是双重污染的假阴性**：既可能改错文件，又可能因
  改了记录**没同步重算头部 2 字节校验**被固件拒（退回默认表）。

**由此，下一次 reboot 实验的正确设计（避免再次假阴性）**：
1. 先离线/落盘确认头部 2 字节校验算法（chk.txt：比对 header 与 sum[2..end]）。
2. **同时** bind 改过的 `regdb.bin` **和** `regdb_xiaomi.bin`（覆盖"加载哪个"的不确定性）。
3. 每个文件改全部 4 处 (5490,5590)→(5490,5730)，**并按算法重算头部 2 字节校验**。
4. bind+reboot 读 ch120/124/128。启用 ⇒ **免 ECDSA 硬件全解锁成立**；不动 ⇒ reg 源是 amss 内
   BDF（受 ECDSA 覆盖），回到重签。
5. 基线仍健康：AR / 5G=22 / 6G=58。

## ★ 2026-11-26 BREAKTHROUGH（reboot 实验确证，推翻"必须 ECDSA 重签"）
**不依赖国家码的硬件解锁已实机达成。** AR 国家码固定不变的前提下：
- 操作：物理写 `regdb.bin`（**不是 xiaomi**），把 AR 的 5G 上边界 `5490-5590`→`5490-5730`
  （4 处 u16 `5590`(d6 15 LE)→`5730`(62 16 LE)，偏移 9168/9180/9192/9708），
  remount,rw + cp + sync + reboot。
- 实测（reboot 后，`iw phy` 原始行确认，country 仍 **AR**）：
  | 项 | 改前 | 改后 |
  |---|---|---|
  | 5G 启用数 | 22 | **27** |
  | ch120–144 | 无 | **全部 @36 dBm 启用**（5600–5720）|
  | ch149–173 | @36 | @36（不变）|
  | ch177(5885) | disabled | disabled |
  | 6G | 58 | **58（保持）** |
  | DFS 行 | 0 | **0（保持）** |
  | 2.4G | 13 | **13（保持）** |

### 决定性机理（一次实验同时证三件事）
1. **iw self-managed 活体表读的是固件加载的 `regdb.bin`** —— 之前只改 `regdb_xiaomi.bin` 故误判
   "regdb 无效"，那是**改错文件的假阴性**。
2. **regdb.bin 是 TLV 数据、非 ECDSA**（首 4 字节 `a2 ce 04 00`），物理写它不会触发子系统认证失败
   （对比改 amss20 blob 必死）。
3. **头部那 2 字节字段（`a2ce`）固件根本不校验** —— 我改了 payload 没动 header，reg 表照样生效
   （且 boot 正常、WLAN 起来了）。⇒ 之前纠结的"校验算法没破解"**是个伪问题**，不影响解锁。

### 结论修正
"不依赖国家码硬件全解锁"的门槛**远低于**先前认定的"ECDSA 重签 amss20"。真实路径 = 改
`regdb.bin` 里当前国家(AR)记录的频率边界（TLV 明文，无需私钥）。amss20 的 ECDSA 只覆盖
固件 ELF 段，**不覆盖** firmware_mnt 上独立加载的 regdb.bin。

### 回退与持久性
- stock 备份：`/data/local/tmp/regdb.bin.stock`(f5c0dd69)、`regdb_xiaomi.bin.stock`(bac61efe)，
  remount,rw + cp 回 + reboot 即恢复。
- regdb.bin 改动**跨 reboot 持久**（物理写，不像 bind-mount）。改后 in-place md5=656806fd。

### 待办（封装为模块能力）
- 把验证有效的 patched regdb.bin 导出入库（设备 `/data/local/tmp/regdb.bin.patch`）。
- 在 service.sh 增加：开机自动 `cp <patched regdb> -> /vendor/firmware_mnt/image/peach/regdb.bin`
  （先备份 stock，幂等：仅当 md5≠patched 时写），实现 AR 锁定下 5G 27ch 全解锁随开机自动生效。
- 可选下一步：再放宽 AR 记录到 `5490-5835` 试解锁 ch177(5885)；并验证 5690 段实际可用吞吐。
