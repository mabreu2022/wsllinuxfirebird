# WSL2 + Ubuntu 26.04.1 LTS Desktop + Firebird 5.0 (64-bit) + Lazarus 5.0RC1

Instalador automatizado e portátil para provisionar em poucos cliques um ambiente completo de desenvolvimento e banco de dados **Linux Desktop no Windows (WSL2)**, já otimizado e sem conflitos gráficos entre **Remote Desktop (XRDP)** e **WSLg**.

---

## O que este instalador entrega pronto

- **WSL2 + WSLg moderno:** Habilita automaticamente os recursos do Windows (`Microsoft-Windows-Subsystem-Linux` e `VirtualMachinePlatform`), instala o pacote oficial mais recente do WSL + WSLg e dimensiona o `.wslconfig` proporcionalmente à RAM e CPU do computador.
- **Escolha inteligente de disco:** Detecta automaticamente se há um disco secundário com espaço livre (ex.: `D:\WSL`) para poupar o disco `C:` tanto na máquina virtual (`ext4.vhdx`) quanto no arquivo `swap.vhdx`.
- **Ubuntu 26.04.1 LTS (*Resolute Raccoon*) Desktop:**
  - Ambiente gráfico **XFCE 4.20** leve e rápido com tema escuro moderno (`Arc-Dark` + ícones `Papirus-Dark`), idioma **Português (Brasil)**, teclado **ABNT2 (`br`)** e **Google Chrome Stable**.
  - **Remote Desktop (XRDP em `localhost:3390`)** com sessão X11 isolada do socket Wayland do WSLg (elimina o erro `wlr-layer-shell` e tela preta) e barramento `dbus-run-session` para encerramento limpo e instantâneo no *Log Out*.
  - **WSLg nativo ativo em paralelo:** permite abrir aplicativos gráficos Linux avulsos direto na barra de tarefas do Windows.
- **Firebird 5.0 (64-bit SuperServer):**
  - Servidor oficial `5.0.x` ativo em `localhost:3050` (`SYSDBA` / `masterkey`), acessível tanto de dentro do Linux quanto diretamente por ferramentas Windows (`127.0.0.1:3050` — IBExpert, DBeaver, FlameRobin, EXEs Windows).
  - Biblioteca `libfbclient.so` (64-bit) registrada no `ldconfig` (compatível com **IBX**, **SQLdb** e **Zeos**) e diretório `/var/firebird/dados` pré-configurado.
- **Lazarus 5.0RC1 + Free Pascal 3.2.2 (Opcional no menu):**
  - Instala `fpc-laz`, `fpc-src`, `lazarus-project`, `build-essential`, `gdb` e `libssl-dev` (para o **Gerenciador de Pacotes Online / OPM** funcionar de imediato com OpenSSL 3).
  - Inclui o wrapper `/usr/local/bin/lazarus-wslg` para manter janelas WSLg ativas mesmo após recompilar o IDE com novos componentes (como o **IBX**).

---

## Pré-requisitos

- **Windows 10 22H2 atualizado** (`Build 19045.2311` ou superior) ou **Windows 11** (64-bit).
- **Virtualização de hardware (Intel VT-x / AMD-V)** habilitada na BIOS/UEFI.
- Conexão com a internet (o instalador baixa automaticamente as imagens oficiais da Microsoft, Canonical, FirebirdSQL e SourceForge).

---

## Como instalar em qualquer computador

1. Clone ou baixe este repositório em qualquer pasta:
   ```powershell
   git clone https://github.com/mabreu2022/wsllinuxfirebird.git
   cd wsllinuxfirebird
   ```
2. Dê um **duplo clique** em **`INSTALAR-TUDO.bat`** (ou execute `.\Instalar-Ambiente-Completo.ps1` no PowerShell).
3. Na tela interativa:
   - Confirme o disco/pasta onde deseja guardar o WSL2 (ex.: `D:\WSL` ou `C:\WSL`).
   - Escolha o perfil desejado:
     - **`[1]` Completo:** Ubuntu 26.04.1 Desktop + Firebird 5.0 (64-bit) + Lazarus 5.0RC1 *(Padrão)*
     - **`[2]` Banco de Dados:** Ubuntu 26.04.1 Desktop + Firebird 5.0 (64-bit)
     - **`[3]` Apenas Sistema:** Ubuntu 26.04.1 Desktop (XFCE4 + XRDP + WSLg)
