#!/usr/bin/env bash
#
# ops-tools 一键安装器: curl -fsSL https://raw.githubusercontent.com/whgx/ops-tools/main/install.sh | bash
# 默认安装全部工具; 指定安装: ... | bash -s -- sysinfo port-check
#
set -e

REPO_RAW="https://raw.githubusercontent.com/whgx/ops-tools/main"
INSTALL_DIR="${OPS_TOOLS_DIR:-$HOME/.local/bin}"

TOOLS="sysinfo port-check log-clean svc-status net-diag file-find backup disk-usage"

WANTED="${*:-$TOOLS}"

mkdir -p "$INSTALL_DIR"

echo "== ops-tools 安装器 =="
for tool in $WANTED; do
    case " $TOOLS " in
        *" $tool "*)
            if curl -fsSL "$REPO_RAW/${tool}.sh" -o "$INSTALL_DIR/$tool"; then
                chmod +x "$INSTALL_DIR/$tool"
                echo "  [OK] $tool -> $INSTALL_DIR/$tool"
            else
                echo "  [FAIL] $tool 下载失败" >&2
            fi
            ;;
        *)
            echo "  [SKIP] 未知工具: $tool (可用: $TOOLS)"
            ;;
    esac
done

case ":$PATH:" in
    *":$INSTALL_DIR:"*) ;;
    *)
        echo
        echo "$INSTALL_DIR 不在 PATH 中, 尝试自动添加..."
        # 按当前 shell 选配置文件
        DETECTED_SHELL=$(basename "${SHELL:-/bin/bash}")
        case "$DETECTED_SHELL" in
            zsh)    RC_FILE="$HOME/.zshrc" ;;
            bash)
                if [ -f "$HOME/.bashrc" ]; then RC_FILE="$HOME/.bashrc"
                else RC_FILE="$HOME/.profile"
                fi
                ;;
            *)      RC_FILE="$HOME/.profile" ;;
        esac
        if [ -f "$RC_FILE" ] || touch "$RC_FILE" 2>/dev/null; then
            printf '\n# ops-tools (%s)\nexport PATH="$HOME/.local/bin:$PATH"\n' "$(date '+%F')" >> "$RC_FILE"
            echo "  已写入: $RC_FILE"
            echo "  当前终端立即生效: export PATH=\"\$HOME/.local/bin:\$PATH\""
            echo "  或重开终端 / source $RC_FILE"
        else
            echo "  自动写入失败, 请手动添加到 shell 配置:"
            echo "    export PATH=\"\$HOME/.local/bin:\$PATH\""
        fi
        ;;
esac

echo
echo "完成。试用: sysinfo / port-check / net-diag ..."
