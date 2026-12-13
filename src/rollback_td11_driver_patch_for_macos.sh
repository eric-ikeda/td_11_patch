#!/bin/bash
# Desfaz a correção do driver TD-11: restaura o driver original da Roland (com a
# assinatura dela) a partir do backup criado por apply_td11_driver_patch_for_macos.sh.
# Undoes the TD-11 driver patch: restores Roland's original driver (with its
# signature) from the backup created by apply_td11_driver_patch_for_macos.sh.
#
# Uso / Usage: sudo bash rollback_td11_driver_patch_for_macos.sh
set -eu

# Mensagem bilíngue: português e, na linha de baixo, inglês / Bilingual message: Portuguese, then English
msg() { echo "$1"; echo "   [EN] $2"; }

DRV="/Library/Audio/Plug-Ins/HAL/RDUSB0151Audio.driver"
BK="/Users/Shared/TD11-driver-backup/RDUSB0151Audio.driver"

if [ "$(id -u)" -ne 0 ]; then msg "Rode com sudo:  sudo bash \"$0\"" "Run with sudo:  sudo bash \"$0\""; exit 1; fi
if [ ! -d "$BK" ]; then
  msg "Backup não encontrado em $BK." "Backup not found at $BK."
  msg "Para voltar ao original, reinstale o TD11_USBDriver11.pkg da Roland." "To go back to the original, reinstall Roland's TD11_USBDriver11.pkg."; exit 1
fi

# O backup precisa ter a assinatura válida da Roland (prova de que é o original)
# The backup must carry Roland's valid signature (proof that it is the original)
if ! codesign --verify --strict "$BK" 2>/dev/null; then
  msg "A assinatura do backup não é válida; ele pode não ser o driver original. Abortando sem alterar nada." \
      "The backup's signature is not valid; it may not be the original driver. Aborting without changing anything."; exit 1
fi
if ! codesign -dv "$BK" 2>&1 | grep 'TeamIdentifier=4C6WC6J297' >/dev/null; then
  msg "O backup não está assinado pela Roland. Abortando sem alterar nada." \
      "The backup is not signed by Roland. Aborting without changing anything."; exit 1
fi

rm -rf "$DRV"
ditto "$BK" "$DRV"
chown -R root:wheel "$DRV"
killall coreaudiod 2>/dev/null || true
killall MIDIServer 2>/dev/null || true
codesign --verify --strict --verbose=2 "$DRV" && msg "Driver original da Roland restaurado." "Roland's original driver restored."
