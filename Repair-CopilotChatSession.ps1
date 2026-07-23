<#
.SYNOPSIS
    Repairs VS Code GitHub Copilot chat sessions that will not open from the
    chat history list, and rebuilds headers synthesized by this tool before
    v1.1.0 that made every save of the session fail.
    修复在 VS Code GitHub Copilot 历史对话列表中点击后无法打开的会话，并重建
    本工具 v1.1.0 之前合成的、会导致会话保存必失败的头部。

.DESCRIPTION
    VS Code stores each Copilot chat session as a .jsonl log file. The first
    line must be a '{"kind":0,...}' record holding the initial session state;
    every following line is an incremental edit. Two corruption variants are
    documented in microsoft/vscode#308730: the first line is missing (an
    intermittent VS Code bug), or a stray UTF-8 BOM sits at the start of the
    file. Either way, clicking the session in the history list silently does
    nothing.

    A third defect breaks saving instead of opening: a line-1 header that
    lacks inputState.mode - notably the headers this tool itself synthesized
    before v1.1.0. VS Code opens such a session, but every attempt to
    persist it fails ("error diffing at .inputState.mode", surfaced once per
    window as an "Error serializing chat session for storage" dialog), and
    messages added afterwards are lost when the window closes.

    This script scans all known session storage locations (workspace
    sessions, empty-window sessions and transferred sessions, for VS Code
    Stable / Insiders / VSCodium), detects all three defects, and repairs
    them: it prepends a synthesized, minimal initialization record, rewrites
    the file without the BOM, and/or rebuilds a mode-less header - the
    latter only when the header matches this tool's own former template
    character for character, so nothing this tool did not create is ever
    rewritten.
    All chat content already in the file is preserved byte for byte. Files
    damaged in any other way (unparseable lines, a kind:0 record that is not
    the line-1 header) are skipped and reported, never guessed at. Only
    session schema version 3 - the only version VS Code has ever written to
    this store - is supported; locations on an unknown version are reported
    and left alone.

    VS Code 将每个 Copilot 聊天会话保存为一个 .jsonl 日志文件：首行必须是
    '{"kind":0,...}' 初始状态记录，后续每行是增量修改。官方 issue
    （microsoft/vscode#308730）记录了两种损坏变体：首行缺失（VS Code 的偶发
    bug），或文件开头混入 UTF-8 BOM。两种情况下点击历史条目都毫无反应。
    第三种缺陷坏的不是打开而是保存：首行头部缺少 inputState.mode——尤其是
    本工具 v1.1.0 之前自己合成的头部。VS Code 能打开这样的会话，但每次持久
    化都会失败（"error diffing at .inputState.mode"，每个窗口以"序列化聊天
    会话以进行存储时出错"对话框提示一次），之后新增的消息在窗口关闭时丢失。
    本脚本扫描所有已知的会话存储位置，修复这三种缺陷：补上合成的最小初始化
    记录、去掉 BOM 重写文件、和/或重建缺 mode 的头部——重建仅在头部与本工
    具旧版模板逐字符一致时进行，绝不重写非本工具生成的内容。文件中已有的聊
    天内容逐字节保留。其他形式的损坏（无法解析的行、kind:0 记录不是首行头
    部）一律跳过并报告，绝不瞎猜。仅支持会话数据格式版本 3（VS Code 自该存
    储出现以来写入的唯一版本）；检测到未知版本的位置会被报告并保持原样。

.PARAMETER Language
    Output language: 'auto' (default, follows the system language settings),
    'en' (English) or 'zh' (Simplified Chinese).
    输出语言：'auto'（默认，跟随系统语言设置）、'en'（英文）或 'zh'（简体中文）。

.PARAMETER DryRun
    Preview mode: report what would be repaired without modifying any file.
    预览模式：只报告将要修复的内容，不改动任何文件。

.PARAMETER NoBackup
    Do not create a '<file>.jsonl.bak' backup before repairing a file.
    By default a backup is always created (an existing .bak is never
    overwritten, so the earliest state is kept).
    修复前不创建 '<文件>.jsonl.bak' 备份。默认总是创建备份（已存在的 .bak
    不会被覆盖，因此保留的是最早的状态）。

.PARAMETER Force
    Repair or restore even while VS Code appears to be running. By default
    the script refuses to modify files when a VS Code process is detected,
    because VS Code may write the same session files concurrently and one
    side's changes would be lost.
    即使检测到 VS Code 正在运行也执行修复/还原。默认检测到 VS Code 进程时
    拒绝修改文件——VS Code 可能并发写入同一批会话文件，双方的改动会互相
    覆盖。

.PARAMETER Path
    One or more directories to scan instead of the auto-detected VS Code
    locations. Each may be a session directory containing *.jsonl files, or a
    VS Code 'User' data directory (its workspaceStorage/globalStorage
    subfolders are then expanded automatically). Useful for portable installs,
    custom --user-data-dir setups, or hosts where remote session data
    actually exists (sessions usually live on the local client machine).
    指定要扫描的目录（替代自动探测）。每一项可以是直接存放 *.jsonl 的会话目
    录，也可以是 VS Code 的 'User' 数据目录（会自动展开其 workspaceStorage/
    globalStorage 子目录）。适用于便携版、自定义 --user-data-dir，或确认远
    程主机上确实存在会话文件的场景（会话通常存储在本地客户端）。

.PARAMETER RestoreBackups
    Undo mode: restore every '<file>.jsonl.bak' backup found in the scanned
    locations back over its .jsonl file. Before overwriting, the current file
    is saved first to '<file>.jsonl.pre-restore-<timestamp>.bak', so messages
    added after the repair are never silently destroyed. Backup files are kept
    after restoring.
    撤销模式：把扫描位置中找到的所有 '<文件>.jsonl.bak' 备份恢复为原文件。
    覆盖之前会先把当前文件快照为 '<文件>.jsonl.pre-restore-<时间戳>.bak'，
    修复之后新增的消息绝不会被悄悄毁掉。恢复后备份文件仍会保留。

.EXAMPLE
    .\Repair-CopilotChatSession.ps1 -DryRun
    Preview which sessions would be repaired, changing nothing.
    预览哪些会话将被修复，不做任何改动。

.EXAMPLE
    .\Repair-CopilotChatSession.ps1
    Scan and repair, writing a .bak backup next to each repaired file.
    扫描并修复，在每个被修复的文件旁写入 .bak 备份。

.EXAMPLE
    .\Repair-CopilotChatSession.ps1 -Language en
    Repair with English output.
    以英文输出运行修复。

.EXAMPLE
    .\Repair-CopilotChatSession.ps1 -Path "D:\PortableVSCode\data\user-data\User"
    Scan a portable VS Code installation only.
    只扫描便携版 VS Code。

.NOTES
    Project : vscode-copilot-chat-doctor
    Version : 1.1.0
    License : Apache-2.0
    Exit codes / 退出码 :
        0 = success, nothing left to do (including "nothing to repair"; a
            -DryRun preview that only finds pending repairs also exits 0)
            成功（包括"没有需要修复的"；-DryRun 预览仅发现待修复项时同样
            返回 0）
        1 = at least one repair, restore, or scan step failed, or the run was
            refused because VS Code is running (see -Force)
            至少一步修复/还原/扫描失败，或因 VS Code 正在运行而拒绝执行
        2 = no failures, but some files were skipped and need manual review
            没有失败，但有文件被跳过，需要人工检查
    Works on Windows PowerShell 5.1 and PowerShell 7+ (Windows/macOS/Linux).
    After repairing, restart VS Code or run 'Developer: Reload Window'.
    支持 Windows PowerShell 5.1 与 PowerShell 7+。修复后请重启 VS Code 或执行
    "Developer: Reload Window"。

.LINK
    https://github.com/dongshunyao/vscode-copilot-chat-doctor
#>
#Requires -Version 5.1
[CmdletBinding()]
param(
    [ValidateSet('auto', 'en', 'zh')]
    [string]$Language = 'auto',

    [switch]$DryRun,

    [switch]$NoBackup,

    [switch]$Force,

    [string[]]$Path,

    [switch]$RestoreBackups
)

# ============================================================================
#  Console encoding setup, so Simplified Chinese text renders correctly in both Windows
#  PowerShell 5.1 and PowerShell 7 consoles. Everything is best-effort.
#  控制台编码设置：让简体中文在 Windows PowerShell 5.1 与 PowerShell 7 控制台中都
#  能正确显示。全部为“尽力而为”，失败不影响运行。
# ============================================================================
$script:OnWindows = $true
if ($PSVersionTable.PSEdition -eq 'Core') { $script:OnWindows = [bool]$IsWindows }
if ($script:OnWindows) {
    try { $null = & chcp.com 65001 2>$null } catch { }
}
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }
try { $OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }

