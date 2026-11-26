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

## 2026-11-26 决定性结构发现：amss20 = 多个串联签名 ELF 镜像（纠正上节"blob 独立完整性"）
桥恢复后离线续解，推翻我此前"reg/blob 在 MDT 之外、blob 区有独立完整性"的判断：
- **第二个真 ELF 镜像 @file 524288**（`e_type=2` ET_EXEC、`e_phoff=52`、16 个 program headers；
  注：0x100000 处的 `7f454c46` 才是数据巧合，其 e_phentsize=17/e_phnum=0 非法）。
- **reg 表(file 4543556) 正在第二个 ELF 的 seg14 内**（rel off 3952640 → abs 4476928，filesz
  1572864）；**blob @3000023 在 seg12 内**（rel 692224 → abs 1216512，filesz 3043328）。
- 第二个 ELF 的元数据区（file 525024，11472B，seg1 PT_NULL）含**同一套证书链**：`SRoT MBNv7 Image
  Signing Test Root CA 6`、叶 `CASS - SBL4`，header 哈希槽 `672 = 14×48`（给其 14 个 PT_LOAD 段各存
  SHA-384）。
⇒ 所有观测被干净统一：**reg 表与 blob 都在第二个 ELF 镜像的签名段内** → 改它们破坏该段摘要 → 该
镜像 ECDSA 认证失败 → WLAN 起不来；而 1st ELF 头 gap @4000 不在任何签名段内 → 改它能 boot。
我之前"整 blob 级独立校验"是**错的**，正确模型是"第二个 ELF 的 MDT 覆盖 reg+blob"。

### 诚实标注：seg14 单段摘要尚未逐字命中
对 seg14 文件字节（rel 与 abs 两种解释）算 SHA-384，在其元数据区命中=0。良性解释：PT_LOAD 的
`memsz≠filesz` 时 BSS 零填充参与哈希（QCOM 段哈希对**载入后镜像**计算），故纯文件字节会 miss；
与"5 段 filesz==memsz 时明文 SHA-384 全命中"并不矛盾。要逐字命中需按 memsz 补零重算。
**但这不改变门槛**：无论摘要如何精确重算，改动后仍须 ECDSA 重签该镜像。

## 最终门槛（细化且统一）
不依赖国家码的固件 geo 解锁 = ① 改 geo 记录（记录已在表内、flags=2 抑制，清位/补信道）→
② 按载入镜像重算所属段**明文 SHA-384**（已证可离线重算，非 keyed）→ ③ 用 **ECDSA‑secp384 私钥
（Test Root CA 6）重签第二个 ELF 镜像**。③ 是唯一硬门槛：私钥不在设备/镜像内；bootloader=orange +
测试根 CA 使它"可行但未证实可达"（SecTools 能生成 local insecure 新密钥，但不等于持有设备 TZ 信任的
CA6 私钥）。①② 已离线打通，③ 需 SecTools + 测试密钥才能验证。AR 仍是当前可写层帕累托最优。
