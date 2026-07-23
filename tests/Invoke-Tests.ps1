#Requires -Version 5.1
<#
.SYNOPSIS
    Self-contained test suite for Repair-CopilotChatSession.ps1.
    Repair-CopilotChatSession.ps1 的自包含测试套件。

.DESCRIPTION
    Builds throwaway session fixtures in the system temp directory, then runs
    the repair script against them as a child process (using the same
    PowerShell engine that runs this suite) and asserts on files and output.
    Fixtures mirror what VS Code actually writes: canonical key order, LF
    line endings, UTF-8 without BOM (except where a corruption is the point).
    Run it under both engines to prove cross-edition compatibility:

    在系统临时目录构造一次性的会话测试样本，然后以子进程方式（使用与本套件
    相同的 PowerShell 引擎）运行修复脚本，并对文件与输出进行断言。样本形态
    与 VS Code 的真实输出一致：标准键序、LF 换行、无 BOM 的 UTF-8（刻意构造
    损坏的样本除外）。请在两个引擎下分别运行以验证跨版本兼容性：

        powershell -NoProfile -ExecutionPolicy Bypass -File tests\Invoke-Tests.ps1
        pwsh -NoProfile -ExecutionPolicy Bypass -File tests\Invoke-Tests.ps1
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }

# Run the target with the same engine that runs this test suite.
# 用运行本测试套件的同一个引擎来运行被测脚本。
$engine = (Get-Process -Id $PID).Path
$mainScript = Join-Path (Split-Path $PSScriptRoot -Parent) 'Repair-CopilotChatSession.ps1'
Write-Host ''
Write-Host "Engine : $engine  ($($PSVersionTable.PSVersion), $($PSVersionTable.PSEdition))"
Write-Host "Target : $mainScript"
Write-Host ''

$script:passes = 0
$script:fails = 0
function Assert {
    param([bool]$Condition, [string]$Name)
    if ($Condition) {
        $script:passes++
        Write-Host "  [PASS] $Name" -ForegroundColor Green
    } else {
        $script:fails++
        Write-Host "  [FAIL] $Name" -ForegroundColor Red
    }
}

# Invoke the repair script as a real child process (the way end users run it)
# and capture its merged output and exit code. -Force is always passed: the
# machine running the tests may well have VS Code open, and every test only
# ever touches its own throwaway fixture directory.
# 以真实子进程方式（即最终用户的运行方式）调用修复脚本，捕获合并输出与退出
# 码。始终附加 -Force：跑测试的机器上很可能开着 VS Code，而每个测试只会碰
# 自己的一次性样本目录。
function Invoke-Doctor {
    param([string[]]$ArgList)
    $out = (& $engine -NoProfile -ExecutionPolicy Bypass -File $mainScript -Force @ArgList 2>&1 | Out-String)
    return [pscustomobject]@{ Out = $out; Exit = $LASTEXITCODE }
}