# UTF-8 without BOM, matching how VS Code itself writes .jsonl session files.
# 无 BOM 的 UTF-8，与 VS Code 自身写入 .jsonl 会话文件的编码一致。
$script:Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

# The only session schema version this tool knows how to synthesize. VS Code
# has written version 3 since the .jsonl store appeared; if a location turns
# out to use a different version, its files are reported and left alone.
# 本工具唯一会合成的会话数据格式版本。自 .jsonl 存储出现以来 VS Code 写入的
# 一直是版本 3；检测到其他版本的位置会被报告并保持原样。
$script:KnownSchemaVersion = 3

# Locations that could not be enumerated; a non-zero count fails the run.
# 无法枚举的位置计数；非零时整次运行按失败退出。
$script:ScanFailures = 0

# ============================================================================
#  Localized messages / 本地化消息
# ============================================================================
if ($Language -eq 'auto') {
    # On real zh-CN Windows systems, Windows PowerShell 5.1 (.NET Framework)
    # has been observed to report en-US for Get-UICulture even though the
    # display language is Chinese - so consult the regional format as well.
    # Any zh* hit selects Chinese.
    # 在真实的 zh-CN Windows 上，Windows PowerShell 5.1（.NET Framework）的
    # Get-UICulture 可能返回 en-US——因此同时参考区域格式。任一信号为 zh*
    # 即选择中文。
    $langHints = @()
    try { $langHints += (Get-UICulture).Name } catch { }
    try { $langHints += (Get-Culture).Name } catch { }
    if (@($langHints | Where-Object { $_ -like 'zh*' }).Count -gt 0) { $Language = 'zh' } else { $Language = 'en' }
}

$Messages = @{
    en = @{
        Banner            = 'Copilot Chat Doctor - repair unopenable VS Code Copilot chat sessions'
        StartTime         = 'Started : {0}'
        ModeDryRun        = 'Mode    : DRY RUN (preview only, no files will be modified)'
        ModeRepair        = 'Mode    : REPAIR (a .bak backup is written before each fix)'
        ModeRepairNoBak   = 'Mode    : REPAIR (backups DISABLED via -NoBackup)'
        ModeRestore       = 'Mode    : RESTORE (copy .bak backups back over session files)'
        VSCodeBlocked     = 'ERROR: VS Code appears to be running ({0} process(es)). It may write the same session files concurrently. Close VS Code and run again, or re-run with -Force to proceed anyway.'
        VSCodeForced      = 'WARNING: VS Code appears to be running ({0} process(es)); continuing because of -Force. Concurrent writes by VS Code may be lost.'
        Step1             = '[1/3] Locating chat session storage ...'
        DetectedVariants  = '  Detected installation(s): {0}'
        NoUserDirs        = '  No VS Code user-data directory was found. Is VS Code installed?'
        PathNotFound      = '  WARNING: -Path entry not found, skipping: {0}'
        PathNoneResolved  = '  ERROR: none of the -Path entries could be resolved.'
        NoLocations       = '  No chat session storage location was found. Nothing to do.'
        LocationsFound    = '  {0} storage location(s) to scan.'
        LocWorkspace      = 'Workspace: {0}'
        LocEmptyWindow    = 'Empty-window sessions (no folder open)'
        LocTransferred    = 'Transferred sessions (moved between windows)'
        LocCustom         = 'Custom path'
        VariantTag        = ' [{0}]'
        Step2             = '[2/3] Scanning session files ...'
        ScanLoc           = '  [{0}/{1}] {2}'
        ScanLocPath       = '        Path    : {0}'
        ScanLocCount      = '        Sessions: {0} total, {1} healthy, {2} broken'
        TotalScanned      = '  Total: {0} session file(s), {1} to repair.'
        Step3             = '[3/3] Repairing broken sessions ...'
        Step3Dry          = '[3/3] Preview of repairs (dry run) ...'
        NothingToRepair   = '  Nothing to repair - no missing-header or BOM corruption found.'
        RepairLocHeader   = '  Location: {0}'
        FixedItem         = '    [FIXED]     {0}  "{1}"  <- {2}'
        WouldFixItem      = '    [WOULD FIX] {0}  "{1}"  <- {2}'
        ReasonNoInit      = 'missing kind:0 header line'
        ReasonBom         = 'stray UTF-8 BOM at file start'
        ReasonBoth        = 'UTF-8 BOM + missing kind:0 header line'
        ReasonSaveCrash   = 'header lacks inputState.mode - the session opens but VS Code fails to save it'
        SkippedItem       = '    [SKIPPED]   {0}  line {1} holds a kind:0 record that is not the line-1 header; please inspect manually'
        SkippedBadLine    = '    [SKIPPED]   {0}  line {1} is not valid JSON - damaged beyond a missing header; left untouched'
        SkippedBadOp      = '    [SKIPPED]   {0}  line {1} is not a recognized session log record; left untouched'
        SkippedVersion    = '    [SKIPPED]   {0} file(s): this location uses session schema version {1}, but this tool only knows version {2}. Update the tool.'
        SkippedForeignHdr = '    [SKIPPED]   {0}  header lacks inputState.mode (VS Code cannot save this session) but does not match the template this tool synthesizes; left untouched - please report this file'
        FailedValidate    = '    [FAILED]    {0}  synthesized record failed JSON validation'
        FailedBackup      = '    [FAILED]    {0}  could not create backup: {1}'
        FailedTempCheck   = '    [FAILED]    {0}  repaired copy failed validation; original file left untouched'
        FailedException   = '    [FAILED]    {0}  error: {1}'
        ScanError         = '  ERROR: cannot scan {0}: {1}'
        BackupTag         = '  (backup: {0})'
        Untitled          = '(untitled session)'
        SummaryHeader     = 'Summary'
        SumPerLoc         = '  {0,-5} total, {1,-5} healthy, {2,-5} repaired, {3,-5} skipped, {4,-5} failed | {5}'
        SumTotals         = '  Overall: {0} scanned | {1} healthy | {2} repaired | {3} skipped | {4} failed'
        SumTotalsDry      = '  Overall: {0} scanned | {1} healthy | {2} would be repaired | {3} skipped | {4} failed'
        BackupNote        = '  Backups were written next to each repaired file (*.jsonl.bak). Use -RestoreBackups to undo.'
        ReloadHint        = 'Now restart VS Code (or run "Developer: Reload Window" from the Command Palette). The repaired sessions should open again.'
        DryRunHint        = 'Run the script again without -DryRun to apply these repairs.'
        AllGoodHint       = 'Great news - no session shows the defects this tool repairs (missing header / BOM / mode-less header).'
        FailHint          = 'Some sessions could not be repaired. They were left unchanged (or restored from backup).'
        SkippedHint       = 'Some files were skipped and need manual inspection - see the skipped entries above.'
        ScanFailHint      = 'Some locations could not be scanned (see the errors above) - the results are incomplete.'
        RestoreScan       = '[RESTORE] Looking for *.jsonl.bak backups ...'
        RestoreItem       = '  [RESTORED]      {0}'
        RestoreSnapTag    = '  (current file saved to: {0})'
        WouldRestoreItem  = '  [WOULD RESTORE] {0}'
        RestoreFailed     = '  [FAILED]        {0}  error: {1}'
        RestoreNone       = '  No backup files were found.'
        RestoreSummary    = '  {0} file(s) restored, {1} failed. Backup files were kept.'
        RestoreSummaryDry = '  {0} file(s) would be restored.'
        Elapsed           = 'Done in {0:N1} s.'
    }
    zh = @{
        Banner            = 'Copilot Chat Doctor - 修复 VS Code 中无法打开的 Copilot 历史对话'
        StartTime         = '开始时间：{0}'
        ModeDryRun        = '运行模式：预览（DRY RUN，不会修改任何文件）'
        ModeRepair        = '运行模式：修复（每个文件修复前会先写入 .bak 备份）'
        ModeRepairNoBak   = '运行模式：修复（已通过 -NoBackup 关闭备份）'
        ModeRestore       = '运行模式：还原（把 .bak 备份复制回会话文件）'
        VSCodeBlocked     = '错误：检测到 VS Code 正在运行（{0} 个进程），它可能并发写入同一批会话文件。请关闭 VS Code 后重新运行；或使用 -Force 强制继续。'
        VSCodeForced      = '警告：检测到 VS Code 正在运行（{0} 个进程），因指定了 -Force 而继续执行。VS Code 的并发写入可能丢失。'
        Step1             = '【1/3】定位聊天会话存储位置 ...'
        DetectedVariants  = '  检测到的安装版本：{0}'
        NoUserDirs        = '  未找到 VS Code 用户数据目录，请确认已安装 VS Code。'
        PathNotFound      = '  警告：-Path 指定的路径不存在，已跳过：{0}'
        PathNoneResolved  = '  错误：-Path 指定的路径全部无法解析。'
        NoLocations       = '  未找到任何会话存储位置，无需处理。'
        LocationsFound    = '  共 {0} 个存储位置待扫描。'
        LocWorkspace      = '工作区：{0}'
        LocEmptyWindow    = '空窗口会话（未打开文件夹时的对话）'
        LocTransferred    = '跨窗口转移的会话'
        LocCustom         = '自定义路径'
        VariantTag        = '（{0}）'
        Step2             = '【2/3】扫描会话文件 ...'
        ScanLoc           = '  [{0}/{1}] {2}'
        ScanLocPath       = '        路径：{0}'
        ScanLocCount      = '        会话：共 {0} 个，健康 {1} 个，损坏 {2} 个'
        TotalScanned      = '  合计：{0} 个会话文件，其中 {1} 个需要修复。'
        Step3             = '【3/3】修复损坏的会话 ...'
        Step3Dry          = '【3/3】修复预览（DRY RUN）...'
        NothingToRepair   = '  没有需要修复的会话——未发现缺首行或 BOM 损坏。'
        RepairLocHeader   = '  位置：{0}'
        FixedItem         = '    [已修复]   {0}  「{1}」  <- {2}'
        WouldFixItem      = '    [待修复]   {0}  「{1}」  <- {2}'
        ReasonNoInit      = '缺少 kind:0 初始化首行'
        ReasonBom         = '文件开头混入了 UTF-8 BOM'
        ReasonBoth        = 'BOM + 缺少 kind:0 初始化首行'
        ReasonSaveCrash   = '头部缺少 inputState.mode——会话能打开但 VS Code 保存必失败'
        SkippedItem       = '    [已跳过]   {0}  第 {1} 行的 kind:0 记录不是合法的首行头部，结构异常，建议人工检查'
        SkippedBadLine    = '    [已跳过]   {0}  第 {1} 行不是合法 JSON——损坏不止缺首行，已保持原样'
        SkippedBadOp      = '    [已跳过]   {0}  第 {1} 行不是可识别的会话日志记录，已保持原样'
        SkippedVersion    = '    [已跳过]   {0} 个文件：此位置使用会话数据格式版本 {1}，本工具仅支持版本 {2}，请更新工具。'
        SkippedForeignHdr = '    [已跳过]   {0}  头部缺少 inputState.mode（VS Code 无法保存该会话），但与本工具的合成模板不符，已保持原样，欢迎提 issue 反馈'
        FailedValidate    = '    [失败]     {0}  合成的初始化记录未通过 JSON 校验'
        FailedBackup      = '    [失败]     {0}  无法创建备份：{1}'
        FailedTempCheck   = '    [失败]     {0}  修复副本未通过校验，原文件保持未动'
        FailedException   = '    [失败]     {0}  发生错误：{1}'
        ScanError         = '  错误：无法扫描 {0}：{1}'
        BackupTag         = '  （备份：{0}）'
        Untitled          = '（无标题会话）'
        SummaryHeader     = '结果汇总'
        SumPerLoc         = '  共 {0,-4} | 健康 {1,-4} | 修复 {2,-4} | 跳过 {3,-4} | 失败 {4,-4} | {5}'
        SumTotals         = '  合计：扫描 {0} 个 | 健康 {1} 个 | 修复 {2} 个 | 跳过 {3} 个 | 失败 {4} 个'
        SumTotalsDry      = '  合计：扫描 {0} 个 | 健康 {1} 个 | 待修复 {2} 个 | 跳过 {3} 个 | 失败 {4} 个'
        BackupNote        = '  备份已写在每个被修复文件旁（*.jsonl.bak）。如需撤销修复，可运行 -RestoreBackups。'
        ReloadHint        = '现在请重启 VS Code（或在命令面板执行 "Developer: Reload Window"），之后上述会话即可正常打开。'
        DryRunHint        = '确认无误后，去掉 -DryRun 再次运行即可实际修复。'
        AllGoodHint       = '太好了，没有发现本工具所修复类型的缺陷（缺首行 / BOM / 缺 mode 的头部）。'
        FailHint          = '部分会话修复失败，这些文件保持原样（或已从备份还原）。'
        SkippedHint       = '部分文件被跳过，需要人工检查——见上方的跳过条目。'
        ScanFailHint      = '部分位置无法扫描（见上方错误），以上结果并不完整。'
        RestoreScan       = '【还原】查找 *.jsonl.bak 备份文件 ...'
        RestoreItem       = '  [已还原]   {0}'
        RestoreSnapTag    = '  （当前文件已快照为：{0}）'
        WouldRestoreItem  = '  [待还原]   {0}'
        RestoreFailed     = '  [失败]     {0}  发生错误：{1}'
        RestoreNone       = '  未找到任何备份文件。'
        RestoreSummary    = '  已还原 {0} 个文件，失败 {1} 个。备份文件已保留。'
        RestoreSummaryDry = '  共 {0} 个文件可还原。'
        Elapsed           = '完成，耗时 {0:N1} 秒。'
    }
}
$M = $Messages[$Language]

