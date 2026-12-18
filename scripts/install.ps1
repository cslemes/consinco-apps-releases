<#
.SYNOPSIS
  Instala o Console TI no Windows (usuario atual, sem administrador).
.DESCRIPTION
  Os binarios ficam no repositorio publico de releases: nao precisa de token.
  (Opcional: GITHUB_TOKEN/GH_TOKEN/UPDATE_GITHUB_TOKEN evita limite da API; so em memoria.)
  Compativel com Windows PowerShell 5.1 e PowerShell 7.
.EXAMPLE
  $env:GITHUB_TOKEN = '...'; .\install.ps1
  .\install.ps1 -Version v1.0.8 -NoDesktop
  .\install.ps1 -Uninstall
#>
[CmdletBinding()]
param(
  [string]$Repo = $(if ($env:CONSOLE_TI_REPO) { $env:CONSOLE_TI_REPO } else { 'cslemes/consinco-apps-releases' }),
  [string]$Dir = (Join-Path $env:LOCALAPPDATA 'Programs\ConsoleTI'),
  [string]$Version = $env:CONSOLE_TI_VERSION,
  [switch]$Desktop,   # aceito por compatibilidade: o atalho ja e o padrao
  [switch]$NoDesktop,
  [switch]$Uninstall
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$menu = Join-Path ([Environment]::GetFolderPath('Programs')) 'Console TI.lnk'
$desk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Console TI.lnk'

if ($Uninstall) {
  Remove-Item -Recurse -Force $Dir -ErrorAction SilentlyContinue
  Remove-Item -Force $menu, $desk -ErrorAction SilentlyContinue
  Write-Host 'Console TI removido.'
  return
}

$token = @($env:UPDATE_GITHUB_TOKEN, $env:GITHUB_TOKEN, $env:GH_TOKEN) | Where-Object { $_ } | Select-Object -First 1

$api = "https://api.github.com/repos/$Repo"
$hdr = @{ Accept = 'application/vnd.github+json'; 'User-Agent' = 'console-ti-installer' }
if ($token) { $hdr.Authorization = "Bearer $token" }

$url = if ($Version) { "$api/releases/tags/$Version" } else { "$api/releases/latest" }
try { $rel = Invoke-RestMethod -Uri $url -Headers $hdr }
catch { throw 'Nao consegui ler a release (token sem acesso ou versao inexistente).' }

function Find-Asset([string[]]$names) {
  foreach ($n in $names) { $a = $rel.assets | Where-Object { $_.name -eq $n } | Select-Object -First 1; if ($a) { return $a } }
  return $null
}

# Sem token (repositorio publico): link direto do asset, que segue o redirecionamento sozinho.
# Com token (repositorio privado): endpoint da API, seguindo o redirecionamento SEM o token.
# Nao usar Invoke-WebRequest -MaximumRedirection 0: no PowerShell 5.1 o erro vem sem a resposta.
function Get-Asset($asset, [string]$dest) {
  if (-not $token) {
    Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $dest -UseBasicParsing
    return
  }
  $req = [Net.HttpWebRequest]::Create("$api/releases/assets/$($asset.id)")
  $req.AllowAutoRedirect = $false
  $req.Accept = 'application/octet-stream'
  $req.UserAgent = 'console-ti-installer'
  $req.Headers.Add('Authorization', "Bearer $token")
  # .NET Framework devolve o 302 como resposta; .NET (PowerShell 7) lanca excecao com a resposta.
  try { $resp = $req.GetResponse() }
  catch {
    $resp = $_.Exception.InnerException.Response
    if (-not $resp) { throw }
  }
  try {
    $loc = $resp.Headers['Location']
    if (-not $loc) { throw "Falha ao baixar $($asset.name): HTTP $([int]$resp.StatusCode)." }
  } finally { $resp.Close() }
  Invoke-WebRequest -Uri $loc -OutFile $dest -UseBasicParsing
}

function Test-Sha([string]$file, $shaAsset, [string]$label) {
  if (-not $shaAsset) { Write-Warning "Release sem .sha256 para $label; integridade nao verificada."; return }
  $tmp = New-TemporaryFile
  try {
    Get-Asset $shaAsset $tmp.FullName
    $esperado = ((Get-Content $tmp.FullName -Raw).Trim() -split '\s+')[0].ToLower()
  } finally { Remove-Item $tmp -Force -ErrorAction SilentlyContinue }
  $obtido = (Get-FileHash -Algorithm SHA256 $file).Hash.ToLower()
  if ($esperado -ne $obtido) { throw "SHA-256 de $label nao confere; abortando." }
}

# Nome novo primeiro; releases de transicao/antigas so tem funcionarios.exe (o conteudo e o mesmo).
$exe = Find-Asset @('console-ti.exe', 'funcionarios.exe')
if (-not $exe) { throw "A release $($rel.tag_name) nao tem executavel Windows." }
$exeSha = Find-Asset @("$($exe.name).sha256")
$dll = Find-Asset @('consinco_vnc.dll')
$dllSha = Find-Asset @('consinco_vnc.dll.sha256')

$work = Join-Path ([IO.Path]::GetTempPath()) ("console-ti-" + [guid]::NewGuid())
New-Item -ItemType Directory -Path $work | Out-Null
try {
  Write-Host "Baixando Console TI $($rel.tag_name)..."
  $newExe = Join-Path $work 'console-ti.exe'
  Get-Asset $exe $newExe
  Test-Sha $newExe $exeSha $exe.name
  $newDll = $null
  if ($dll) {
    $newDll = Join-Path $work 'consinco_vnc.dll'
    Get-Asset $dll $newDll
    if (-not $dllSha) { throw 'A DLL do VNC exige .sha256 na release.' }
    Test-Sha $newDll $dllSha 'consinco_vnc.dll'
  }

  New-Item -ItemType Directory -Force -Path $Dir | Out-Null
  $dest = Join-Path $Dir 'console-ti.exe'
  # exe em uso nao pode ser sobrescrito, mas pode ser renomeado (igual ao atualizador do app)
  if (Test-Path $dest) { Move-Item -Force $dest "$dest.old" }
  Copy-Item -Force $newExe $dest
  if ($newDll) {
    $d = Join-Path $Dir 'consinco_vnc.dll'
    if (Test-Path $d) { Move-Item -Force $d "$d.old" }
    Copy-Item -Force $newDll $d
  }
  Remove-Item -Force "$dest.old", (Join-Path $Dir 'consinco_vnc.dll.old') -ErrorAction SilentlyContinue
} finally { Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue }

function New-Shortcut([string]$path) {
  $sh = New-Object -ComObject WScript.Shell
  $s = $sh.CreateShortcut($path)
  $s.TargetPath = $dest
  $s.WorkingDirectory = $Dir
  $s.Description = 'Console TI - acessos, PDVs e TCloud do Consinco'
  $s.IconLocation = "$dest,0"
  $s.Save()
}
New-Shortcut $menu
if (-not $NoDesktop) { New-Shortcut $desk }

Write-Host "Console TI $($rel.tag_name) instalado em $Dir (atalho no Menu Iniciar)."
Write-Host 'O .env do Monitor (MONITOR_API_*) nao e instalado: coloque-o ao lado do exe, so nesta maquina.'