function Get-Hash([string]$p) { return (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash }

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$utf8Bom = New-Object System.Text.UTF8Encoding($true)

# Every fixture directory is registered so the outer finally can clean up
# even when a test dies halfway through.
# 所有测试样本目录都登记在册，即使测试中途失败，最外层 finally 也能兜底清理。
$script:FixtureDirs = New-Object System.Collections.Generic.List[string]
function New-FixtureDir {
    $d = Join-Path ([System.IO.Path]::GetTempPath()) ('ccd-test-' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $d | Out-Null
    $script:FixtureDirs.Add($d)
    return $d
}

function New-InitLine([string]$Id) {
    return '{"kind":0,"v":{"version":3,"creationDate":1750000000000,"initialLocation":"panel","responderUsername":"GitHub Copilot","sessionId":"' + $Id + '","hasPendingEdits":false,"requests":[],"pendingRequests":[],"inputState":{"attachments":[],"mode":{"id":"agent","kind":"agent"}}}}'
}

# The header this tool synthesized up to v1.0.0: valid, but no
# inputState.mode - VS Code opens the session yet every save crashes its
# differ ("error diffing at .inputState.mode"). v1.1.0 must rebuild it.
# 本工具 v1.0.0 及之前合成的头部：合法，但缺 inputState.mode——VS Code 能
# 打开会话，但每次保存都会让差分器崩溃（"error diffing at
# .inputState.mode"）。v1.1.0 必须重建它。
function New-LegacyInitLine([string]$Id) {
    return '{"kind":0,"v":{"version":3,"creationDate":1750000000000,"initialLocation":"panel","responderUsername":"GitHub Copilot","sessionId":"' + $Id + '","hasPendingEdits":false,"requests":[],"pendingRequests":[],"inputState":{"attachments":[]}}}'
}

# Same shape as the legacy header, but a schema version this tool does not
# know. Doubles as the version-gate probe: it also lacks inputState.mode,
# and must NOT be flagged for that (the save-crash check only judges the
# version it understands).
# 与旧版头部同形态，但数据格式版本是本工具不认识的。同时兼任版本门禁探针：
# 它同样缺 inputState.mode，但绝不能因此被标记（保存崩溃检查只评判它理解
# 的版本）。
function New-InitLineV4([string]$Id) {
    return '{"kind":0,"v":{"version":4,"creationDate":1750000000000,"initialLocation":"panel","responderUsername":"GitHub Copilot","sessionId":"' + $Id + '","hasPendingEdits":false,"requests":[],"pendingRequests":[],"inputState":{"attachments":[]}}}'
}

# ---------------------------------------------------------------------------
#  Fixture 1: one healthy session + five kinds of broken sessions
#  测试样本 1：一个健康会话 + 五种损坏会话
# ---------------------------------------------------------------------------
$idHealthy   = '11111111-1111-1111-1111-111111111111'
$idNoInit1   = '22222222-2222-2222-2222-222222222222'   # custom title / 有自定义标题
$idNoInit2   = '33333333-3333-3333-3333-333333333333'   # first message only / 只有首条消息
$idEmpty     = '44444444-4444-4444-4444-444444444444'   # zero bytes / 零字节
$idMisplaced = '55555555-5555-5555-5555-555555555555'   # kind:0 below line 1 / kind:0 不在首行
$idBomOnly   = '66666666-6666-6666-6666-666666666666'   # BOM + intact content / BOM+内容完好
$idBomNoInit = '77777777-7777-7777-7777-777777777777'   # BOM + missing header / BOM+缺首行

$longMsg = 'Hello Copilot, please explain the difference between PowerShell 5 and 7 in great detail'
$kind2Long = '{"kind":2,"k":["requests"],"v":[{"message":{"text":"' + $longMsg + '"},"response":[]}]}'
$kind2Hi = '{"kind":2,"k":["requests"],"v":[{"message":{"text":"hi there"},"response":[]}]}'

$fx = New-FixtureDir
[System.IO.File]::WriteAllText((Join-Path $fx "$idHealthy.jsonl"), ((New-InitLine $idHealthy) + "`n" + '{"kind":1,"k":["customTitle"],"v":"Healthy session"}' + "`n" + $kind2Hi + "`n"), $utf8NoBom)
[System.IO.File]::WriteAllText((Join-Path $fx "$idNoInit1.jsonl"), ('{"kind":1,"k":["customTitle"],"v":"损坏的会话 Broken chat"}' + "`n" + $kind2Hi + "`n"), $utf8NoBom)
[System.IO.File]::WriteAllText((Join-Path $fx "$idNoInit2.jsonl"), ($kind2Long + "`n"), $utf8NoBom)
[System.IO.File]::WriteAllText((Join-Path $fx "$idEmpty.jsonl"), '', $utf8NoBom)
[System.IO.File]::WriteAllText((Join-Path $fx "$idMisplaced.jsonl"), ($kind2Hi + "`n" + (New-InitLine $idMisplaced) + "`n"), $utf8NoBom)
[System.IO.File]::WriteAllText((Join-Path $fx "$idBomOnly.jsonl"), ((New-InitLine $idBomOnly) + "`n" + '{"kind":1,"k":["customTitle"],"v":"BOM session"}' + "`n"), $utf8Bom)
[System.IO.File]::WriteAllText((Join-Path $fx "$idBomNoInit.jsonl"), ($kind2Hi + "`n"), $utf8Bom)

$preHash = @{}
foreach ($f in Get-ChildItem $fx -Filter '*.jsonl') { $preHash[$f.Name] = Get-Hash $f.FullName }

try {
    # -----------------------------------------------------------------------
    Write-Host 'T1: -DryRun reports problems but modifies nothing / 预览模式不改动文件'
    $r = Invoke-Doctor @('-Path', $fx, '-Language', 'en', '-DryRun')
    Assert ($r.Exit -eq 2) 'dry run exits 2 (one file skipped, none failed)'
    Assert ($r.Out -like '*Total: 7 session file(s), 6 to repair*') 'classifies 6 of 7 files as broken'
    Assert (([regex]::Matches($r.Out, '\[WOULD FIX\]')).Count -eq 5) 'previews 5 repairable files'
    Assert (([regex]::Matches($r.Out, '\[SKIPPED\]')).Count -eq 1) 'skips the structurally odd file'
    $unchanged = $true
    foreach ($n in $preHash.Keys) { if ((Get-Hash (Join-Path $fx $n)) -ne $preHash[$n]) { $unchanged = $false } }
    Assert $unchanged 'no file was modified'
    Assert (-not (Get-ChildItem $fx -Filter '*.bak')) 'no backup was created'

    # -----------------------------------------------------------------------
    Write-Host 'T2: real repair run / 实际修复'
    $r = Invoke-Doctor @('-Path', $fx, '-Language', 'en')
    Assert ($r.Exit -eq 2) 'repair exits 2 (one file skipped, none failed)'
    Assert ($r.Out -like '*7 scanned | 1 healthy | 5 repaired | 1 skipped | 0 failed*') 'summary counts are right'

    # Titles and reasons in output / 输出包含标题与损坏原因
    Assert ($r.Out -like '*损坏的会话 Broken chat*') 'custom title (Simplified Chinese) shown'
    Assert ($r.Out.Contains($longMsg.Substring(0, 60) + '...')) 'long first message truncated to 60 chars'
    Assert ($r.Out -like '*BOM session*') 'BOM-only session title shown'
    Assert ($r.Out -like '*stray UTF-8 BOM at file start*') 'BOM-only reason shown'
    Assert ($r.Out -like '*UTF-8 BOM + missing kind:0 header line*') 'BOM+missing-header reason shown'
    Assert ($r.Out -like ('*line 2 holds a kind:0 record*')) 'misplaced kind:0 reported with its line number'

    # Repaired file contents / 修复后的文件内容
    $p1 = Join-Path $fx "$idNoInit1.jsonl"
    $l1 = @([System.IO.File]::ReadAllLines($p1))
    $j1 = $l1[0] | ConvertFrom-Json
    Assert ($j1.kind -eq 0 -and $j1.v.sessionId -eq $idNoInit1 -and $j1.v.version -eq 3) 'prepended record: kind 0, right id, version 3'
    Assert ($j1.v.inputState.mode.id -eq 'agent' -and $j1.v.inputState.mode.kind -eq 'agent') 'prepended record carries inputState.mode (VS Code cannot save without it)'
    Assert ($l1[1] -like '*customTitle*') 'original first line preserved as line 2'

    $pBomOnly = Join-Path $fx "$idBomOnly.jsonl"
    $bytes = [System.IO.File]::ReadAllBytes($pBomOnly)
    Assert (-not ($bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)) 'BOM removed'
    Assert ((@([System.IO.File]::ReadAllLines($pBomOnly))).Count -ge 2 -and (@([System.IO.File]::ReadAllLines($pBomOnly)))[0] -like '{"kind":0*') 'BOM-only file content otherwise intact'

    $pBomNoInit = Join-Path $fx "$idBomNoInit.jsonl"
    $bytes = [System.IO.File]::ReadAllBytes($pBomNoInit)
    Assert (-not ($bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)) 'BOM removed from BOM+broken file'
    $lB = @([System.IO.File]::ReadAllLines($pBomNoInit))
    Assert (($lB[0] | ConvertFrom-Json).v.sessionId -eq $idBomNoInit) 'BOM+broken file got a header too'

    $pEmpty = Join-Path $fx "$idEmpty.jsonl"
    $lE = @([System.IO.File]::ReadAllLines($pEmpty))
    Assert (($lE[0] | ConvertFrom-Json).kind -eq 0) 'empty file now has a header'

    Assert ((Get-Hash (Join-Path $fx "$idHealthy.jsonl")) -eq $preHash["$idHealthy.jsonl"]) 'healthy file untouched'
    Assert ((Get-Hash (Join-Path $fx "$idMisplaced.jsonl")) -eq $preHash["$idMisplaced.jsonl"]) 'structurally odd file untouched'

    # Backups / 备份
    $baks = @(Get-ChildItem $fx -Filter '*.jsonl.bak')
    Assert ($baks.Count -eq 5) 'exactly 5 backups created'
    Assert ((Get-Hash (Join-Path $fx "$idNoInit1.jsonl.bak")) -eq $preHash["$idNoInit1.jsonl"]) 'backup preserves the original bytes'
    Assert (-not (Get-ChildItem $fx -Filter '*.repair-tmp')) 'no temp files left behind'

    # -----------------------------------------------------------------------
    Write-Host 'T3: second run is idempotent / 第二次运行幂等'
    $post = @{}
    foreach ($f in Get-ChildItem $fx -Filter '*.jsonl') { $post[$f.Name] = Get-Hash $f.FullName }
    $r = Invoke-Doctor @('-Path', $fx, '-Language', 'en')
    Assert ($r.Exit -eq 2) 'second run exits 2 (odd file still skipped)'
    Assert ($r.Out -like '*7 scanned | 6 healthy | 0 repaired | 1 skipped | 0 failed*') 'nothing left to repair (odd file still skipped)'
    $unchanged = $true
    foreach ($n in $post.Keys) { if ((Get-Hash (Join-Path $fx $n)) -ne $post[$n]) { $unchanged = $false } }
    Assert $unchanged 'second run changed nothing'

    # -----------------------------------------------------------------------
    Write-Host 'T4: -RestoreBackups undoes the repair / 还原备份'
    $r = Invoke-Doctor @('-Path', $fx, '-Language', 'en', '-RestoreBackups')
    Assert ($r.Exit -eq 0) 'restore exits 0'
    Assert (([regex]::Matches($r.Out, '\[RESTORED\]')).Count -eq 5) 'restores all 5 backups'
    $restored = $true
    foreach ($n in @("$idNoInit1.jsonl", "$idNoInit2.jsonl", "$idEmpty.jsonl", "$idBomOnly.jsonl", "$idBomNoInit.jsonl")) {
        if ((Get-Hash (Join-Path $fx $n)) -ne $preHash[$n]) { $restored = $false }
    }
    Assert $restored 'files are byte-identical to the originals'
    Assert (@(Get-ChildItem $fx -Filter '*.jsonl.bak').Count -eq 5) 'backup files are kept after restoring'
    Assert (@(Get-ChildItem $fx -Filter '*pre-restore*').Count -eq 5) 'a pre-restore snapshot exists for every restored file'
    Assert (-not (Get-ChildItem $fx -Filter '*.repair-tmp')) 'restore leaves no temp files behind'

    # -----------------------------------------------------------------------
    Write-Host 'T5: -NoBackup / 关闭备份'
    $fx2 = New-FixtureDir
    [System.IO.File]::WriteAllText((Join-Path $fx2 'aaaa.jsonl'), ($kind2Hi + "`n"), $utf8NoBom)
    $r = Invoke-Doctor @('-Path', $fx2, '-Language', 'en', '-NoBackup')
    Assert ($r.Exit -eq 0) 'NoBackup run exits 0'
    Assert (-not (Get-ChildItem $fx2 -Filter '*.bak')) 'no backup written with -NoBackup'
    Assert ((@([System.IO.File]::ReadAllLines((Join-Path $fx2 'aaaa.jsonl'))))[0] -like '*"version":3*') 'repaired with the known schema version 3'
    Remove-Item $fx2 -Recurse -Force

    # -----------------------------------------------------------------------
    Write-Host 'T6: Simplified Chinese output / 简体中文输出'
    $fx3 = New-FixtureDir
    [System.IO.File]::WriteAllText((Join-Path $fx3 'bbbb.jsonl'), ($kind2Hi + "`n"), $utf8NoBom)
    $r = Invoke-Doctor @('-Path', $fx3, '-Language', 'zh', '-DryRun')
    Assert ($r.Exit -eq 0) 'zh dry run exits 0'
    Assert ($r.Out -like '*待修复*') 'zh output contains [待修复]'
    Assert ($r.Out -like '*个需要修复*') 'zh summary line rendered'
    Remove-Item $fx3 -Recurse -Force

    # -----------------------------------------------------------------------
    Write-Host 'T7: bad -Path fails loudly / 无效 -Path 报错退出'
    $r = Invoke-Doctor @('-Path', (Join-Path $fx 'does-not-exist'), '-Language', 'en')
    Assert ($r.Exit -eq 1) 'unresolvable -Path exits 1'

    # -----------------------------------------------------------------------
    Write-Host 'T8: damaged or structurally odd files are skipped, never touched / 损坏与结构异常的文件只跳过、绝不动手'
    $fx4 = New-FixtureDir
    $idBadTail  = 'aaaaaaaa-1111-1111-1111-111111111111'   # valid line + truncated line / 合法行+截断行
    $idWsLine   = 'bbbbbbbb-2222-2222-2222-222222222222'   # whitespace-only line / 纯空白行
    $idDupBom   = 'cccccccc-3333-3333-3333-333333333333'   # BOM + duplicate kind:0 / BOM+重复 kind:0
    $idDupPlain = 'dddddddd-4444-4444-4444-444444444444'   # healthy line 1 + second kind:0, no BOM / 首行健康+第二条 kind:0，无 BOM
    [System.IO.File]::WriteAllText((Join-Path $fx4 "$idBadTail.jsonl"), ($kind2Hi + "`n" + '{"kind":1,"k":["customTitle"' + "`n"), $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fx4 "$idWsLine.jsonl"), ($kind2Hi + "`n" + '   ' + "`n"), $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fx4 "$idDupBom.jsonl"), ((New-InitLine $idDupBom) + "`n" + (New-InitLine $idDupBom) + "`n"), $utf8Bom)
    [System.IO.File]::WriteAllText((Join-Path $fx4 "$idDupPlain.jsonl"), ((New-InitLine $idDupPlain) + "`n" + (New-InitLine $idDupPlain) + "`n"), $utf8NoBom)
    $pre4 = @{}
    foreach ($f in Get-ChildItem $fx4 -Filter '*.jsonl') { $pre4[$f.Name] = Get-Hash $f.FullName }
    $r = Invoke-Doctor @('-Path', $fx4, '-Language', 'en')
    Assert ($r.Exit -eq 2) 'T8 run exits 2'
    Assert ($r.Out -like '*4 scanned | 1 healthy | 0 repaired | 3 skipped | 0 failed*') 'T8 summary: 3 skipped, 1 healthy, nothing repaired'
    Assert ($r.Out -like '*line 2 is not valid JSON*') 'truncated and whitespace-only lines reported with their line number'
    Assert ($r.Out -like '*line 2 holds a kind:0 record*') 'duplicate kind:0 behind a BOM reported'
    $unchanged4 = $true
    foreach ($n in $pre4.Keys) { if ((Get-Hash (Join-Path $fx4 $n)) -ne $pre4[$n]) { $unchanged4 = $false } }
    Assert $unchanged4 'all four files left byte-identical'
    Assert (-not (Get-ChildItem $fx4 -Filter '*.bak')) 'no backups written for skipped files'
    Assert (-not (Get-ChildItem $fx4 -Filter '*.repair-tmp')) 'T8: no temp files left behind'
    Remove-Item $fx4 -Recurse -Force

    # -----------------------------------------------------------------------
    Write-Host 'T9: restore snapshots the current file first / 还原前先快照当前文件'
    $fx5 = New-FixtureDir
    $idGrow = 'eeeeeeee-5555-5555-5555-555555555555'
    $pGrow = Join-Path $fx5 "$idGrow.jsonl"
    [System.IO.File]::WriteAllText($pGrow, ($kind2Hi + "`n"), $utf8NoBom)
    $hashOriginal = Get-Hash $pGrow
    $r = Invoke-Doctor @('-Path', $fx5, '-Language', 'en')
    Assert ($r.Exit -eq 0) 'T9 repair exits 0'
    # Simulate new chat activity after the repair / 模拟修复后又产生了新消息
    [System.IO.File]::AppendAllText($pGrow, ('{"kind":1,"k":["customTitle"],"v":"added after repair"}' + "`n"), $utf8NoBom)
    $hashGrown = Get-Hash $pGrow
    $r = Invoke-Doctor @('-Path', $fx5, '-Language', 'en', '-RestoreBackups')
    Assert ($r.Exit -eq 0) 'T9 restore exits 0'
    Assert ((Get-Hash $pGrow) -eq $hashOriginal) 'target restored to the pre-repair bytes'
    $snaps = @(Get-ChildItem $fx5 -Filter '*pre-restore*')
    Assert ($snaps.Count -eq 1) 'exactly one pre-restore snapshot created'
    Assert ((Get-Hash $snaps[0].FullName) -eq $hashGrown) 'snapshot preserves the newer post-repair content'
    Remove-Item $fx5 -Recurse -Force

    # -----------------------------------------------------------------------
    Write-Host 'T10: a failing restore fails loudly and leaves no debris / 还原失败要显式报错且不留残渣'
    $fx6 = New-FixtureDir
    $idGhost = 'ffffffff-6666-6666-6666-666666666666'
    [System.IO.File]::WriteAllText((Join-Path $fx6 "$idGhost.jsonl.bak"), ($kind2Hi + "`n"), $utf8NoBom)
    # The restore target is a directory, so the restore fails
    # deterministically on every platform.
    # 还原目标是一个目录，还原在所有平台上都必然失败。
    New-Item -ItemType Directory -Path (Join-Path $fx6 "$idGhost.jsonl") | Out-Null
    $r = Invoke-Doctor @('-Path', $fx6, '-Language', 'en', '-RestoreBackups')
    Assert ($r.Exit -eq 1) 'failed restore exits 1'
    # NOTE: .Contains, not -like: in a wildcard pattern [FAILED] is a
    # character set, not a literal. / 注意用 .Contains 而非 -like：通配符里
    # [FAILED] 是字符集合，不是字面量。
    Assert ($r.Out.Contains('[FAILED]')) 'failure reported'
    Assert (-not (Get-ChildItem $fx6 -Filter '*pre-restore*')) 'no snapshot left behind for the failed restore'
    Assert (-not (Get-ChildItem $fx6 -Filter '*.repair-tmp')) 'no temp file left behind for the failed restore'
    Assert (Test-Path (Join-Path $fx6 "$idGhost.jsonl") -PathType Container) 'restore target left untouched'
    Assert (-not $r.Out.Contains('restart VS Code')) 'no restart hint when nothing was restored'
    Remove-Item $fx6 -Recurse -Force

    # -----------------------------------------------------------------------
    Write-Host 'T11: unknown schema versions block repairs in that location / 未知格式版本阻止该位置的修复'
    $fx7 = New-FixtureDir
    $idV4Ok  = 'abab0001-0000-0000-0000-000000000001'
    $idV4Bad = 'abab0002-0000-0000-0000-000000000002'
    [System.IO.File]::WriteAllText((Join-Path $fx7 "$idV4Ok.jsonl"), ((New-InitLineV4 $idV4Ok) + "`n" + $kind2Hi + "`n"), $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fx7 "$idV4Bad.jsonl"), ($kind2Hi + "`n"), $utf8NoBom)
    $preV4 = Get-Hash (Join-Path $fx7 "$idV4Bad.jsonl")
    $r = Invoke-Doctor @('-Path', $fx7, '-Language', 'en')
    Assert ($r.Exit -eq 2) 'unknown-version run exits 2'
    Assert ($r.Out -like '*session schema version 4*') 'unknown version reported'
    Assert ($r.Out -like '*2 scanned | 1 healthy | 0 repaired | 1 skipped | 0 failed*') 'broken neighbor skipped, not repaired'
    Assert (-not ($r.Out -like '*inputState.mode*')) 'v4 header without mode is NOT flagged as unsaveable (unknown version is not judged)'
    Assert ((Get-Hash (Join-Path $fx7 "$idV4Bad.jsonl")) -eq $preV4) 'file next to an unknown version left untouched'
    Assert (-not (Get-ChildItem $fx7 -Filter '*.bak')) 'no backup written in the blocked location'
    Remove-Item $fx7 -Recurse -Force

    # -----------------------------------------------------------------------
    Write-Host 'T12: large sessions are repaired with flat memory (streaming) / 大会话流式修复'
    $fx8 = New-FixtureDir
    $idBig = 'cdcd0001-0000-0000-0000-000000000001'
    $pBig = Join-Path $fx8 "$idBig.jsonl"
    $chunk = [string]::new('x', 1000)
    $sb = New-Object System.Text.StringBuilder
    for ($j = 0; $j -lt 2000; $j++) {
        $null = $sb.Append('{"kind":2,"k":["requests"],"v":[{"message":{"text":"msg ' + $j + ' ' + $chunk + '"},"response":[]}]}')
        $null = $sb.Append("`n")
    }
    [System.IO.File]::WriteAllText($pBig, $sb.ToString(), $utf8NoBom)
    $r = Invoke-Doctor @('-Path', $fx8, '-Language', 'en')
    Assert ($r.Exit -eq 0) 'large-file repair exits 0'
    $lBig = @([System.IO.File]::ReadAllLines($pBig))
    Assert ($lBig.Count -eq 2001) 'all 2000 original lines preserved below the new header'
    Assert (($lBig[0] | ConvertFrom-Json).v.sessionId -eq $idBig) 'large file got the right header'
    Assert ($lBig[2000] -like '*msg 1999*') 'last original line intact'
    Remove-Item $fx8 -Recurse -Force

    # -----------------------------------------------------------------------
    Write-Host 'T13: records are judged the way the JavaScript reader judges them / 按 JavaScript 读取器的规则评判记录'
    # VS Code reads these files in JavaScript: property names are
    # case-sensitive and kind is compared strictly, so "Kind", "0" (string),
    # kind:99 or a kind:1 without its key path all make the reader throw.
    # None of these may be called healthy - or "repaired" into a file that
    # still will not open.
    # VS Code 用 JavaScript 读这些文件：属性名区分大小写、kind 是严格比较，
    # 因此 "Kind"、字符串 "0"、kind:99、缺键路径的 kind:1 都会让读取器抛异
    # 常。它们既不能被判为健康，也不能被“修复”成一个照样打不开的文件。
    $fx9 = New-FixtureDir
    $idKindCase = 'efef0001-0000-0000-0000-000000000001'   # "Kind" is not "kind" / "Kind" 不是 "kind"
    $idStrKind  = 'efef0002-0000-0000-0000-000000000002'   # string "0" is not 0 / 字符串 "0" 不是 0
    $idKind99   = 'efef0003-0000-0000-0000-000000000003'   # unknown kind / 未知 kind
    $idNoPath   = 'efef0004-0000-0000-0000-000000000004'   # kind:1 without k / kind:1 缺 k
    [System.IO.File]::WriteAllText((Join-Path $fx9 "$idKindCase.jsonl"), ('{"Kind":0,"v":{"version":3,"sessionId":"' + $idKindCase + '","requests":[]}}' + "`n" + $kind2Hi + "`n"), $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fx9 "$idStrKind.jsonl"), ('{"kind":"0","v":{"version":3,"sessionId":"' + $idStrKind + '","requests":[]}}' + "`n"), $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fx9 "$idKind99.jsonl"), ($kind2Hi + "`n" + '{"kind":99}' + "`n"), $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fx9 "$idNoPath.jsonl"), ('{"kind":1,"v":"x"}' + "`n"), $utf8NoBom)
    $pre9 = @{}
    foreach ($f in Get-ChildItem $fx9 -Filter '*.jsonl') { $pre9[$f.Name] = Get-Hash $f.FullName }
    $r = Invoke-Doctor @('-Path', $fx9, '-Language', 'en')
    Assert ($r.Exit -eq 2) 'T13 run exits 2'
    Assert ($r.Out -like '*4 scanned | 0 healthy | 0 repaired | 4 skipped | 0 failed*') 'none of the unrecognizable variants is healthy or repaired'
    Assert ($r.Out -like '*not a recognized session log record*') 'unrecognizable records reported as such'
    $unchanged9 = $true
    foreach ($n in $pre9.Keys) { if ((Get-Hash (Join-Path $fx9 $n)) -ne $pre9[$n]) { $unchanged9 = $false } }
    Assert $unchanged9 'all four files left byte-identical'
    Assert (-not (Get-ChildItem $fx9 -Filter '*.bak')) 'no backups written in T13'
    Remove-Item $fx9 -Recurse -Force

    # -----------------------------------------------------------------------
    Write-Host 'T14: a non-file squatting on the .bak path fails the repair / 非文件占据 .bak 路径时修复必须失败'
    $fx10 = New-FixtureDir
    $idBakDir = 'baba0001-0000-0000-0000-000000000001'
    $pBakDir = Join-Path $fx10 "$idBakDir.jsonl"
    [System.IO.File]::WriteAllText($pBakDir, ($kind2Hi + "`n"), $utf8NoBom)
    New-Item -ItemType Directory -Path (Join-Path $fx10 "$idBakDir.jsonl.bak") | Out-Null
    $preBakDir = Get-Hash $pBakDir
    $r = Invoke-Doctor @('-Path', $fx10, '-Language', 'en')
    Assert ($r.Exit -eq 1) 'repair with a directory as .bak exits 1'
    Assert ($r.Out.Contains('could not create backup')) 'backup failure reported'
    Assert ((Get-Hash $pBakDir) -eq $preBakDir) 'file was not repaired without a real backup'
    Assert (Test-Path (Join-Path $fx10 "$idBakDir.jsonl.bak") -PathType Container) 'squatting directory left untouched'
    Assert (-not (Get-ChildItem $fx10 -Filter '*.repair-tmp')) 'T14: no temp files left behind'
    Remove-Item $fx10 -Recurse -Force

    # -----------------------------------------------------------------------
    Write-Host 'T15: a missing -Path entry fails the run; the rest is still scanned / -Path 有条目缺失时按失败退出,其余照常扫描'
    $fx11 = New-FixtureDir
    $idPart = 'fafa0001-0000-0000-0000-000000000001'
    [System.IO.File]::WriteAllText((Join-Path $fx11 "$idPart.jsonl"), ($kind2Hi + "`n"), $utf8NoBom)
    # PowerShell's -File mode cannot pass an array parameter, so this one
    # test invokes via -Command to exercise the multi-path branch.
    # PowerShell 的 -File 模式无法传数组参数,因此本测试改用 -Command 调用
    # 以覆盖多路径分支。
    $missing = Join-Path $fx11 'no-such-dir'
    $out15 = (& $engine -NoProfile -ExecutionPolicy Bypass -Command "& '$mainScript' -Force -Path '$fx11', '$missing' -Language en" 2>&1 | Out-String)
    $r = [pscustomobject]@{ Out = $out15; Exit = $LASTEXITCODE }
    Assert ($r.Exit -eq 1) 'partially missing -Path exits 1'
    Assert ($r.Out -like '*-Path entry not found*') 'missing entry warned about'
    Assert ($r.Out -like '*1 scanned | 0 healthy | 1 repaired | 0 skipped | 0 failed*') 'existing path still scanned and repaired'
    Assert ($r.Out.Contains('results are incomplete')) 'summary calls out incomplete results'
    Assert (-not ($r.Out -like '*Great news*')) 'no all-good claim when a path was not scanned'
    Remove-Item $fx11 -Recurse -Force

    # -----------------------------------------------------------------------
    Write-Host 'T16: an unenumerable location is a loud scan failure / 无法枚举的位置必须响亮地报失败'
    # A User-style directory whose emptyWindowChatSessions is a FILE: the
    # location is discovered, but enumerating it must fail - deterministically
    # and on every platform. Guards against engines that swallow enumeration
    # errors silently (PowerShell 7's Get-ChildItem does).
    # 一个 User 形态的目录,其 emptyWindowChatSessions 是文件:位置会被发现,
    # 但枚举它必然失败——在所有平台上都确定复现。防的是把枚举错误静默吞掉
    # 的引擎行为(PowerShell 7 的 Get-ChildItem 就会这样)。
    $fx12 = New-FixtureDir
    $gs = Join-Path $fx12 'globalStorage'
    New-Item -ItemType Directory -Path $gs | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $gs 'emptyWindowChatSessions'), 'not a directory', $utf8NoBom)
    $r = Invoke-Doctor @('-Path', $fx12, '-Language', 'en')
    Assert ($r.Exit -eq 1) 'enumeration failure exits 1'
    Assert ($r.Out.Contains('ERROR: cannot scan')) 'scan error reported with the location'
    Assert ($r.Out.Contains('results are incomplete')) 'incomplete results called out'
    Assert (-not ($r.Out -like '*Great news*')) 'no all-good claim on enumeration failure'
    Remove-Item $fx12 -Recurse -Force

    # -----------------------------------------------------------------------
    Write-Host 'T17: mode-less headers from <=1.0.0 are rebuilt / 重建 <=1.0.0 合成的缺 mode 头部'
    # VS Code opens such sessions, but every save fails ("error diffing at
    # .inputState.mode") and messages typed after the repair are lost when
    # the window closes. The rebuild must keep the session id (file name),
    # the original creationDate, and every line below the header.
    # VS Code 能打开这类会话，但每次保存都失败（"error diffing at
    # .inputState.mode"），修复后输入的消息在窗口关闭时丢失。重建必须保留
    # 会话 ID（文件名）、原 creationDate 以及头部之下的每一行。
    $fx13 = New-FixtureDir
    $idLegacy = 'dede0001-0000-0000-0000-000000000001'
    $idModern = 'dede0002-0000-0000-0000-000000000002'
    $pLegacy = Join-Path $fx13 "$idLegacy.jsonl"
    [System.IO.File]::WriteAllText($pLegacy, ((New-LegacyInitLine $idLegacy) + "`n" + '{"kind":1,"k":["customTitle"],"v":"Repaired by 1.0.0"}' + "`n" + $kind2Hi + "`n"), $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fx13 "$idModern.jsonl"), ((New-InitLine $idModern) + "`n" + $kind2Hi + "`n"), $utf8NoBom)
    $preLegacyLines = @([System.IO.File]::ReadAllLines($pLegacy))
    $preLegacyHash = Get-Hash $pLegacy
    $r = Invoke-Doctor @('-Path', $fx13, '-Language', 'en')
    Assert ($r.Exit -eq 0) 'T17 repair exits 0'
    Assert ($r.Out -like '*2 scanned | 1 healthy | 1 repaired | 0 skipped | 0 failed*') 'legacy header repaired, modern header healthy'
    Assert ($r.Out -like '*VS Code fails to save*') 'save-crash reason shown'
    Assert ($r.Out -like '*Repaired by 1.0.0*') 'session title shown for the rebuilt file'
    $lFix = @([System.IO.File]::ReadAllLines($pLegacy))
    Assert ($lFix.Count -eq $preLegacyLines.Count) 'line count unchanged by the rebuild'
    $jFix = $lFix[0] | ConvertFrom-Json
    Assert ($jFix.v.inputState.mode.id -eq 'agent' -and $jFix.v.inputState.mode.kind -eq 'agent') 'rebuilt header carries inputState.mode'
    Assert ($jFix.v.sessionId -eq $idLegacy -and $jFix.v.creationDate -eq 1750000000000) 'session id and original creationDate preserved'
    $tailSame = $true
    for ($t = 1; $t -lt $lFix.Count; $t++) { if ($lFix[$t] -cne $preLegacyLines[$t]) { $tailSame = $false } }
    Assert $tailSame 'every line below the header preserved byte-for-byte'
    Assert ((Get-Hash "$pLegacy.bak") -eq $preLegacyHash) 'backup holds the pre-rebuild bytes'
    $r = Invoke-Doctor @('-Path', $fx13, '-Language', 'en')
    Assert ($r.Exit -eq 0 -and $r.Out -like '*2 scanned | 2 healthy | 0 repaired*') 'second run reports both healthy (rebuild is idempotent)'
    Remove-Item $fx13 -Recurse -Force

    # -----------------------------------------------------------------------
    Write-Host 'T18: mode-less headers not from this tool are skipped / 非本工具合成的缺 mode 头部只跳过'
    # Both files crash VS Code's save path, but neither matches the template
    # this tool synthesizes - rewriting them could destroy data the tool
    # does not understand, so they are reported and left alone.
    # 两个文件都会让 VS Code 的保存路径崩溃，但都不是本工具合成的模板——重
    # 写它们可能毁掉工具不理解的数据，因此只报告、不动手。
    $fx14 = New-FixtureDir
    $idForeign = 'fefe0001-0000-0000-0000-000000000001'    # extra field / 多一个字段
    $idNullMode = 'fefe0002-0000-0000-0000-000000000002'   # explicit "mode":null also crashes the differ / 显式 "mode":null 同样让差分器崩溃
    [System.IO.File]::WriteAllText((Join-Path $fx14 "$idForeign.jsonl"), ('{"kind":0,"v":{"version":3,"creationDate":1750000000000,"customTitle":"kept","initialLocation":"panel","responderUsername":"GitHub Copilot","sessionId":"' + $idForeign + '","hasPendingEdits":false,"requests":[],"pendingRequests":[],"inputState":{"attachments":[]}}}' + "`n"), $utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $fx14 "$idNullMode.jsonl"), ('{"kind":0,"v":{"version":3,"creationDate":1750000000000,"initialLocation":"panel","responderUsername":"GitHub Copilot","sessionId":"' + $idNullMode + '","hasPendingEdits":false,"requests":[],"pendingRequests":[],"inputState":{"attachments":[],"mode":null}}}' + "`n"), $utf8NoBom)
    $pre14 = @{}
    foreach ($f in Get-ChildItem $fx14 -Filter '*.jsonl') { $pre14[$f.Name] = Get-Hash $f.FullName }
    $r = Invoke-Doctor @('-Path', $fx14, '-Language', 'en')
    Assert ($r.Exit -eq 2) 'T18 exits 2 (skipped, none failed)'
    Assert ($r.Out -like '*2 scanned | 0 healthy | 0 repaired | 2 skipped | 0 failed*') 'both foreign mode-less headers skipped, neither healthy'
    Assert ($r.Out -like '*does not match the template*') 'foreign-header skip reason shown'
    $unchanged14 = $true
    foreach ($n in $pre14.Keys) { if ((Get-Hash (Join-Path $fx14 $n)) -ne $pre14[$n]) { $unchanged14 = $false } }
    Assert $unchanged14 'both files left byte-identical'
    Assert (-not (Get-ChildItem $fx14 -Filter '*.bak')) 'no backups written in T18'
    Remove-Item $fx14 -Recurse -Force
} finally {
    foreach ($d in $script:FixtureDirs) {
        Remove-Item $d -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# ---------------------------------------------------------------------------
Write-Host ''
if ($script:fails -eq 0) {
    Write-Host "All $script:passes assertions passed. / 全部 $script:passes 项断言通过。" -ForegroundColor Green
    exit 0
} else {
    Write-Host "$script:fails of $($script:passes + $script:fails) assertions FAILED. / $($script:passes + $script:fails) 项断言中有 $script:fails 项失败。" -ForegroundColor Red
    exit 1
}