# ============================================================================
#  Helper functions / 辅助函数
# ============================================================================

# Read only the first line of a file without loading the whole file.
# 只读取文件首行，避免加载整个文件。
function Read-FirstLine {
    param([string]$LiteralPath)
    $sr = $null
    try {
        $sr = New-Object System.IO.StreamReader($LiteralPath)
        return $sr.ReadLine()
    } catch {
        return $null
    } finally {
        if ($sr) { $sr.Dispose() }
    }
}

# Parse a JSON string; return $null instead of throwing on bad input.
# ConvertFrom-Json exists in both PowerShell 5.1 and 7+, unlike the .NET
# Framework-only JavaScriptSerializer, which breaks on PowerShell 7.
# 解析 JSON 字符串；失败时返回 $null 而不是抛异常。ConvertFrom-Json 在
# PowerShell 5.1 和 7+ 中都可用；而 JavaScriptSerializer 仅存在于 .NET
# Framework，在 PowerShell 7 上会直接报错。
function ConvertFrom-JsonSafe {
    param([string]$Text)
    if (-not $Text) { return $null }
    try { return ($Text | ConvertFrom-Json -ErrorAction Stop) } catch { return $null }
}

# Case-SENSITIVE property lookup. PowerShell's property access is
# case-insensitive ('$o.kind' also finds "Kind"), but VS Code reads these
# records in JavaScript, where "Kind" is NOT "kind". Only the record-shape
# check below uses this, so the tool judges files by the rules VS Code
# follows without the lookup spreading through the rest of the code.
# 大小写敏感的属性查找。PowerShell 的属性访问不区分大小写（'$o.kind' 也能取
# 到 "Kind"），但 VS Code 用 JavaScript 读取这些记录，"Kind" 不等于 "kind"。
# 仅供下方的记录形态检查使用——既让工具按 VS Code 的规则评判文件，又不让
# 这种查找方式蔓延到其余代码。
function Get-JsonProp {
    param($Object, [string]$Name)
    if ($null -eq $Object) { return $null }
    foreach ($p in $Object.PSObject.Properties) {
        if ($p.Name -ceq $Name) { return $p }
    }
    return $null
}

