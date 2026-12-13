#!/bin/bash
# Correção NÃO OFICIAL do driver de áudio Roland TD-11 (RDUSB0151Audio 1.0.5) para macOS 14 ou mais novo.
# UNOFFICIAL patch for the Roland TD-11 audio driver (RDUSB0151Audio 1.0.5) for macOS 14 or later.
#
# Problema: CA_Device::SetUserPropsToDev() libera duas vezes (CFRelease duplo) o
# dicionário que recebe de CopyFromStorage(). No macOS atual a segunda liberação
# derruba o processo "Core Audio Driver (RDUSB0151Audio)" logo que a TD-11 é conectada.
# Problem: CA_Device::SetUserPropsToDev() releases the dictionary returned by
# CopyFromStorage() twice (double CFRelease). On current macOS the second release
# crashes "Core Audio Driver (RDUSB0151Audio)" as soon as the TD-11 is connected.
#
# Correção / Fix: 1 byte em cada arquitetura / 1 byte per architecture
# (offsets relativos a cada fatia / offsets relative to each slice):
#   x86_64: +0xf2b7  01 -> 00   (mov word [rdi+8], 1  ->  0)
#   arm64 : +0xe51c  28 -> 08   (mov w8, #1           ->  #0)
# O script reconhece o driver pelo código ao redor desses pontos (não pelo hash do
# arquivo, que muda sempre que o driver é reassinado). Depois da correção o pacote
# é reassinado localmente (a assinatura da Roland deixa de valer).
# The script identifies the driver by the code around those points (not by the file
# hash, which changes whenever the driver is re-signed). After patching, the bundle
# is re-signed locally (Roland's signature is no longer valid).
#
# Uso / Usage:
#   sudo bash apply_td11_driver_patch_for_macos.sh
#   sudo bash apply_td11_driver_patch_for_macos.sh "Apple Development: Seu Nome / Your Name (XXXXXXXXXX)"
# Desfazer / Undo:
#   sudo bash rollback_td11_driver_patch_for_macos.sh
set -eu

# Mensagem bilíngue: português e, na linha de baixo, inglês / Bilingual message: Portuguese, then English
msg() { echo "$1"; echo "   [EN] $2"; }

DRV="/Library/Audio/Plug-Ins/HAL/RDUSB0151Audio.driver"
BIN="$DRV/Contents/MacOS/RDUSB0151Audio"
BACKUP_DIR="/Users/Shared/TD11-driver-backup"
SIGN_ID="${1:--}"

# Trechos de código (hex) ao redor de cada ponto de correção, original e corrigido
X86_CPU="01000007"; X86_REL=$((0xf2a2)); X86_LEN=33; X86_FIX=$((0xf2b7))
X86_ORIG="66c745c00101488b45d8488d7dc848890766c747080100488d55e4c70200000000"
X86_PATCHED="66c745c00101488b45d8488d7dc848890766c747080000488d55e4c70200000000"
ARM_CPU="0100000c"; ARM_REL=$((0xe504)); ARM_LEN=52; ARM_FIX=$((0xe51c))
ARM_ORIG="88889552e82f00b928208052e8630079a8835df8e80700f928008052e8230079ff0700b9413807101f2003d5e0230091e2130091"
ARM_PATCHED="88889552e82f00b928208052e8630079a8835df8e80700f908008052e8230079ff0700b9413807101f2003d5e0230091e2130091"

