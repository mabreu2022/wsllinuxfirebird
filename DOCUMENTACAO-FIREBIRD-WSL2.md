# Documentação: Acesso e Uso do Firebird 5.0 (64-bit) no WSL2

Este guia reúne todas as informações práticas para conectar, criar bancos, administrar e desenvolver com o **Firebird 5.0.4 (64-bit)** instalado dentro do seu **Ubuntu 26.04.1 LTS (WSL2)** — tanto a partir do **Lazarus no Linux** quanto a partir de **ferramentas no Windows** (IBExpert, DBeaver, FlameRobin, Delphi/Lazarus Windows).

---

## 1. Resumo da Instalação e Credenciais

| Item | Valor Configurado |
| :--- | :--- |
| **Versão do Servidor** | Firebird `5.0.4.1812` (64-bit, modo *SuperServer*) |
| **Endereço / Host** | `localhost` ou `127.0.0.1` |
| **Porta TCP** | `3050` |
| **Usuário Administrador** | `SYSDBA` |
| **Senha Padrão** | `masterkey` |
| **Pasta de Instalação** | `/opt/firebird` |
| **Biblioteca Cliente 64-bit (Linux)** | `/usr/lib/x86_64-linux-gnu/libfbclient.so` *(link para `/opt/firebird/lib/libfbclient.so`)* |
| **Pasta para seus Bancos `.fdb`** | `/var/firebird/dados` *(permissão `firebird:firebird` + seu usuário Linux incluído no grupo)* |
| **Arquivo de Aliases** | `/opt/firebird/databases.conf` |
| **Arquivo de Configuração** | `/opt/firebird/firebird.conf` |
| **Banco de Exemplo Oficial** | `localhost:employee` *(arquivo físico: `/opt/firebird/examples/empbuild/employee.fdb`)* |

---

## 2. Regra de Ouro no WSL2: Onde Salvar os Arquivos `.fdb`

> **IMPORTANTE:** Sempre armazene seus bancos de dados `.fdb` dentro do sistema de arquivos nativo do Linux (por exemplo, em **`/var/firebird/dados/`**), que fica dentro do disco virtual `ext4.vhdx` da sua instalação WSL2.
>
> **Evite** abrir bancos `.fdb` ativos diretamente em `/mnt/c/` ou `/mnt/d/` (pastas NTFS do Windows montadas via rede 9P), pois o protocolo de ponte Windows↔Linux não suporta bloqueios de página (*file locking*) nativos do Firebird na mesma velocidade do `ext4`, o que reduz drasticamente o desempenho e pode corromper páginas sob escrita concorrente. Use `/mnt/d/` apenas para salvar **backups `.fbk`** gerados pelo `gbak`.

---

## 3. Como Conectar pelo Lazarus 5.0RC1 no Linux (IBX, SQLdb ou Zeos)

### 3.1 Usando IBX (*InterBase Express for Lazarus* — `TIBDatabase`)
A biblioteca `libfbclient.so` (com suporte à API OO `fb_get_master_interface` do Firebird 5.0) já está registrada no `ldconfig` do Ubuntu. Basta configurar o componente `TIBDatabase`:

- **`DatabaseName`**:
  - Com caminho completo: `localhost:/var/firebird/dados/sistema.fdb` *(ou `127.0.0.1/3050:/var/firebird/dados/sistema.fdb`)*
  - Com alias (ex.: banco de teste): `localhost:employee`
- **`LoginPrompt`**: `False`
- **`Params`**:
  ```ini
  user_name=SYSDBA
  password=masterkey
  lc_ctype=UTF8
  ```
- **`FirebirdLibraryPathName`**: pode deixar **em branco** (detecção automática via `/usr/lib/x86_64-linux-gnu/libfbclient.so.2`), ou preencher explicitamente `/opt/firebird/lib/libfbclient.so` se desejar fixar.

### 3.2 Usando SQLdb Nativo (`TIBConnection`)
- **`HostName`**: `127.0.0.1`
- **`DatabaseName`**: `/var/firebird/dados/sistema.fdb` *(ou `employee`)*
- **`UserName`**: `SYSDBA`
- **`Password`**: `masterkey`
- **`CharSet`**: `UTF8`

---

## 4. Como Conectar a partir do Windows (IBExpert, FlameRobin, DBeaver, EXE Windows)

Graças ao `localhostForwarding=true` configurado no seu `.wslconfig`, a porta `3050` do Firebird no WSL2 responde diretamente em `127.0.0.1:3050` no Windows!

Nos aplicativos Windows (IBExpert, DBeaver, FlameRobin ou sistemas compilados para Windows):
- **Protocolo:** `TCP/IP`
- **Servidor / Host:** `127.0.0.1` *(ou `localhost`)*
- **Porta:** `3050`
- **Caminho do Banco (formato Linux!):** `/var/firebird/dados/sistema.fdb` *(ou `employee`)*
  - String completa estilo Firebird: `127.0.0.1/3050:/var/firebird/dados/sistema.fdb`