# One-level record-shape check, mirroring only the first dispatch VS Code's
# reader performs on a line: 'kind' (that exact casing) must be a JSON number
# among the known kinds 0-3 - "0", false or "Kind" would all make the
# JavaScript reader throw - kind:0 must carry an object 'v', and kind:1/2/3
# must carry an array 'k'. Returns the kind (0..3), or -1 for anything the
# reader would not recognize. Deliberately NOT a deep validator: key-path
# contents, push indexes and replayability are VS Code's business, not ours.
# 一层记录形态检查，只对应 VS Code 读取器对每行的第一层分发：'kind'（严格
# 此大小写）必须是已知类型 0-3 的 JSON 数字——"0"、false、"Kind" 都会让
# JavaScript 读取器抛异常——kind:0 必须带对象型 'v'，kind:1/2/3 必须带数组
# 型 'k'。返回 kind（0..3），读取器不认识的一律返回 -1。刻意不做深层校验：
# 键路径内容、追加索引、可重放性是 VS Code 的事，不是本工具的事。
function Get-RecordShape {
    param($Record)
    if ($Record -isnot [System.Management.Automation.PSCustomObject]) { return -1 }
    $kProp = Get-JsonProp $Record 'kind'
    if ($null -eq $kProp) { return -1 }
    $k = $kProp.Value
    if ($null -eq $k -or $k -isnot [ValueType] -or $k -is [bool] -or $k -is [datetime]) { return -1 }
    if ($k -eq 0) {
        $vProp = Get-JsonProp $Record 'v'
        if ($vProp -and $vProp.Value -is [System.Management.Automation.PSCustomObject]) { return 0 }
        return -1
    }
    if ($k -eq 1 -or $k -eq 2 -or $k -eq 3) {
        $pathProp = Get-JsonProp $Record 'k'
        if ($pathProp -and $pathProp.Value -is [array]) { return [int]$k }
        return -1
    }
    return -1
}

# Parse a line and return its record object when it is a valid kind:0
# initialization record; otherwise $null. The leading '{' check keeps
# PowerShell's pipeline from unwrapping a single-element top-level JSON
# array into its inner object.
# 解析一行，若它是合法的 kind:0 初始化记录则返回解析后的对象，否则返回
# $null。先检查首字符 '{'，防止 PowerShell 管道把单元素顶层 JSON 数组拆包
# 成内部对象。
function Get-InitRecord {
    param([string]$Line)
    if (-not $Line) { return $null }
    $t = $Line.TrimStart()
    if (-not $t.StartsWith('{')) { return $null }
    $o = ConvertFrom-JsonSafe $t
    if ((Get-RecordShape $o) -eq 0) { return $o }
    return $null
}

# Detect a line-1 header that VS Code can open but never save: session data
# format version 3, a non-null inputState, and a 'mode' that is missing or
# null. On every save, VS Code diffs the state loaded from disk against the
# live state, and the mode comparator reads a.id without a null guard
# ((a, b) => a.id === b.id in chatSessionOperationLog.ts, identical in
# 1.129.1 and 1.130.0): the write throws "error diffing at
# .inputState.mode", VS Code shows one "Error serializing chat session for
# storage" dialog per window, and everything typed afterwards is lost when
# the window closes. A mode of the wrong type (a string, an object without
# id) does NOT crash - the differ just records an update - so only
# missing/null counts. Headers of other schema versions are not judged.
# 检测 VS Code 能打开却永远无法保存的首行头部：数据格式版本 3、inputState
# 非 null、且 'mode' 缺失或为 null。每次保存时 VS Code 都会用磁盘加载的状
# 态与内存状态做 diff，而 mode 的比较器不做空值保护就读取 a.id
# （chatSessionOperationLog.ts 中的 (a, b) => a.id === b.id，1.129.1 与
# 1.130.0 完全一致）：写入抛出 "error diffing at .inputState.mode"，每个窗
# 口弹一次“序列化聊天会话以进行存储时出错”对话框，此后输入的内容都会在窗
# 口关闭时丢失。mode 类型不对（字符串、无 id 的对象）并不会崩——差分器只
# 是多记一次更新——因此仅缺失/null 才算。其他数据格式版本的头部不做评判。
function Test-SaveCrashHeader {
    param($InitObj)
    $v = (Get-JsonProp $InitObj 'v').Value
    $ver = Get-JsonProp $v 'version'
    if ($null -eq $ver -or $ver.Value -ne $script:KnownSchemaVersion) { return $false }
    $inputState = Get-JsonProp $v 'inputState'
    if ($null -eq $inputState -or $null -eq $inputState.Value) { return $false }
    if ($inputState.Value -isnot [System.Management.Automation.PSCustomObject]) { return $true }
    $mode = Get-JsonProp $inputState.Value 'mode'
    return ($null -eq $mode -or $null -eq $mode.Value)
}

# Check whether a file starts with a UTF-8 BOM. VS Code's session reader
# rejects files that begin with a BOM - the second corruption variant
# documented in microsoft/vscode#308730.
# 检测文件是否以 UTF-8 BOM 开头。VS Code 的会话读取器会拒绝以 BOM 开头的
# 文件——这是官方 issue（microsoft/vscode#308730）记录的第二种损坏变体。
function Test-Utf8Bom {
    param([string]$LiteralPath)
    $fs = $null
    try {
        $fs = [System.IO.File]::OpenRead($LiteralPath)
        $buf = New-Object byte[] 3
        $n = $fs.Read($buf, 0, 3)
        return ($n -eq 3 -and $buf[0] -eq 0xEF -and $buf[1] -eq 0xBB -and $buf[2] -eq 0xBF)
    } catch {
        return $false
    } finally {
        if ($fs) { $fs.Dispose() }
    }
}

# One streaming pass over a broken session file: every non-empty line must
# parse as a JSON object (VS Code's reader hands each line to JSON.parse, so
# an unparseable or whitespace-only line keeps the session broken no matter
# what we prepend) AND be a record shape the reader recognizes (see
# Get-RecordShape); a kind:0 record anywhere but a valid line-1 header is a
# structural anomaly we refuse to touch; the session title is collected
# along the way. Lines are parsed one at a time and dropped, so memory stays
# flat even for very large sessions.
# 对损坏会话文件做一遍流式扫描：每个非空行都必须能解析为 JSON 对象（VS Code
# 的读取器把每行交给 JSON.parse，无法解析或纯空白的行无论我们补什么首行都
# 会让会话继续打不开），并且必须是读取器认识的记录形态（见 Get-RecordShape）；
# kind:0 记录若不是合法的首行头部即属结构异常，拒绝处理；同时顺带提取会话
# 标题。逐行解析、用完即弃，超大会话的内存占用也保持平稳。
function Get-SessionScan {
    param([string]$LiteralPath, [bool]$FirstLineIsInit)
    $badLineNo = 0
    $badOpLineNo = 0
    $kind0LineNo = 0
    $custom = $null
    $firstMsg = $null
    $sr = $null
    try {
        $sr = New-Object System.IO.StreamReader($LiteralPath)
        $lineNo = 0
        while ($null -ne ($raw = $sr.ReadLine())) {
            $lineNo++
            # Only truly empty lines are ignorable: VS Code skips empty
            # strings but hands a whitespace-only line to JSON.parse.
            # 只有真正的空行可以忽略：VS Code 跳过空字符串，但纯空白行会被
            # 交给 JSON.parse。
            if ($raw.Length -eq 0) { continue }
            $t = $raw.Trim()
            if ($t.Length -eq 0 -or -not $t.StartsWith('{')) { $badLineNo = $lineNo; break }
            $o = ConvertFrom-JsonSafe $t
            if ($null -eq $o) { $badLineNo = $lineNo; break }
            $shape = Get-RecordShape $o
            if ($shape -lt 0) { $badOpLineNo = $lineNo; break }
            if ($shape -eq 0 -and -not ($lineNo -eq 1 -and $FirstLineIsInit)) { $kind0LineNo = $lineNo; break }
            # Title: prefer the custom title, else the first user message.
            # 标题：优先自定义标题，否则取第一条用户消息。
            if ($shape -eq 1 -and $o.k -and $o.k[0] -eq 'customTitle' -and $o.v) {
                $custom = [string]$o.v
            } elseif ($shape -eq 0 -and $o.v) {
                if ($o.v.customTitle) { $custom = [string]$o.v.customTitle }
                if (-not $firstMsg -and $o.v.requests -and $o.v.requests.Count -gt 0 -and $o.v.requests[0].message) {
                    $firstMsg = [string]$o.v.requests[0].message.text
                }
            } elseif (-not $firstMsg -and $shape -eq 2 -and $o.k -and $o.k[0] -eq 'requests' -and $o.v -and $o.v.Count -gt 0 -and $o.v[0].message) {
                $firstMsg = [string]$o.v[0].message.text
            }
        }
    } finally {
        if ($sr) { $sr.Dispose() }
    }
    $title = $custom
    if (-not $title) { $title = $firstMsg }
    if ($title) {
        # Strip control characters so a corrupted title cannot inject escape
        # sequences into the terminal.
        # 过滤控制字符，防止损坏的标题向终端注入转义序列。
        $title = $title -replace '[\x00-\x1F\x7F]', ' '
        $title = ($title -replace '\s+', ' ').Trim()
        if ($title.Length -gt 60) { $title = $title.Substring(0, 60) + '...' }
    }
    return [pscustomobject]@{ BadLineNo = $badLineNo; BadOpLineNo = $badOpLineNo; Kind0LineNo = $kind0LineNo; Title = $title }
}

