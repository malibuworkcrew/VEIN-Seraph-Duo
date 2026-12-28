param([string]$TaskName,[Parameter(ValueFromRemainingArguments=$true)][string[]]$ExtraArgs)
$ErrorActionPreference = "Stop"
$choices = @()
foreach($name in @("py.exe","python.exe","python3.exe")){
    $installed = Get-Command $name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if($installed -and $installed.Source -notlike '*\Microsoft\WindowsApps\python*.exe'){$choices += $installed.Source}
}
foreach($base in @("$env:LOCALAPPDATA\Programs\Python", "$env:ProgramFiles")){
    $choices += @(Get-ChildItem -Path "$base\Python3*\python.exe" -File -ErrorAction SilentlyContinue | Sort-Object FullName -Descending | ForEach-Object {$_.FullName})
}
if($env:GAME_MOD_PYTHON){ $choices = @($env:GAME_MOD_PYTHON) + $choices }
function Start-ModTool([string]$program){
    $opt=@()
    if([IO.Path]::GetFileName($program) -eq 'py.exe'){ $opt=@('-3') }
    & $program @opt -I -B -c "import sys; sys.exit(int(sys.version_info < (3,10)))"
    if($LASTEXITCODE -ne 0){return}
    & $program @opt -I -B "$PSScriptRoot\manage.py" $TaskName @ExtraArgs
    exit $LASTEXITCODE
}
foreach($program in $choices){if($program -and (Test-Path -LiteralPath $program -PathType Leaf)){Start-ModTool $program}}
Write-Host "This tool needs Python 3.10 or newer. Get it from https://www.python.org/downloads/windows/ or use WinGet."
if(Get-Command winget.exe -ErrorAction SilentlyContinue){
    $answer=Read-Host 'Install Python 3.12 for this user with WinGet? [y/N]'
    if($answer -eq 'y'){
        & winget.exe install --exact --id Python.Python.3.12 --scope user --source winget
        if($LASTEXITCODE -eq 0 -and (Test-Path "$env:LOCALAPPDATA\Programs\Python\Python312\python.exe")){
            Start-ModTool "$env:LOCALAPPDATA\Programs\Python\Python312\python.exe"
        }
    }
}
Write-Host 'After installing Python, run this command again.'
exit 1