- **Usuário / Senha:** `SYSDBA` / `masterkey`
- **Client Library no Windows (`fbclient.dll`):** Nos programas Windows, aponte para uma `fbclient.dll` 5.0 (32-bit ou 64-bit conforme o aplicativo Windows, ex.: IBExpert usa `fbclient.dll` 32-bit, DBeaver usa driver Jaybird JDBC próprio).

> **Observação:** Se o Windows acabou de ligar e você ainda não abriu nada do WSL2, lembre-se de iniciar o Ubuntu antes (ex.: abrindo `Ubuntu 26.04 Desktop` ou `Ubuntu 26.04 Terminal`) para que o serviço do Firebird esteja acordado.

---

## 5. Criando Bancos, Aliases e Backups pelo Terminal Linux (`isql-fb` e `gbak`)

### 5.1 Testar conexão e versão via terminal
Abra o terminal do Ubuntu e rode:
```bash
isql-fb -user SYSDBA -password masterkey localhost:employee
```
Dentro do prompt `SQL>`, teste:
```sql
SELECT rdb$get_context('SYSTEM', 'ENGINE_VERSION') FROM rdb$database;
SHOW TABLES;
QUIT;
```

### 5.2 Criar um novo banco `.fdb` em UTF-8
```bash
isql-fb -user SYSDBA -password masterkey
```
No prompt `SQL>`:
```sql
CREATE DATABASE 'localhost:/var/firebird/dados/meubanco.fdb'
  PAGE_SIZE 16384
  DEFAULT CHARACTER SET UTF8;
QUIT;
```

### 5.3 Cadastrar um Alias em `/opt/firebird/databases.conf` (Recomendado)
Usar aliases evita expor caminhos físicos nos seus projetos Windows/Linux:
```bash
sudo nano /opt/firebird/databases.conf
```
Adicione ao final do arquivo:
```ini
meubanco = /var/firebird/dados/meubanco.fdb
```
Salve (`Ctrl+O`, `Enter`, `Ctrl+X`). A partir daí, tanto no Windows quanto no Linux, basta conectar usando:
- **`localhost:meubanco`** *(ou `127.0.0.1/3050:meubanco`)*!

### 5.4 Backup (`.fbk`) direto para o Disco `D:` do Windows e Restore
- **Gerar backup `.fbk` no disco `D:` do Windows:**
  ```bash
  /opt/firebird/bin/gbak -b -v -user SYSDBA -password masterkey \
    localhost:/var/firebird/dados/meubanco.fdb \
    /mnt/d/WSL/meubanco_$(date +%Y%m%d).fbk
  ```
- **Restaurar um `.fbk` vindo do Windows para dentro do WSL2:**
  ```bash
  /opt/firebird/bin/gbak -c -v -p 16384 -user SYSDBA -password masterkey \
    /mnt/d/WSL/seu_backup.fbk \
    localhost:/var/firebird/dados/banco_restaurado.fdb
  ```

---

## 6. Administração do Serviço e Solução de Problemas Comuns

### Comandos do serviço Firebird no Ubuntu
```bash
# Verificar se está rodando
sudo systemctl status firebird

# Reiniciar o Firebird (ex.: após alterar firebird.conf)
sudo systemctl restart firebird

# Ver log de erros/eventos do Firebird em tempo real
tail -f /opt/firebird/firebird.log
```

### Permissão negada ao copiar um arquivo `.fdb` existente para `/var/firebird/dados`
Sempre que você copiar manualmente um arquivo `.fdb` pronto (por exemplo, vindo do Windows) para `/var/firebird/dados/`, ajuste o dono para o usuário `firebird`:
```bash
sudo chown firebird:firebird /var/firebird/dados/*.fdb
sudo chmod 660 /var/firebird/dados/*.fdb
```

### Trocar a senha do `SYSDBA` (Opcional)
```bash
isql-fb -user SYSDBA -password masterkey localhost:employee
```
```sql
ALTER USER SYSDBA PASSWORD 'SuaNovaSenhaForte';
COMMIT;
QUIT;
```

### Erro `WireCrypt` ao conectar com clientes antigos (Firebird 2.5 / IBExpert antigo)
Se algum utilitário antigo no Windows reclamar de `Incompatible wire encryption levels requested on client and server` ou `Authentication error` com clientes legados, edite `/opt/firebird/firebird.conf`:
```ini
AuthServer = Srp256, Srp, Legacy_Auth
WireCrypt = Enabled
```
E reinicie o serviço com `sudo systemctl restart firebird`.