# Enumerate the session files in one storage location, reporting failures
# loudly. Uses .NET GetFiles directly: PowerShell 7's Get-ChildItem can
# swallow a permission error silently - an empty result with no error
# record - which would let an unreadable location masquerade as "0
# sessions". Any enumeration failure here is printed, counted as a scan
# failure, and reflected in the exit code.
# 枚举一个存储位置中的会话文件，失败时响亮地报告。直接使用 .NET 的
# GetFiles：PowerShell 7 的 Get-ChildItem 可能把权限错误静默吞掉——返回
# 空结果且不产生错误记录——让无法读取的位置伪装成“0 个会话”。这里的任何
# 枚举失败都会被打印、计入扫描失败，并反映到退出码。
function Get-SessionFile {
    param([string]$LiteralPath, [string]$Pattern)
    $files = New-Object System.Collections.Generic.List[object]
    try {
        foreach ($p in [System.IO.Directory]::GetFiles($LiteralPath, $Pattern)) {
            $files.Add((New-Object System.IO.FileInfo($p)))
        }
    } catch {
        $script:ScanFailures++
        Write-Host ($M.ScanError -f $LiteralPath, $_.Exception.Message) -ForegroundColor Red
    }
    return ,$files
}

# Turn the file:/// URI in workspace.json into a friendly local path label.
# 把 workspace.json 中的 file:/// URI 解码为易读的本地路径，用作工作区名称。
function Get-WorkspaceLabel {
    param([string]$WorkspaceStorageDir)
    $wj = Join-Path $WorkspaceStorageDir 'workspace.json'
    if (Test-Path -LiteralPath $wj) {
        try {
            $j = ConvertFrom-JsonSafe ([System.IO.File]::ReadAllText($wj))
            $uri = $null
            if ($j -and $j.folder) { $uri = [string]$j.folder }
            elseif ($j -and $j.workspace) { $uri = [string]$j.workspace }
            if ($uri) {
                $p = [System.Uri]::UnescapeDataString($uri)
                $p = $p -replace '^file:///', '' -replace '^file://', ''
                if ($script:OnWindows) { $p = $p -replace '/', '\' }
                return $p
            }
        } catch { }
    }
    return '(' + (Split-Path $WorkspaceStorageDir -Leaf) + ')'
}

# Build the minimal kind:0 initialization record. Synthesized from scratch on
# purpose: copying the first line of another healthy session (what an earlier
# version of this tool did) can leak that session's messages and titles into
# the repaired one, because kind:2 ops append to - not replace - the requests
# array. Field set matches VS Code's schema version 3. inputState.mode (set
# to VS Code's own default, agent) is load-bearing: without it every save of
# the session crashes VS Code's differ (see Test-SaveCrashHeader).
# 构造最小的 kind:0 初始化记录。刻意从零合成：如果照抄另一个健康会话的首行
# （本工具的早期版本就是这么做的），由于 kind:2 操作是对 requests 数组“追加”
# 而非“替换”，会把那个会话的消息和标题泄漏进被修复的会话。字段集与 VS Code
# 数据格式版本 3 一致。inputState.mode（取 VS Code 自己的默认值 agent）不可
# 缺少：缺了它，会话的每次保存都会让 VS Code 的差分器崩溃（见
# Test-SaveCrashHeader）。
function New-InitRecord {
    param([string]$SessionId, [long]$CreationMs)
    return '{"kind":0,"v":{"version":' + $script:KnownSchemaVersion +
        ',"creationDate":' + $CreationMs +
        ',"initialLocation":"panel","responderUsername":"GitHub Copilot","sessionId":"' + $SessionId +
        '","hasPendingEdits":false,"requests":[],"pendingRequests":[],"inputState":{"attachments":[],"mode":{"id":"agent","kind":"agent"}}}}'
}

# The exact header template this tool synthesized up to v1.0.0 (and its
# private ancestor script): schema version 3, no inputState.mode. Only a
# first line matching this template character for character is ever rebuilt
# - regenerating it from the captured creationDate and the file name loses
# nothing. Any other mode-less header is someone else's data and is skipped
# instead of rewritten.
# 本工具直到 v1.0.0（以及其私有前身脚本）合成的头部模板原文：数据格式版本
# 3、无 inputState.mode。只有与该模板逐字符一致的首行才会被重建——用捕获
# 的 creationDate 加文件名重新生成不会丢失任何信息。其他缺 mode 的头部属于
# 别人的数据，一律跳过而不是重写。
$script:LegacySynthHeaderPattern = '^\{"kind":0,"v":\{"version":3,"creationDate":(-?\d+),"initialLocation":"panel","responderUsername":"GitHub Copilot","sessionId":"[^"]*","hasPendingEdits":false,"requests":\[\],"pendingRequests":\[\],"inputState":\{"attachments":\[\]\}\}\}$'

# Atomically swap a validated temporary file over its target: File.Replace
# where the file system supports it, a guarded Move-Item otherwise. Shared by
# the repair and restore paths.
# 把校验过的临时文件原子替换到目标位置：文件系统支持时用 File.Replace，否则
# 回退为受保护的 Move-Item。修复与还原两条路径共用。
function Invoke-AtomicSwap {
    param([string]$TempPath, [string]$TargetPath)
    try {
        [System.IO.File]::Replace($TempPath, $TargetPath, $null)
    } catch {
        # Move-Item into an existing directory would move the file INTO it -
        # never fall back in that case.
        # 若目标是已存在的目录，Move-Item 会把文件移进目录里——绝不回退。
        if (Test-Path -LiteralPath $TargetPath -PathType Container) { throw }
        Move-Item -LiteralPath $TempPath -Destination $TargetPath -Force -ErrorAction Stop
    }
}

function Write-Banner {
    param([string]$Text, [System.ConsoleColor]$Color = 'Cyan')
    Write-Host '============================================================' -ForegroundColor $Color
    Write-Host (' ' + $Text) -ForegroundColor $Color
    Write-Host '============================================================' -ForegroundColor $Color
}

# ============================================================================
#  Banner and VS Code process gate / 横幅与 VS Code 进程门禁
# ============================================================================
$startTime = Get-Date
Write-Host ''
Write-Banner $M.Banner
Write-Host (' ' + ($M.StartTime -f $startTime.ToString('yyyy-MM-dd HH:mm:ss')))
if ($RestoreBackups) {
    Write-Host (' ' + $M.ModeRestore) -ForegroundColor Yellow
} elseif ($DryRun) {
    Write-Host (' ' + $M.ModeDryRun) -ForegroundColor Yellow
} elseif ($NoBackup) {
    Write-Host (' ' + $M.ModeRepairNoBak) -ForegroundColor Yellow
} else {
    Write-Host (' ' + $M.ModeRepair)
}
Write-Host ''

# A running VS Code may write the same session files while we repair or
# restore them, and one side's changes would be lost - so refuse to modify
# anything unless -Force is given. -DryRun never writes and is always allowed.
# VS Code 运行期间可能与修复/还原并发写入同一批会话文件，双方改动会互相覆
# 盖——因此除非指定 -Force，否则拒绝修改。-DryRun 不写文件，始终放行。
if (-not $DryRun) {
    $procs = @(Get-Process -Name 'Code', 'Code - Insiders', 'VSCodium' -ErrorAction SilentlyContinue)
    if ($procs.Count -gt 0) {
        if ($Force) {
            Write-Host ($M.VSCodeForced -f $procs.Count) -ForegroundColor Yellow
            Write-Host ''
        } else {
            Write-Host ($M.VSCodeBlocked -f $procs.Count) -ForegroundColor Red
            Write-Host ''
            exit 1
        }
    }
}

# ============================================================================
#  Locate storage locations / 定位存储位置
# ============================================================================
Write-Host $M.Step1
# Every scan location is one directory that holds *.jsonl session files.
# 每个扫描位置就是一个直接存放 *.jsonl 会话文件的目录。
$locations = New-Object System.Collections.Generic.List[object]

# Expand one VS Code 'User' directory into its session storage locations.
# 把一个 VS Code 'User' 目录展开为其中的会话存储位置。
function Add-UserDirLocations {
    param([string]$UserDir, [string]$VariantLabel)
    $tag = ''
    if ($VariantLabel) { $tag = ($M.VariantTag -f $VariantLabel) }

    # 1) Per-workspace sessions / 每个工作区的会话
    $wsRoot = Join-Path $UserDir 'workspaceStorage'
    if (Test-Path -LiteralPath $wsRoot) {
        $wsErr = $null
        Get-ChildItem -LiteralPath $wsRoot -Directory -Force -ErrorAction SilentlyContinue -ErrorVariable wsErr | ForEach-Object {
            $cs = Join-Path $_.FullName 'chatSessions'
            if (Test-Path -LiteralPath $cs) {
                $label = ($M.LocWorkspace -f (Get-WorkspaceLabel $_.FullName)) + $tag
                $locations.Add([pscustomobject]@{ Label = $label; Path = $cs })
            }
        }
        if ($wsErr) {
            $script:ScanFailures++
            Write-Host ($M.ScanError -f $wsRoot, $wsErr[0].Exception.Message) -ForegroundColor Red
        }
    }

    # 2) Empty-window sessions (chats started with no folder open)
    #    空窗口会话（未打开任何文件夹时进行的对话）
    $empty = Join-Path $UserDir 'globalStorage'
    $empty = Join-Path $empty 'emptyWindowChatSessions'
    if (Test-Path -LiteralPath $empty) {
        $locations.Add([pscustomobject]@{ Label = ($M.LocEmptyWindow + $tag); Path = $empty })
    }

    # 3) Sessions transferred between windows (rarely present)
    #    在窗口之间转移的会话（较少出现）
    $transferred = Join-Path $UserDir 'globalStorage'
    $transferred = Join-Path $transferred 'transferredChatSessions'
    if (Test-Path -LiteralPath $transferred) {
        $locations.Add([pscustomobject]@{ Label = ($M.LocTransferred + $tag); Path = $transferred })
    }
}

if ($Path) {
    # Explicit -Path mode: scan only what the user asked for.
    # 显式 -Path 模式：只扫描用户指定的位置。
    $resolvedAny = $false
    foreach ($p in $Path) {
        $rp = $null
        try { $rp = (Resolve-Path -LiteralPath $p -ErrorAction Stop).ProviderPath } catch { }
        if (-not $rp -or -not (Test-Path -LiteralPath $rp -PathType Container)) {
            # The user explicitly asked for this path; not scanning it means
            # the results are incomplete, so it counts as a scan failure.
            # 用户点名要扫这个路径；扫不到就意味着结果不完整，计为扫描失败。
            $script:ScanFailures++
            Write-Host ($M.PathNotFound -f $p) -ForegroundColor Yellow
            continue
        }
        $resolvedAny = $true
        $looksLikeUserDir = (Test-Path -LiteralPath (Join-Path $rp 'workspaceStorage')) -or
                            (Test-Path -LiteralPath (Join-Path $rp 'globalStorage'))
        if ($looksLikeUserDir) {
            Add-UserDirLocations -UserDir $rp -VariantLabel ''
        } else {
            $locations.Add([pscustomobject]@{ Label = ($M.LocCustom + ': ' + $rp); Path = $rp })
        }
    }
    if (-not $resolvedAny) {
        Write-Host $M.PathNoneResolved -ForegroundColor Red
        exit 1
    }
} else {
    # Auto-detect the user-data directories of known VS Code flavors on this
    # OS (PowerShell 5.1 implies Windows; PowerShell 7 also runs on mac/Linux).
    # 自动探测本系统上已知 VS Code 发行版的用户数据目录（PowerShell 5.1 必为
    # Windows；PowerShell 7 还可能运行在 macOS/Linux 上）。
    $variants = @(
        @{ Dir = 'Code';            Label = 'VS Code' },
        @{ Dir = 'Code - Insiders'; Label = 'VS Code Insiders' },
        @{ Dir = 'VSCodium';        Label = 'VSCodium' }
    )
    $baseDirs = @()
    if ($script:OnWindows) {
        $baseDirs += $env:APPDATA
    } else {
        if ($PSVersionTable.Platform -eq 'Unix' -and (Test-Path '/Library')) {
            $baseDirs += (Join-Path $HOME 'Library/Application Support')
        } else {
            $baseDirs += (Join-Path $HOME '.config')
        }
    }
    $found = @()
    foreach ($base in $baseDirs) {
        foreach ($v in $variants) {
            $userDir = Join-Path (Join-Path $base $v.Dir) 'User'
            if (Test-Path -LiteralPath $userDir) {
                $found += $v.Label
                Add-UserDirLocations -UserDir $userDir -VariantLabel $v.Label
            }
        }
    }
    # VS Code Server data (WSL / SSH remotes) when running on that machine.
    # VS Code Server 的数据目录（WSL / SSH 远程主机上直接运行本脚本时）。
    if (-not $script:OnWindows) {
        foreach ($srv in @('.vscode-server', '.vscode-server-insiders')) {
            $userDir = Join-Path (Join-Path (Join-Path $HOME $srv) 'data') 'User'
            if (Test-Path -LiteralPath $userDir) {
                $found += $srv
                Add-UserDirLocations -UserDir $userDir -VariantLabel $srv
            }
        }
    }
    if ($found.Count -gt 0) {
        Write-Host ($M.DetectedVariants -f ($found -join ', '))
    } else {
        Write-Host $M.NoUserDirs -ForegroundColor Yellow
    }
}

if ($locations.Count -eq 0) {
    Write-Host $M.NoLocations
    Write-Host ''
    # A location list that is empty because enumeration FAILED is not a
    # success - honor the exit-code contract even on this early exit.
    # 因枚举失败而为空的位置列表不算成功——这个提前出口同样要遵守退出码
    # 约定。
    if ($script:ScanFailures -gt 0) { exit 1 }
    exit 0
}
Write-Host ($M.LocationsFound -f $locations.Count)
Write-Host ''

# ============================================================================
#  Restore mode / 还原模式
# ============================================================================
if ($RestoreBackups) {
    Write-Host $M.RestoreScan
    $restored = 0
    $restoreFailed = 0
    foreach ($loc in $locations) {
        $baks = Get-SessionFile -LiteralPath $loc.Path -Pattern '*.jsonl.bak'
        foreach ($b in $baks) {
            # 'session.jsonl.bak' -> 'session.jsonl'
            $target = $b.FullName.Substring(0, $b.FullName.Length - 4)
            if ($DryRun) {
                Write-Host ($M.WouldRestoreItem -f $target) -ForegroundColor Yellow
                $restored++
                continue
            }
            $tmpPath = $target + '.repair-tmp'
            try {
                if (Test-Path -LiteralPath $target -PathType Container) {
                    throw (New-Object System.IO.IOException('restore target is a directory'))
                }
                # Snapshot the current file before overwriting it: the session
                # may have gained new messages since the backup was taken, and
                # a restore must never silently destroy them.
                # 覆盖之前先给当前文件拍快照：备份产生之后会话可能又有了新消
                # 息，还原绝不能悄悄毁掉它们。
                $snapTag = ''
                if (Test-Path -LiteralPath $target) {
                    $stamp = (Get-Date).ToString('yyyyMMdd-HHmmss')
                    $snap = $target + '.pre-restore-' + $stamp + '.bak'
                    $n = 0
                    while (Test-Path -LiteralPath $snap) {
                        $n++
                        $snap = $target + '.pre-restore-' + $stamp + '-' + $n + '.bak'
                    }
                    Copy-Item -LiteralPath $target -Destination $snap -ErrorAction Stop
                    $snapTag = ($M.RestoreSnapTag -f (Split-Path $snap -Leaf))
                }
                # Same transactional pattern as the repair path: materialize
                # next to the target, then swap in atomically.
                # 与修复路径相同的事务模式：先在目标旁生成，再原子替换。
                Copy-Item -LiteralPath $b.FullName -Destination $tmpPath -Force -ErrorAction Stop
                if (Test-Path -LiteralPath $target) {
                    Invoke-AtomicSwap -TempPath $tmpPath -TargetPath $target
                } else {
                    Move-Item -LiteralPath $tmpPath -Destination $target -Force -ErrorAction Stop
                }
                Write-Host (($M.RestoreItem -f $target) + $snapTag) -ForegroundColor Green
                $restored++
            } catch {
                Remove-Item -LiteralPath $tmpPath -Force -ErrorAction SilentlyContinue
                Write-Host ($M.RestoreFailed -f $target, $_.Exception.Message) -ForegroundColor Red
                $restoreFailed++
            }
        }
    }
    if (($restored + $restoreFailed) -eq 0) {
        Write-Host $M.RestoreNone
    } elseif ($DryRun) {
        Write-Host ($M.RestoreSummaryDry -f $restored)
    } else {
        Write-Host ($M.RestoreSummary -f $restored, $restoreFailed)
        # Only promise reopened sessions when something was actually restored.
        # 只有真的还原了内容，才承诺“会话即可打开”。
        if ($restored -gt 0) {
            Write-Host ''
            Write-Host $M.ReloadHint -ForegroundColor Cyan
        }
    }
    Write-Host ''
    Write-Host ($M.Elapsed -f ((Get-Date) - $startTime).TotalSeconds)
    if ($restoreFailed -gt 0 -or $script:ScanFailures -gt 0) { exit 1 } else { exit 0 }
}

# ============================================================================
#  Pass 1: classify every session file / 第一遍：给所有会话文件分类
# ============================================================================
Write-Host $M.Step2
$grandTotal = 0
$grandBroken = 0
for ($i = 0; $i -lt $locations.Count; $i++) {
    $loc = $locations[$i]
    # An unreadable location must fail loudly - reporting "0 sessions" would
    # give the user a false sense of safety (see Get-SessionFile).
    # 无法读取的位置必须显式报错——报“0 个会话”会带来虚假的安全感（见
    # Get-SessionFile）。
    $files = Get-SessionFile -LiteralPath $loc.Path -Pattern '*.jsonl'
    $healthyCount = 0
    $broken = New-Object System.Collections.Generic.List[object]
    $locVer = 0
    foreach ($f in $files) {
        # StreamReader transparently skips a BOM, so probe for it separately:
        # a file with a BOM is broken for VS Code even if line 1 looks fine.
        # StreamReader 会自动跳过 BOM，因此需单独探测：即使首行看起来正常，
        # 带 BOM 的文件对 VS Code 来说仍是损坏的。
        $firstLine = Read-FirstLine $f.FullName
        $initObj = Get-InitRecord $firstLine
        $hasBom = Test-Utf8Bom $f.FullName
        # Note the schema version of the first parseable line-1 header in
        # this location (BOM-carrying files included); an unknown version
        # blocks repairs here (see Pass 2).
        # 记录本位置第一个可解析首行头部的数据格式版本（带 BOM 的文件也计
        # 入）；未知版本会阻止此位置的修复（见第二遍）。
        if ($initObj -and $locVer -eq 0 -and $null -ne $initObj.v.version) {
            try { $locVer = [int]$initObj.v.version } catch { }
        }
        # A header without inputState.mode opens but can never be saved
        # (see Test-SaveCrashHeader). When it is this tool's own former
        # template, capture its creationDate for the rebuild; any other
        # mode-less header is skipped in Pass 2.
        # 缺 inputState.mode 的头部能打开但永远无法保存（见
        # Test-SaveCrashHeader）。若它正是本工具旧版的模板，捕获其
        # creationDate 供重建使用；其他缺 mode 的头部在第二遍中跳过。
        $saveCrash = $false
        $headerMs = $null
        if ($initObj -and (Test-SaveCrashHeader $initObj)) {
            $saveCrash = $true
            if ($firstLine -cmatch $script:LegacySynthHeaderPattern) {
                try { $headerMs = [long]$Matches[1] } catch { }
            }
        }
        if ($initObj -and -not $hasBom -and -not $saveCrash) {
            $healthyCount++
        } else {
            $broken.Add([pscustomobject]@{ File = $f; HasBom = $hasBom; FirstIsInit = [bool]$initObj; SaveCrash = $saveCrash; HeaderMs = $headerMs })
        }
    }
    $loc | Add-Member -NotePropertyName HealthyCount -NotePropertyValue $healthyCount
    $loc | Add-Member -NotePropertyName Broken -NotePropertyValue $broken
    $loc | Add-Member -NotePropertyName SchemaVersion -NotePropertyValue $locVer
    $grandTotal += $files.Count
    $grandBroken += $broken.Count

    Write-Host ($M.ScanLoc -f ($i + 1), $locations.Count, $loc.Label)
    Write-Host ($M.ScanLocPath -f $loc.Path) -ForegroundColor DarkGray
    $countColor = 'Gray'
    if ($broken.Count -gt 0) { $countColor = 'Yellow' }
    Write-Host ($M.ScanLocCount -f $files.Count, $healthyCount, $broken.Count) -ForegroundColor $countColor
}
Write-Host ($M.TotalScanned -f $grandTotal, $grandBroken)
Write-Host ''

# ============================================================================
#  Pass 2: repair / 第二遍：修复
# ============================================================================
if ($DryRun) { Write-Host $M.Step3Dry } else { Write-Host $M.Step3 }
$totHealthy = 0
$totFixed = 0
$totSkipped = 0
$totFailed = 0
$perLoc = New-Object System.Collections.Generic.List[object]

foreach ($loc in $locations) {
    $totHealthy += $loc.HealthyCount
    $fixed = 0
    $skipped = 0
    $failed = 0

    if ($loc.Broken.Count -gt 0) {
        Write-Host ($M.RepairLocHeader -f $loc.Label)
    }

    # This tool only knows how to synthesize a schema version 3 header. If
    # the healthy sessions right next to the broken ones use a different
    # version, VS Code has moved on - report it and touch nothing here.
    # 本工具只会合成版本 3 的头部。如果损坏文件旁边的健康会话用的是其他版
    # 本，说明 VS Code 已经升级了格式——报告并且不动这个位置的任何文件。
    if ($loc.Broken.Count -gt 0 -and $loc.SchemaVersion -gt 0 -and $loc.SchemaVersion -ne $script:KnownSchemaVersion) {
        Write-Host ($M.SkippedVersion -f $loc.Broken.Count, $loc.SchemaVersion, $script:KnownSchemaVersion) -ForegroundColor Yellow
        $skipped = $loc.Broken.Count
        $totSkipped += $skipped
        $perLoc.Add([pscustomobject]@{
            Label = $loc.Label
            Total = $loc.HealthyCount + $loc.Broken.Count
            Healthy = $loc.HealthyCount
            Fixed = 0
            Skipped = $skipped
            Failed = 0
        })
        continue
    }

    foreach ($b in $loc.Broken) {
        $f = $b.File
        $id = $f.BaseName
        $tmpPath = $f.FullName + '.repair-tmp'
        try {
            # Streaming validation: no repair is attempted on a file whose
            # lines VS Code could not parse anyway, or whose kind:0 sits
            # anywhere but the line-1 header.
            # 流式校验：行内容 VS Code 反正解析不了、或 kind:0 不在首行头部
            # 位置的文件，一律不动手。
            $scan = Get-SessionScan -LiteralPath $f.FullName -FirstLineIsInit $b.FirstIsInit
            if ($scan.BadLineNo -gt 0) {
                $skipped++
                Write-Host ($M.SkippedBadLine -f $id, $scan.BadLineNo) -ForegroundColor Yellow
                continue
            }
            if ($scan.BadOpLineNo -gt 0) {
                $skipped++
                Write-Host ($M.SkippedBadOp -f $id, $scan.BadOpLineNo) -ForegroundColor Yellow
                continue
            }
            if ($scan.Kind0LineNo -gt 0) {
                $skipped++
                Write-Host ($M.SkippedItem -f $id, $scan.Kind0LineNo) -ForegroundColor Yellow
                continue
            }

            # Decide the repair. Three cases: a header this tool once
            # synthesized without inputState.mode (rebuild it, dropping the
            # old first line), a valid header whose only problem is the BOM,
            # or a missing header (synthesize it).
            # 决定修复内容。三种情况：本工具旧版合成的缺 inputState.mode 头
            # 部（重建并丢弃旧首行）、头部合法而问题只在 BOM、或头部缺失
            # （合成补上）。
            $newLine = $null
            $dropLine1 = $false
            if ($b.FirstIsInit -and $b.SaveCrash) {
                # No captured creationDate means the mode-less header is not
                # this tool's template - never rewrite a header this tool
                # did not create.
                # 没有捕获到 creationDate，说明这个缺 mode 的头部不是本工具
                # 的模板——绝不重写非本工具生成的头部。
                if ($null -eq $b.HeaderMs) {
                    $skipped++
                    Write-Host ($M.SkippedForeignHdr -f $id) -ForegroundColor Yellow
                    continue
                }
                $reason = $M.ReasonSaveCrash
                $newLine = New-InitRecord -SessionId $id -CreationMs $b.HeaderMs
                $dropLine1 = $true
            } elseif ($b.FirstIsInit) {
                $reason = $M.ReasonBom
            } else {
                if ($b.HasBom) { $reason = $M.ReasonBoth } else { $reason = $M.ReasonNoInit }
                # Reuse the file's creation time as the session creation date.
                # 用文件的创建时间充当会话创建时间。
                $ctUtc = [System.IO.File]::GetCreationTimeUtc($f.FullName)
                $ms = (New-Object System.DateTimeOffset($ctUtc, [TimeSpan]::Zero)).ToUnixTimeMilliseconds()
                $newLine = New-InitRecord -SessionId $id -CreationMs $ms
            }

            if ($newLine) {
                # Validate the synthesized record before doing anything.
                # 在做任何动作之前先校验合成记录本身。
                $chk = Get-InitRecord $newLine
                if (-not $chk -or $chk.v.sessionId -ne $id) {
                    $failed++
                    Write-Host ($M.FailedValidate -f $id) -ForegroundColor Red
                    continue
                }
            }

            $title = $scan.Title
            if (-not $title) { $title = $M.Untitled }

            if ($DryRun) {
                $fixed++
                Write-Host ($M.WouldFixItem -f $id, $title, $reason) -ForegroundColor Yellow
                continue
            }

            # Back up before writing. An existing .bak is kept as-is (it
            # holds the earliest, most original state of the file) - but it
            # must actually BE a file: a directory or other non-file at that
            # path would silently void the backup promise. A new backup is
            # created so that it is either complete or absent: the name is
            # claimed with CreateNew, and a half-written file is deleted when
            # the copy fails, so a failed copy does not leave a truncated
            # backup behind for a later run to trust.
            # 写入前先备份。已存在的 .bak 保持不动（它保存的是文件最早、最原
            # 始的状态）——但它必须真的是文件：该路径上若是目录等非文件，备
            # 份承诺会被悄悄架空。新备份的创建保证“要么完整、要么不存在”：
            # 先用 CreateNew 占用名称，复制失败时删除写了一半的文件，复制失
            # 败不会留下让后续运行误信的残缺备份。
            $bakPath = $f.FullName + '.bak'
            if (-not $NoBackup) {
                try {
                    if (Test-Path -LiteralPath $bakPath) {
                        if (-not (Test-Path -LiteralPath $bakPath -PathType Leaf)) {
                            throw (New-Object System.IO.IOException('backup path exists but is not a file'))
                        }
                    } else {
                        $bakOut = [System.IO.File]::Open($bakPath, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
                        $bakDone = $false
                        try {
                            $bakIn = [System.IO.File]::OpenRead($f.FullName)
                            try {
                                $bakIn.CopyTo($bakOut)
                                $bakDone = $true
                            } finally {
                                $bakIn.Dispose()
                            }
                        } finally {
                            $bakOut.Dispose()
                            if (-not $bakDone) {
                                Remove-Item -LiteralPath $bakPath -Force -ErrorAction SilentlyContinue
                            }
                        }
                    }
                } catch {
                    $failed++
                    Write-Host ($M.FailedBackup -f $id, $_.Exception.Message) -ForegroundColor Red
                    continue
                }
            }

            # Transactional write: build the repaired copy next to the target
            # (synthesized header, then the original bytes - a raw stream
            # copy that skips any BOM and, for a rebuilt header, the original
            # first line - so the existing content is preserved exactly),
            # validate it, then swap it in atomically.
            # 事务式写入：在目标文件旁生成修复副本（先写合成头部，再原样复制
            # 原文件字节——纯字节流复制，跳过 BOM，重建头部时也越过原首行，
            # 已有内容分毫不差），校验通过后原子替换。
            $out = [System.IO.File]::Create($tmpPath)
            try {
                if ($newLine) {
                    $bytes = $script:Utf8NoBom.GetBytes($newLine + "`n")
                    $out.Write($bytes, 0, $bytes.Length)
                }
                $in = [System.IO.File]::OpenRead($f.FullName)
                try {
                    if ($b.HasBom) { $null = $in.Seek(3, [System.IO.SeekOrigin]::Begin) }
                    if ($dropLine1) {
                        # The rebuilt header replaces the original first
                        # line: advance past it before copying the rest.
                        # 重建的头部取代原首行：先越过原首行再复制其余内容。
                        $bt = $in.ReadByte()
                        while ($bt -ne -1 -and $bt -ne 10) { $bt = $in.ReadByte() }
                    }
                    $in.CopyTo($out)
                } finally {
                    $in.Dispose()
                }
            } finally {
                $out.Dispose()
            }
            $tmpOk = -not (Test-Utf8Bom $tmpPath)
            if ($tmpOk) {
                $vfy = Get-InitRecord (Read-FirstLine $tmpPath)
                $tmpOk = ($null -ne $vfy)
                if ($tmpOk -and $newLine) { $tmpOk = ($vfy.v.sessionId -eq $id) }
            }
            if (-not $tmpOk) {
                Remove-Item -LiteralPath $tmpPath -Force -ErrorAction SilentlyContinue
                $failed++
                Write-Host ($M.FailedTempCheck -f $id) -ForegroundColor Red
                continue
            }
            Invoke-AtomicSwap -TempPath $tmpPath -TargetPath $f.FullName

            $fixed++
            $bakTag = ''
            if (-not $NoBackup) { $bakTag = ($M.BackupTag -f (Split-Path $bakPath -Leaf)) }
            Write-Host (($M.FixedItem -f $id, $title, $reason) + $bakTag) -ForegroundColor Green
        } catch {
            Remove-Item -LiteralPath $tmpPath -Force -ErrorAction SilentlyContinue
            $failed++
            Write-Host ($M.FailedException -f $id, $_.Exception.Message) -ForegroundColor Red
        }
    }

    $totFixed += $fixed
    $totSkipped += $skipped
    $totFailed += $failed
    $perLoc.Add([pscustomobject]@{
        Label = $loc.Label
        Total = $loc.HealthyCount + $loc.Broken.Count
        Healthy = $loc.HealthyCount
        Fixed = $fixed
        Skipped = $skipped
        Failed = $failed
    })
}
if ($grandBroken -eq 0) { Write-Host $M.NothingToRepair -ForegroundColor Green }
Write-Host ''

# ============================================================================
#  Summary / 汇总
# ============================================================================
Write-Banner $M.SummaryHeader
foreach ($s in $perLoc) {
    Write-Host ($M.SumPerLoc -f $s.Total, $s.Healthy, $s.Fixed, $s.Skipped, $s.Failed, $s.Label)
}
Write-Host ''
$sumColor = 'Green'
if ($totFailed -gt 0 -or $script:ScanFailures -gt 0) { $sumColor = 'Red' } elseif ($totSkipped -gt 0 -or ($DryRun -and $totFixed -gt 0)) { $sumColor = 'Yellow' }
if ($DryRun) {
    Write-Host ($M.SumTotalsDry -f $grandTotal, $totHealthy, $totFixed, $totSkipped, $totFailed) -ForegroundColor $sumColor
} else {
    Write-Host ($M.SumTotals -f $grandTotal, $totHealthy, $totFixed, $totSkipped, $totFailed) -ForegroundColor $sumColor
}
Write-Host ''
if ($DryRun) {
    if ($totFixed -gt 0) { Write-Host $M.DryRunHint -ForegroundColor Cyan }
    elseif ($totSkipped -eq 0 -and $totFailed -eq 0 -and $script:ScanFailures -eq 0) { Write-Host $M.AllGoodHint -ForegroundColor Green }
} elseif ($totFixed -gt 0) {
    if (-not $NoBackup) { Write-Host $M.BackupNote }
    Write-Host $M.ReloadHint -ForegroundColor Cyan
} elseif ($totFailed -eq 0 -and $totSkipped -eq 0 -and $script:ScanFailures -eq 0) {
    Write-Host $M.AllGoodHint -ForegroundColor Green
}
if ($totSkipped -gt 0) { Write-Host $M.SkippedHint -ForegroundColor Yellow }
if ($totFailed -gt 0) { Write-Host $M.FailHint -ForegroundColor Red }
if ($script:ScanFailures -gt 0) { Write-Host $M.ScanFailHint -ForegroundColor Red }
Write-Host ''
Write-Host ($M.Elapsed -f ((Get-Date) - $startTime).TotalSeconds)
Write-Host ''

# Exit code contract: 1 = something failed; 2 = nothing failed but some files
# were skipped and need a human; 0 = all clean. Automation can tell "all
# healthy" apart from "nothing repairable".
# 退出码约定：1 = 有失败；2 = 无失败但有文件被跳过、需要人工；0 = 全部正常。
# 自动化调用方可以区分“全都健康”与“全都修不了”。
if ($totFailed -gt 0 -or $script:ScanFailures -gt 0) { exit 1 }
if ($totSkipped -gt 0) { exit 2 }
exit 0
