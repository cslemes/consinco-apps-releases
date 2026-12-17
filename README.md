# Console TI — releases

Binários do Console TI (acessos, PDVs e TCloud do Consinco). Este repositório só distribui os executáveis; o código-fonte é privado.

## Instalar

**Windows** (PowerShell):

```powershell
irm https://raw.githubusercontent.com/cslemes/consinco-apps-releases/main/scripts/install.ps1 | iex
```

Instala em `%LOCALAPPDATA%\Programs\ConsoleTI` com atalho no Menu Iniciar. Para desinstalar ou escolher a versão, baixe o script e rode `.\install.ps1 -Uninstall` ou `.\install.ps1 -Version v1.0.7 -Desktop`.

**Linux**:

```sh
curl -fsSL https://raw.githubusercontent.com/cslemes/consinco-apps-releases/main/scripts/install.sh | sh
```

Instala em `~/.local` (atalho no menu de apps e comando `console-ti`). Desinstalar: `sh install.sh --uninstall`.

Os scripts conferem o SHA-256 de cada arquivo baixado. O `.env` (credenciais do Monitor) nunca é instalado: fica só na máquina do operador.

## Atualizar

O botão **Atualizar** do aplicativo consulta a última release deste repositório.