4. **Se o PC ainda não tiver o WSL2 ativado:** o script solicitará permissão de Administrador (UAC), ativará o WSL2 e pedirá **1 reinicialização do Windows**. Assim que o Windows reiniciar, a **Etapa 2 continuará automaticamente**!
5. Escolha seu **nome de usuário e senha do Linux** quando solicitado. Ao final, os atalhos serão criados na Área de Trabalho do Windows e o Ubuntu Desktop abrirá automaticamente.

---

## Como usar no dia a dia

- **Abrir o Ubuntu Desktop completo (Janela ou Tela Cheia):**
  - Use o atalho **`Ubuntu 26.04 Desktop`** na Área de Trabalho do Windows (ou `Abrir-Ubuntu-Desktop.bat`).
  - Na tela do XRDP (`Session: Xorg`), informe o usuário e a senha criados na instalação.
  - Use `Ctrl + Alt + Break` para alternar entre Tela Cheia e Janela (a resolução do Linux se adapta dinamicamente).
  - Para encerrar completamente a sessão gráfica, clique em **Menu → Sair → Encerrar Sessão** dentro do Ubuntu.
- **Abrir apenas o Lazarus 5.0RC1 direto no Windows (WSLg):**
  - Use o atalho **`Lazarus 5.0RC1 (Ubuntu)`** na Área de Trabalho do Windows.
- **Desligar o WSL2 para liberar memória RAM no Windows:**
  ```powershell
  wsl --shutdown
  ```

---

## Documentação do Firebird 5.0 no WSL2

Consulte o guia completo em **[`DOCUMENTACAO-FIREBIRD-WSL2.md`](./DOCUMENTACAO-FIREBIRD-WSL2.md)** para:
- Configuração passo a passo no **Lazarus (`IBX` / `TIBDatabase` e `SQLdb` / `TIBConnection`)**;
- Conexão a partir de clientes no **Windows (`127.0.0.1:3050` — IBExpert, DBeaver, FlameRobin)**;
- Criação de bancos `.fdb` em `/var/firebird/dados`, cadastro de aliases em `/opt/firebird/databases.conf` e rotinas de backup/restore (`gbak`).

---

## Estrutura de Arquivos do Repositório

| Arquivo | Função |
| :--- | :--- |
| `INSTALAR-TUDO.bat` | Ponto de entrada principal (1 clique) para qualquer computador Windows 10/11 |
| `Instalar-Ambiente-Completo.ps1` | Orquestrador interativo com detecção de discos, perfis e retomada pós-reboot (`RunOnce`) |
| `1-Ativar-WSL2-Admin.ps1` | Etapa 1 (Admin): habilita recursos do WSL2 e baixa/instala o motor moderno do WSL + WSLg |
| `2-Instalar-Ubuntu-Desktop.ps1` | Etapa 2: configura `.wslconfig`, importa Ubuntu 26.04.1 LTS e encadeia Desktop, Firebird e Lazarus |
| `setup-ubuntu-desktop.sh` | Provisiona XFCE 4.20, Português ABNT2, temas escuros, Chrome e XRDP isolado em X11 (`3390`) |
| `install-firebird5.sh` | Instala Firebird 5.0 (64-bit), configura `SYSDBA`, `libfbclient.so` e `/var/firebird/dados` |
| `install-lazarus.sh` | Instala Free Pascal 3.2.2, Lazarus 5.0RC1, `libssl-dev` (OPM) e wrapper `lazarus-wslg` |
| `lazarus-wslg.sh` | Wrapper que mantém sessões WSLg vivas ao usar ou recompilar o IDE customizado do Lazarus |
| `fix-xrdp-xfce.sh` | Utilitário avulso de reparo/isolamento da sessão X11 do XRDP caso necessário |
| `Abrir-Ubuntu-Desktop.bat` | Inicia o *keep-alive* do WSL2 + serviço `xrdp` e abre a Conexão de Área de Trabalho Remota |
| `Ubuntu-Desktop.rdp` | Perfil RDP pré-otimizado (`localhost:3390`, 32-bit, *Smart Sizing* / resolução dinâmica e clipboard) |
| `DOCUMENTACAO-FIREBIRD-WSL2.md` | Manual prático de conexão, desenvolvimento e administração do Firebird 5.0 no WSL2 |
