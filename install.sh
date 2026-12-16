#!/usr/bin/env bash
# sysinfo 一键安装: curl -fsSL https://raw.githubusercontent.com/whgx/ops-tools/main/install.sh | bash
set -e
INSTALL_DIR="${HOME}/.local/bin"
mkdir -p "$INSTALL_DIR"
curl -fsSL "https://raw.githubusercontent.com/whgx/ops-tools/main/sysinfo.sh" -o "$INSTALL_DIR/sysinfo"
chmod +x "$INSTALL_DIR/sysinfo"
case ":$PATH:" in
    *":$INSTALL_DIR:"*) ;;
    *) echo "提示: $INSTALL_DIR 不在 PATH 中, 可在 ~/.zshrc 或 ~/.bashrc 添加: export PATH=\"\$HOME/.local/bin:\$PATH\"" ;;
esac
echo "已安装: $INSTALL_DIR/sysinfo  ->  任意目录直接运行: sysinfo"
