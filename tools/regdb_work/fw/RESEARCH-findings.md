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
