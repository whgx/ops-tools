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
        echo "提示: $INSTALL_DIR 不在 PATH 中, 请在 ~/.zshrc 或 ~/.bashrc 添加:"
        echo "  export PATH=\"\$HOME/.local/bin:\$PATH\""
        ;;
esac

echo
echo "完成。试用: sysinfo / port-check / net-diag ..."
