#!/bin/bash

# Aborta o script em caso de erro
set -e

echo -e "\033[1;36m=> Iniciando a configuração do Helix no Linux...\033[0m"

# 1. Instalar o Helix
if command -v hx &> /dev/null; then
    echo -e "\033[1;32m=> Helix já está instalado. Pulando instalação.\033[0m"
else
    echo -e "\033[1;33m=> Instalando Helix...\033[0m"
    if command -v apt &> /dev/null; then
        sudo add-apt-repository ppa:maveonair/helix-editor -y
        sudo apt update
        sudo apt install helix -y
    elif command -v pacman &> /dev/null; then
        sudo pacman -S helix --noconfirm
    elif command -v dnf &> /dev/null; then
        sudo dnf copr enable varlad/helix -y
        sudo dnf install helix -y
    else
        echo "Gerenciador de pacotes não reconhecido (APT, Pacman, DNF não encontrados)."
        echo "Por favor, instale o Helix manualmente."
        exit 1
    fi
fi

# 2. Verificar o .NET SDK
if ! command -v dotnet &> /dev/null; then
    echo -e "\033[1;31mERRO: O .NET SDK não foi encontrado no sistema.\033[0m"
    echo "Instale o .NET SDK antes de prosseguir."
    exit 1
fi

# csharp-ls e csharpier só iniciam se souberem onde o .NET está. Quando ele fica
# fora do local padrão (ex.: ~/.dotnet), isso depende de DOTNET_ROOT.
DOTNET_ROOT="$(dirname "$(readlink -f "$(command -v dotnet)")")"
export DOTNET_ROOT

# Registra no ~/.env, que o ~/.zshrc carrega e exporta
if ! grep -qs '^DOTNET_ROOT=' "$HOME/.env"; then
    echo "DOTNET_ROOT=$DOTNET_ROOT" >> "$HOME/.env"
    echo -e "\033[1;32m=> DOTNET_ROOT adicionado ao ~/.env. Rode 'exec zsh' para recarregar.\033[0m"
fi
export PATH="$HOME/.local/bin:$HOME/.dotnet/tools:$PATH"

# 3. Instalar LSP (csharp-ls) e formatador (csharpier)
# "tool update" instala a ferramenta caso ela ainda não exista
for tool in csharp-ls csharpier; do
    echo -e "\033[1;33m=> Instalando/atualizando $tool...\033[0m"
    dotnet tool update --global "$tool"
done

# 4. Instalar o depurador (netcoredbg)
# Versão fixada: a 3.2.0 exige glibc 2.38 e não roda no Ubuntu 22.04 / Mint 21
NETCOREDBG_VERSION="3.1.3-1062"
NETCOREDBG_DIR="$HOME/.local/share/netcoredbg"

if command -v netcoredbg &> /dev/null && netcoredbg --version &> /dev/null; then
    echo -e "\033[1;32m=> netcoredbg já está instalado. Pulando instalação.\033[0m"
else
    echo -e "\033[1;33m=> Instalando netcoredbg $NETCOREDBG_VERSION...\033[0m"
    case "$(uname -m)" in
        x86_64)
            DBG_ARCH="amd64"
            DBG_SHA256="3814341c028c81ff7eea03ac316ad92e9ad7d705d2a00e3e3df269cdc241c763"
            ;;
        aarch64 | arm64)
            DBG_ARCH="arm64"
            DBG_SHA256="fc9efb691a53932a7fac4b9f67af68ad0c2a4cbe59cb2c1a3c44c64959df2ba4"
            ;;
        *)
            echo "Arquitetura não suportada pelo netcoredbg: $(uname -m)"
            exit 1
            ;;
    esac

    TMP_DIR="$(mktemp -d)"
    trap 'rm -rf "$TMP_DIR"' EXIT
    curl -fL --retry 3 -o "$TMP_DIR/netcoredbg.tar.gz" \
        "https://github.com/Samsung/netcoredbg/releases/download/$NETCOREDBG_VERSION/netcoredbg-linux-$DBG_ARCH.tar.gz"
    echo "$DBG_SHA256  $TMP_DIR/netcoredbg.tar.gz" | sha256sum -c -

    mkdir -p "$NETCOREDBG_DIR" "$HOME/.local/bin"
    tar -xzf "$TMP_DIR/netcoredbg.tar.gz" -C "$NETCOREDBG_DIR" --strip-components=1
    ln -sf "$NETCOREDBG_DIR/netcoredbg" "$HOME/.local/bin/netcoredbg"
    netcoredbg --version > /dev/null
fi

# 5. Criar diretório de configuração do Helix no Linux (~/.config/helix)
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/helix"
mkdir -p "$CONFIG_DIR"

# 6. Configurar Tema e Comportamento Base
echo -e "\033[1;33m=> Configurando config.toml (Tema jetbrains_dark)...\033[0m"
cat <<EOF > "$CONFIG_DIR/config.toml"
theme = "jetbrains_dark"

[editor]
line-number = "relative"
mouse = true
EOF

# 7. Configurar C# (LSP e formatador)
# O nome da linguagem no Helix é "c-sharp"; com outro nome o arquivo inteiro é
# ignorado. O depurador netcoredbg já vem na configuração padrão.
echo -e "\033[1;33m=> Configurando languages.toml (csharp-ls e csharpier)...\033[0m"
cat <<'EOF' > "$CONFIG_DIR/languages.toml"
[language-server.csharp-ls]
command = "csharp-ls"
args = ["server", "--stdio"]

[[language]]
name = "c-sharp"
language-servers = ["csharp-ls"]
formatter = { command = "csharpier", args = ["format"] }
auto-pairs = { '"' = '"', '(' = ')', '[' = ']', '{' = '}', '`' = '`' }
EOF

# 8. Regras de indentação para C# (ausentes no Helix 24.07; copiadas do upstream)
echo -e "\033[1;33m=> Configurando indentação automática de C#...\033[0m"
mkdir -p "$CONFIG_DIR/runtime/queries/c-sharp"
cat <<'EOF' > "$CONFIG_DIR/runtime/queries/c-sharp/indents.scm"
[
  (declaration_list)
  (block)
  (enum_member_declaration_list)
  (accessor_list)
  (switch_body)
  (switch_section)
  (initializer_expression)
] @indent

[
  "}"
  ")"
  "]"
] @outdent
EOF

# 9. Verificar o resultado
echo -e "\033[1;33m=> Verificando a configuração...\033[0m"
csharp-ls --version
csharpier --version
hx --health c-sharp

echo -e "\033[1;32m==================================================\033[0m"
echo -e "\033[1;32m✅ Instalação e configuração concluídas com sucesso!\033[0m"
echo -e "\033[1;32m==================================================\033[0m"
echo "⚠️ ATENÇÃO (Linux): Se o Helix não encontrar as ferramentas,"
echo "adicione a seguinte linha ao final do seu ~/.bashrc ou ~/.zshrc:"
echo 'export PATH="$PATH:$HOME/.local/bin:$HOME/.dotnet/tools"'
echo "⚠️ O LSP só carrega o projeto se houver uma pasta .git ou .helix na raiz."
echo "Em projetos sem git, rode: mkdir .helix"
