# Split a file into ASCII base64 chunks small enough to paste through a tool
# channel that silently truncates large payloads. md5 is verified on-device.
param([string]$Path = 'WiFi7-Lab-Safe-v1.6.4.zip', [int]$Size = 9000, [string]$Prefix = '_c')
$b = [Convert]::ToBase64String([IO.File]::ReadAllBytes($Path))
$b = ($b.ToCharArray() | Where-Object { $_ -notmatch "[rnt]" } | ForEach-Object { $_ }) -join ''
$b = $b -replace '[^A-Za-z0-9+/=]', ''
$i = 0
for ($p = 0; $p -lt $b.Length; $p += $Size) {
  $i++
  $take = [Math]::Min($Size, $b.Length - $p)
  [IO.File]::WriteAllText(("$Prefix$i.txt"), $b.Substring($p, $take))
}
$h = (Get-FileHash -Algorithm MD5 $Path).Hash.ToLower()
Write-Output ("B64LEN=" + $b.Length + " CHUNKS=" + $i + " MD5=" + $h)
