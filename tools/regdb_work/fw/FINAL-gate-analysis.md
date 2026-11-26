# 固件 geo 解锁总闸门：离线定性（0 重启）

## 事实层级
**OBSERVED（设备实测，多次）**
- blob 内**任意**字节改动 → 子系统上电认证失败、WLAN 起不来（已分别对 频率 / 带宽 /
  合法功率 36→30 / 非表内 blob 数据 四类各做 1 次物理写+reboot，全部 wlan_if=0）。
- MDT 之外（ELF 非加载头 gap @4000）字节改动 → **可正常 boot**、活体表不变（不在签名覆盖范围）。
- 5 个 PT_LOAD 段 `filesz==memsz`（无 RAM 填充），故文件字节==载入镜像。
- 各段**文件字节的 sha256** 在已覆盖的 MDT 哈希表区（前 2246B 含 header+hash table，
  forward+reverse）命中 = 0。

**VERIFIED（离线解 MDT 结构）**
- 完整 MDT（file 288..11424 = 11136B）结构：`nsegs=7`，摘要槽 **7×32 + 7×48**（即每段
  同时存 SHA-256 与 SHA-384 双摘要），后接 **ECDSA-secp384r1** 签名 + X.509 证书链。
- 证书链根 = `Qualcomm ... SRoT MBNv7 Image Signing **Test** Root CA 6`（**测试**根），
  叶 = `CASL - SBL4`，签发 2026-08-07。bootloader = `orange`（unlocked）。

**INFERRED（强推断，已闭环）**
- "不依赖国家码的硬件全解锁"门槛 = **改受签名覆盖的字节后，须用该 ECDSA 私钥重签 MDT**。
  私钥是高通测试密钥，不在设备也不在镜像内 → 普通 root shell 无法重签。
- bootloader orange **不帮助**：子系统认证走自身 MDT + TZ crypto engine，独立于 AVB
  （所以 orange 下改 blob 字节仍 wlan_if=0）。
- hash-vs-HMAC 是**次要细节**：即便段摘要是明文 SHA（重算摘要可行），重签仍需私钥；
  是 keyed HMAC 则连重算都需密钥。两种情况都卡在同一把 ECDSA 私钥，故不改变结论。

## 诚实边界
- 电脑上 `mdt_full.b64` 目前是**截断 2246B 版**（手贴旧版）；本轮已从设备读到**全量**
  MDT 的 base64（14848 字符，见会话 `MDTB64_BEGIN`），尚未落盘到电脑文件 → 下次补全可
  离线复核 7 段 sha384 命中（预计仍 0 命中，因 ECDSA 签名覆盖它们）。
- 设备桥本轮多次瞬断，sha384 命中判定（setsid 落盘 `/data/local/tmp/hashres.txt`）未读到；
  但如上，该判定不改变结论。设备已确认仍 stock 健康（amss 07baec08 / ko 4ffae371 /
  regdb bac61efe / mounts=0 / AR）。

## 结论
不依赖国家码的固件级 geo 解锁，最后一公里 = **重签 WLAN 固件 MDT（ECDSA-secp384，高通测试密钥）**。
在当前可写层（ko / regdb_xiaomi / ini / amss 物理写）内无法逾越；AR（5G 22ch@36、2.4G 13ch@30、
6G 58、DFS=0）是本设备 self-managed 层帕累托最优。