# Offset da fatia de uma arquitetura no binário universal (lê o cabeçalho fat com xxd)
slice_offset() { # arquivo cputype_hex
  local f=$1 want=$2 n i base
  [ "$(xxd -l 4 -p "$f")" = "cafebabe" ] || return 1
  n=$((16#$(xxd -s 4 -l 4 -p "$f")))
  for ((i = 0; i < n; i++)); do
    base=$((8 + i * 20))
    if [ "$(xxd -s "$base" -l 4 -p "$f")" = "$want" ]; then
      echo $((16#$(xxd -s $((base + 8)) -l 4 -p "$f"))); return 0
    fi
  done
  return 1
}
read_hex() { xxd -s "$2" -l "$3" -p "$1" | tr -d '\n'; }

# Localiza as fatias x86_64 e arm64 (define X86_OFF / ARM_OFF; chamar fora de $(...))
X86_OFF=""; ARM_OFF=""
find_offsets() {
  X86_OFF=$(slice_offset "$1" "$X86_CPU") || X86_OFF=""
  ARM_OFF=$(slice_offset "$1" "$ARM_CPU") || ARM_OFF=""
}
# Estado do binário: original | patched | unknown  (usa X86_OFF / ARM_OFF)
driver_state() {
  local f=$1 x a
  if [ -z "$X86_OFF" ] || [ -z "$ARM_OFF" ]; then echo unknown; return; fi
  x=$(read_hex "$f" $((X86_OFF + X86_REL)) "$X86_LEN")
  a=$(read_hex "$f" $((ARM_OFF + ARM_REL)) "$ARM_LEN")
  if   [ "$x" = "$X86_ORIG" ]    && [ "$a" = "$ARM_ORIG" ];    then echo original
  elif [ "$x" = "$X86_PATCHED" ] && [ "$a" = "$ARM_PATCHED" ]; then echo patched
  else echo unknown; fi
}

if [ "$(id -u)" -ne 0 ]; then msg "Rode com sudo:  sudo bash \"$0\"" "Run with sudo:  sudo bash \"$0\""; exit 1; fi
if [ ! -f "$BIN" ]; then msg "Driver não encontrado em $DRV. Instale o TD11_USBDriver11.pkg da Roland primeiro." "Driver not found at $DRV. Install Roland's TD11_USBDriver11.pkg first."; exit 1; fi

VER=$(/usr/bin/plutil -extract CFBundleVersion raw "$DRV/Contents/Info.plist" 2>/dev/null || echo "?")
find_offsets "$BIN"
STATE=$(driver_state "$BIN")
msg "Driver instalado: versão $VER, estado: $STATE" "Installed driver: version $VER, state: $STATE"

case "$STATE" in
  patched)
    msg "O driver já está corrigido. Nada a fazer." "The driver is already patched. Nothing to do."; exit 0 ;;
  original) ;;
  *)
    msg "Não reconheci o código do driver instalado como a versão 1.0.5 (original ou corrigida)." "The installed driver code was not recognized as version 1.0.5 (original or patched)."
    echo "sha256: $(shasum -a 256 "$BIN" | awk '{print $1}')"
    file "$BIN" || true
    msg "Abortando sem alterar nada." "Aborting without changing anything."; exit 1 ;;
esac

WORK=$(mktemp -d /tmp/td11fix.XXXXXX)
trap 'rm -rf "$WORK"' EXIT
ditto "$DRV" "$WORK/RDUSB0151Audio.driver"
W="$WORK/RDUSB0151Audio.driver"
WB="$W/Contents/MacOS/RDUSB0151Audio"

patch_byte() { # offset_absoluto  byte_esperado  byte_novo(octal)
  local off=$1 expect=$2 new=$3 got
  got=$(xxd -s "$off" -l 1 -p "$WB")
  if [ "$got" != "$expect" ]; then msg "Byte inesperado no offset $off ($got). Abortando." "Unexpected byte at offset $off ($got). Aborting."; exit 1; fi
  printf "$new" | dd of="$WB" bs=1 seek="$off" count=1 conv=notrunc 2>/dev/null
}
patch_byte $((X86_OFF + X86_FIX)) 01 '\000'
patch_byte $((ARM_OFF + ARM_FIX)) 28 '\010'

if [ "$(driver_state "$WB")" != "patched" ]; then msg "Resultado inesperado após a correção. Abortando." "Unexpected result after patching. Aborting."; exit 1; fi
msg "Binário corrigido (2 bytes)." "Binary patched (2 bytes)."

rm -rf "$W/Contents/_CodeSignature" "$W/Contents/CodeResources"
codesign --force --sign "$SIGN_ID" --timestamp=none "$W"
codesign --verify --strict --verbose=2 "$W"

mkdir -p "$BACKUP_DIR"
if [ ! -d "$BACKUP_DIR/RDUSB0151Audio.driver" ]; then
  ditto "$DRV" "$BACKUP_DIR/RDUSB0151Audio.driver"
  msg "Backup do driver original em $BACKUP_DIR" "Original driver backed up to $BACKUP_DIR"
fi

rm -rf "$DRV"
ditto "$W" "$DRV"
chown -R root:wheel "$DRV"
chmod -R u=rwX,go=rX "$DRV"
xattr -cr "$DRV"

msg "Reiniciando o Core Audio (o som do Mac some por alguns segundos)..." "Restarting Core Audio (the Mac's sound drops for a few seconds)..."
killall coreaudiod 2>/dev/null || true
killall MIDIServer 2>/dev/null || true
echo
msg "Pronto. Desconecte e reconecte o cabo USB da TD-11 (use cabo de até ~3 m) e abra a sua DAW." "Done. Unplug and replug the TD-11 USB cable (use a cable of ~3 m or less) and open your DAW."
msg "Para desfazer:  sudo bash \"$(dirname "$0")/rollback_td11_driver_patch_for_macos.sh\"" "To undo:  sudo bash \"$(dirname "$0")/rollback_td11_driver_patch_for_macos.sh\""
