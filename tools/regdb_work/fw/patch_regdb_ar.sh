#!/system/bin/sh
# 不依赖国家码的硬件解锁：物理 patch regdb.bin 里当前国家(AR)记录的 5G 上边界。
# 突破配方（2026-11-26 实机确证）：AR 记录 (5490,5590)->(5490,5730)，即把上界 u16
#   5590(0x15D6, LE d6 15) -> 5730(0x1662, LE 62 16)。锚点=相邻 (5490,5590) 字节对。
# 效果：AR 锁定不变下 5G 22->27（ch120-144 @36dBm 启用），6G58/DFS0/2.4G13 保持。
# 设备实测有效偏移：9168 / 9180 / 9192 / 9708（按内容锚点定位，不依赖固定偏移）。
# regdb.bin 是 TLV+CRC 明文、非 ECDSA；固件**不校验**头部 2 字节字段，故改 payload 即可。
# 幂等：仅当当前 in-place 文件仍含 (5490,5590) 时才写；先备份 stock。
D=/vendor/firmware_mnt/image/peach
T=/data/local/tmp
F=$D/regdb.bin
[ -f $T/regdb.bin.stock ] || cp $F $T/regdb.bin.stock    # 首次自动备份 stock
# 已是 patched（无 (5490,5590) 残留）则跳过
left=$(od -An -tu2 -v $F | tr -s ' ' '\n' | grep -v '^$' \
  | awk '{v[NR]=$1}END{c=0;for(i=1;i<NR;i++)if(v[i]==5490&&v[i+1]==5590)c++;print c+0}')
if [ "$left" = "0" ]; then echo "regdb.bin already patched (no 5490,5590)"; exit 0; fi
# 生成 patched：复制后按锚点改写 4 处上界
cp $T/regdb.bin.stock $T/regdb.bin.patch
offs=$(od -An -tu2 -v $T/regdb.bin.patch | tr -s ' ' '\n' | grep -v '^$' \
  | awk '{v[NR]=$1}END{for(i=1;i<NR;i++)if(v[i]==5490&&v[i+1]==5590)printf "%d\n",(i-1)*2+2}')
for o in $offs; do printf "\x62\x16" | dd of=$T/regdb.bin.patch bs=1 seek=$o count=2 conv=notrunc status=none; done
# 校验 patched：(5490,5590)=0
chk=$(od -An -tu2 -v $T/regdb.bin.patch | tr -s ' ' '\n' | grep -v '^$' \
  | awk '{v[NR]=$1}END{c=0;for(i=1;i<NR;i++)if(v[i]==5490&&v[i+1]==5590)c++;print c+0}')
[ "$chk" = "0" ] || { echo "PATCH VERIFY FAILED (left=$chk)"; exit 1; }
mount -o remount,rw $D 2>/dev/null || { echo "remount rw FAILED"; exit 1; }
cp $T/regdb.bin.patch $F && sync && echo "regdb.bin patched + written (reboot to apply)"
# 回退：cp $T/regdb.bin.stock $F && sync ; reboot
