# Correção do driver Roland TD-11 para macOS 14+ / Roland TD-11 driver patch for macOS 14+

🇧🇷 [Português](#português) · 🇺🇸 [English](#english)

---

# Português

Correção não oficial que faz o **driver USB 1.0.5 da Roland TD-11** voltar a funcionar nas versões recentes do macOS. A Roland lista o TD-11 como não compatível do macOS 14 Sonoma em diante.

> ⚠️ **Aviso:** este projeto não tem relação com a Roland Corporation, nem é endossado ou suportado por ela. Ele modifica um driver do fabricante no seu próprio Mac e é fornecido "como está", sem garantia. Use por sua conta e risco. Se a Roland lançar um driver oficial compatível, prefira o dela.

## Sumário

- [O problema](#o-problema)
- [O que a correção muda](#o-que-a-correção-muda)
- [Requisitos](#requisitos)
- [Compatibilidade](#compatibilidade)
- [Scripts](#scripts)
- [Como usar](#como-usar)
- [Solução de problemas](#solução-de-problemas)
- [Detalhes técnicos](#detalhes-técnicos)

## O problema

No macOS 14 ou mais novo, o driver de áudio do TD-11 (`RDUSB0151Audio.driver`) trava assim que a bateria é conectada. Por causa disso:

- o TD-11 nunca aparece como dispositivo de áudio;
- o driver de MIDI carrega mas não encontra a bateria, então o MIDI por USB também não funciona.

O travamento acontece no processo `com.apple.audio.Core-Audio-Driver-Service.helper`, com `EXC_BAD_ACCESS (SIGSEGV)` dentro da função `CA_Device::SetUserPropsToDev()`.

**Causa:** essa função lê as configurações que o macOS guarda para o driver (`CopyFromStorage`) e depois **libera o objeto devolvido duas vezes** (`CFRelease` duplo). Os macOS antigos aparentemente seguravam uma referência extra a esse objeto, e o erro passava despercebido. O macOS atual entrega um objeto novo a cada pedido, então a segunda liberação acessa memória já liberada e o processo cai.

## O que a correção muda

Um byte em cada arquitetura do binário universal do driver. A correção faz o objeto auxiliar que guarda o dicionário deixar de liberá-lo, e assim o dicionário é liberado uma única vez:

| Arquitetura | Posição (relativa a cada parte) | Original | Corrigido | Instrução |
|---|---|---|---|---|
| x86_64 (Intel) | `+0xf2b7` | `01` | `00` | `mov word [rdi+8], 1` → `0` |
| arm64 (Apple Silicon) | `+0xe51c` | `28` | `08` | `mov w8, #1` → `mov w8, #0` |

Nada mais no driver é alterado. Como o binário muda, a assinatura da Roland deixa de valer, e o script assina o driver de novo localmente (sem certificado, por padrão).

Os scripts **não contêm nem redistribuem código da Roland**. Eles só alteram o driver que você baixou da Roland e instalou.

## Requisitos

- Mac com macOS 14 ou mais novo.
- **TD-11 Driver 1.0.5** para macOS (`TD11_USBDriver11.pkg`), baixado do site da Roland e **já instalado**. O driver de áudio fica em `/Library/Audio/Plug-Ins/HAL/RDUSB0151Audio.driver`.
- Conta de administrador (os scripts rodam com `sudo`).
- Cabo USB de **até uns 3 metros** entre o Mac e o TD-11 (veja [Solução de problemas](#solução-de-problemas)).

Não precisa de Xcode nem das Command Line Tools: os scripts usam só ferramentas que já vêm no macOS (`bash`, `xxd`, `dd`, `codesign`, `ditto`, `plutil`, `shasum`).

## Compatibilidade

| Plataforma | Situação |
|---|---|
| macOS 27.0.1, Apple Silicon (M3) | ✅ Testado: áudio e MIDI por USB funcionando no Logic Pro |
| macOS 14 a 26, Apple Silicon | ⚠️ Deve funcionar (é o mesmo erro), mas não foi testado |
| Macs Intel | ⚠️ A parte Intel do binário recebe a correção equivalente (conferida no código), mas não foi testada num Mac Intel |
| Macs administrados pela empresa (MDM) | ⚠️ Podem bloquear drivers com assinatura feita no próprio Mac |

A Apple anunciou que o macOS 26 Tahoe seria a última versão para Macs Intel. Então quem usa Mac Intel deve estar entre o macOS 14 e o 26.

## Scripts

### `apply_td11_driver_patch_for_macos.sh`: aplica a correção

**O que ele faz, passo a passo:**

1. Confere se está rodando como root e se o driver está instalado.
2. Lê o cabeçalho do binário universal para localizar onde começam as partes Intel (x86_64) e Apple Silicon (arm64).
3. Identifica o driver pelo **código em volta dos 2 pontos da correção**, e não pela impressão digital (hash) do arquivo, que muda a cada nova assinatura. O resultado é um de três estados:
   - `original`: driver 1.0.5 sem alteração, então segue com a correção;
   - `patched`: a correção já foi aplicada, então sai sem mexer em nada;
   - `unknown`: não é o driver 1.0.5 (ou foi alterado de outra forma), então mostra o SHA-256 do arquivo e sai sem mexer em nada.
4. Copia o driver para uma pasta temporária e corrige os 2 bytes na cópia, conferindo cada byte antes e depois.
5. Remove a assinatura da Roland da cópia e assina de novo (sem certificado, ou com o certificado que você indicar).
6. Faz backup do driver original em `/Users/Shared/TD11-driver-backup` (só se ainda não existir um).
7. Instala a cópia corrigida no lugar do driver original, define o dono como `root:wheel` e limpa os atributos estendidos.
8. Reinicia o `coreaudiod` e o `MIDIServer`. O som do Mac some por alguns segundos.

**Uso:**

```bash
# assinatura sem certificado (padrão)
sudo bash apply_td11_driver_patch_for_macos.sh

# opcional: assinar com o seu certificado Apple Development ou Developer ID
sudo bash apply_td11_driver_patch_for_macos.sh "Apple Development: Seu Nome (XXXXXXXXXX)"
```

Pode rodar de novo quando quiser: se o driver já estiver corrigido, o script não faz nada.

> Os scripts mostram cada mensagem em português e, na linha de baixo, a versão em inglês, marcada com `[EN]`.

### `rollback_td11_driver_patch_for_macos.sh`: desfaz a correção

Restaura o driver original da Roland a partir do backup criado pelo script de correção.

**O que ele faz, passo a passo:**

1. Confere se está rodando como root e se o backup existe em `/Users/Shared/TD11-driver-backup/RDUSB0151Audio.driver`.
2. Confere se o backup tem a **assinatura válida da Roland** (Team ID `4C6WC6J297`), o que prova que é o original intacto.
3. Coloca o backup no lugar do driver corrigido.
4. Reinicia o `coreaudiod` e o `MIDIServer` e confere a assinatura do driver restaurado.

**Uso:**

```bash
sudo bash rollback_td11_driver_patch_for_macos.sh
```

Se não houver backup (por exemplo, se o driver corrigido foi copiado de outro Mac), reinstale o `TD11_USBDriver11.pkg` da Roland.

## Como usar

1. Baixe o **TD-11 Driver 1.0.5** para macOS na página de suporte do TD-11 no site da Roland e instale o `TD11_USBDriver11.pkg`. Reinicie o Mac se o instalador pedir.
2. Baixe os dois scripts deste repositório.
3. Abra o **Terminal** na pasta onde salvou os scripts e rode:
   ```bash
   sudo bash apply_td11_driver_patch_for_macos.sh
   ```
4. Desconecte e reconecte o cabo USB do TD-11 e abra a sua DAW.
5. Se o macOS pedir permissão para o acessório USB, clique em **Permitir**.
6. No app **Configuração de Áudio e MIDI**, a bateria deve aparecer como **TD-11 44.1kHz**. Selecione-a na sua DAW para áudio e/ou MIDI.

**Depois de atualizar o macOS** ou reinstalar o pacote da Roland, o driver original pode voltar. Se o TD-11 sumir, rode o script de correção de novo.

**Para desfazer:**

```bash
sudo bash rollback_td11_driver_patch_for_macos.sh
```

## Solução de problemas

| Sintoma | Causa provável / solução |
|---|---|
| `estado: unknown` e o script aborta | O driver instalado não é o 1.0.5 da Roland (ou foi alterado de outra forma). Reinstale o `TD11_USBDriver11.pkg` e rode o script de novo. |
| O som e o MIDI param depois de poucas batidas, sem nenhum erro na tela | **Cabo USB longo demais.** Com 5 m a comunicação falha assim que o áudio começa a passar pelo USB, e o log do sistema se enche de `transaction error` em todos os canais do TD-11. Use um cabo de até uns 3 m, ou um cabo USB ativo (com repetidor) ou um hub alimentado se precisar de distância. |
| O TD-11 continua sem aparecer depois da correção | O macOS pode ter recusado a assinatura feita no próprio Mac. Tente assinar com o seu certificado (veja o uso acima) ou confira o log: `log show --last 5m --predicate 'process CONTAINS "Core-Audio-Driver"'`. |
| O TD-11 virou a saída de som padrão do Mac | É normal quando o dispositivo aparece. Se preferir outra saída, ajuste em **Ajustes do Sistema → Som**. |
| O medidor da DAW se mexe, mas o som não chega ao fone ligado no TD-11 | Geralmente é o mesmo problema de cabo USB descrito acima. |

## Detalhes técnicos

- Driver de áudio: `RDUSB0151Audio.driver` 1.0.5 (`jp.co.roland.RDUSB0151Audio.driver`), um AudioServerPlugIn carregado pelo `com.apple.audio.Core-Audio-Driver-Service.helper`. Roda fora do kernel (não é kext).
- Driver de MIDI: `RDUSB0151Midi.plugin` 1.0.5 (driver CoreMIDI). **Não é alterado**: ele só precisava que o driver de áudio parasse de travar.
- IDs USB: fabricante `0x0582` (Roland), produto `0x0151`.
- SHA-256 do binário universal original: `f0db48d74b12d9cb079804f57bfbaa07e5920662ab9c2955d8999d8f287d5c11`.
- Trecho com o erro (arm64), em `CA_Device::SetUserPropsToDev()`:
  ```
  bl   CA_PlugIn::GetInstance
  ldr  x0, [host]
  blr  host->CopyFromStorage(host, CFSTR("jp_co_roland_RDUSB0151Dev_Device"), &dict)
  ...
  mov  w8, #1                 ; CACFDictionary(dict, /*release=*/true)   <-- corrigido para #0
  strh w8, [sp, #0x10]
  ...                          ; ~CACFDictionary -> CFRelease(dict)      (1ª liberação)
  ldur x0, [x29, #-0x28]
  bl   CFRelease               ; CFRelease(dict)                         (2ª liberação: trava)
  ```

---

# English

Unofficial patch that makes the Roland **TD-11 USB driver 1.0.5** work again on recent macOS releases. Roland lists the TD-11 as not compatible from macOS 14 Sonoma onwards.

> ⚠️ **Disclaimer:** this project is not affiliated with, endorsed by or supported by Roland Corporation. It modifies a vendor driver on your own machine and is provided "as is", without warranty. Use it at your own risk. If Roland releases an official compatible driver, use theirs instead.

## Contents

- [The problem](#the-problem)
- [What the patch changes](#what-the-patch-changes)
- [Requirements](#requirements)
- [Compatibility](#compatibility)
- [Scripts](#scripts-1)
- [Usage](#usage)
- [Troubleshooting](#troubleshooting)
- [Technical details](#technical-details)

## The problem

On macOS 14 and later, as soon as the TD-11 is connected, the TD-11 audio driver (`RDUSB0151Audio.driver`) crashes. Because of that:

- the TD-11 never shows up as an audio device;
- the TD-11 MIDI driver loads but never finds the device, so there is no USB MIDI either.

The crash happens in the process `com.apple.audio.Core-Audio-Driver-Service.helper` with `EXC_BAD_ACCESS (SIGSEGV)` inside `CA_Device::SetUserPropsToDev()`.

**Root cause:** that function reads the driver settings that macOS stores for it (`CopyFromStorage`) and then **releases the returned dictionary twice** (a double `CFRelease`). Older macOS versions apparently held an extra reference to that object, so the bug went unnoticed. Recent macOS hands the driver a brand-new object each time, so the second release touches memory that has already been freed and the process crashes.

## What the patch changes

One byte in each architecture of the universal driver binary. The patch tells the helper object that wraps the dictionary not to release it, so the dictionary is released exactly once:

| Architecture | Offset (relative to the slice) | Original | Patched | Instruction |
|---|---|---|---|---|
| x86_64 (Intel) | `+0xf2b7` | `01` | `00` | `mov word [rdi+8], 1` → `0` |
| arm64 (Apple Silicon) | `+0xe51c` | `28` | `08` | `mov w8, #1` → `mov w8, #0` |

Nothing else in the driver is changed. Because the binary is modified, Roland's code signature is no longer valid, so the script re-signs the driver locally (ad hoc by default).

These scripts **do not contain or redistribute any Roland code**. They only patch the driver that you downloaded from Roland and installed yourself.

## Requirements

- A Mac running macOS 14 or later.
- The Roland **TD-11 Driver 1.0.5** for macOS (`TD11_USBDriver11.pkg`), downloaded from Roland's website and **already installed**. The audio driver lives at `/Library/Audio/Plug-Ins/HAL/RDUSB0151Audio.driver`.
- An administrator account (the scripts run with `sudo`).
- A USB cable of **about 3 m or less** between the Mac and the TD-11 (see [Troubleshooting](#troubleshooting)).

No Xcode or Command Line Tools are needed: the scripts only use tools that ship with macOS (`bash`, `xxd`, `dd`, `codesign`, `ditto`, `plutil`, `shasum`).

## Compatibility

| Platform | Status |
|---|---|
| macOS 27.0.1, Apple Silicon (M3) | ✅ Tested: audio and MIDI over USB work in Logic Pro |
| macOS 14–26, Apple Silicon | ⚠️ Expected to work (same bug), not tested |
| Intel Macs | ⚠️ The x86_64 slice is patched with the equivalent fix (verified in the code), not tested on an Intel Mac |
| Managed Macs (MDM) | ⚠️ Policies may refuse drivers with an ad hoc signature |

Apple announced that macOS 26 Tahoe would be the last release for Intel Macs, so Intel users will be on macOS 14–26.

## Scripts

### `apply_td11_driver_patch_for_macos.sh`: applies the patch

**What it does, step by step:**

1. Checks that it is running as root and that the driver is installed.
2. Reads the universal binary header to find where the Intel (x86_64) and Apple Silicon (arm64) slices start.
3. Identifies the driver by the **code around the two patch points**, not by the file hash, because the hash changes every time the driver is re-signed. It reports one of three states:
   - `original`: unmodified driver 1.0.5, so it carries on with the patch;
   - `patched`: the patch is already applied, so it exits without changing anything;
   - `unknown`: not driver 1.0.5 (or modified in some other way), so it prints the file's SHA-256 and exits without changing anything.
4. Copies the driver to a temporary folder and patches the 2 bytes in the copy, checking every byte before and after.
5. Removes Roland's signature from the copy and re-signs it (ad hoc, or with the identity you pass).
6. Backs up the original driver to `/Users/Shared/TD11-driver-backup` (only if no backup exists yet).
7. Replaces the installed driver with the patched copy, sets owner `root:wheel` and clears extended attributes.
8. Restarts `coreaudiod` and `MIDIServer`. The Mac's audio drops for a few seconds.

**Usage:**

```bash
# ad hoc signature (default)
sudo bash apply_td11_driver_patch_for_macos.sh

# optional: sign with your own Apple Development / Developer ID certificate
sudo bash apply_td11_driver_patch_for_macos.sh "Apple Development: Your Name (XXXXXXXXXX)"
```

You can run it again at any time: if the driver is already patched, it does nothing.

> The scripts print every message in Portuguese, followed by the English version on the next line, marked `[EN]`.

### `rollback_td11_driver_patch_for_macos.sh`: undoes the patch

Restores the original Roland driver from the backup created by the apply script.

**What it does, step by step:**

1. Checks that it is running as root and that the backup exists at `/Users/Shared/TD11-driver-backup/RDUSB0151Audio.driver`.
2. Checks that the backup has a **valid signature from Roland** (Team ID `4C6WC6J297`). This proves it is the untouched original.
3. Replaces the installed driver with the backup.
4. Restarts `coreaudiod` and `MIDIServer` and checks the signature of the restored driver.

**Usage:**

```bash
sudo bash rollback_td11_driver_patch_for_macos.sh
```

If there is no backup (for example, the patched driver was copied over from another Mac), reinstall `TD11_USBDriver11.pkg` from Roland instead.

## Usage

1. Download the **TD-11 Driver 1.0.5** for macOS from Roland's TD-11 support page and install `TD11_USBDriver11.pkg`. Restart if the installer asks you to.
2. Download the two scripts from this repository.
3. Open **Terminal** in the folder where you saved them and run:
   ```bash
   sudo bash apply_td11_driver_patch_for_macos.sh
   ```
4. Unplug the TD-11 USB cable and plug it back in, then open your DAW.
5. If macOS asks you to allow the USB accessory, click **Allow**.
6. In **Audio MIDI Setup**, the device should show up as **TD-11 44.1kHz**. Select it in your DAW for audio and/or MIDI.

**After a macOS update** or a reinstall of Roland's package, the original driver may come back. If the TD-11 stops showing up, just run the apply script again.

**To undo:**

```bash
sudo bash rollback_td11_driver_patch_for_macos.sh
```

## Troubleshooting

| Symptom | Likely cause / fix |
|---|---|
| `state: unknown` and the script exits | The installed driver is not Roland's 1.0.5 (or was changed some other way). Reinstall `TD11_USBDriver11.pkg` and run the script again. |
| Sound and MIDI stop after a few hits, with no errors on screen | **USB cable too long.** With a 5 m cable the link fails as soon as audio starts streaming, and the system log fills with `transaction error` on every endpoint of the TD-11. Use a cable of about 3 m or less, or an active (repeater) USB cable or a powered hub if you need the distance. |
| The TD-11 still doesn't show up after the patch | macOS may have refused the ad hoc signature. Try signing with your own certificate (see usage above), or check the log: `log show --last 5m --predicate 'process CONTAINS "Core-Audio-Driver"'`. |
| The TD-11 became the Mac's default sound output | This is normal when the device appears. Change it in **System Settings → Sound** if you prefer. |
| The DAW meter moves but nothing reaches the TD-11 headphones | Usually the same USB cable issue described above. |

## Technical details

- Audio driver: `RDUSB0151Audio.driver` 1.0.5 (`jp.co.roland.RDUSB0151Audio.driver`), an AudioServerPlugIn loaded by `com.apple.audio.Core-Audio-Driver-Service.helper`. User space only, no kext.
- MIDI driver: `RDUSB0151Midi.plugin` 1.0.5 (CoreMIDI driver). **Not modified**: it only needed the audio driver to stop crashing.
- USB IDs: vendor `0x0582` (Roland), product `0x0151`.
- Original universal binary SHA-256: `f0db48d74b12d9cb079804f57bfbaa07e5920662ab9c2955d8999d8f287d5c11`.
- Faulting code (arm64) in `CA_Device::SetUserPropsToDev()`:
  ```
  bl   CA_PlugIn::GetInstance
  ldr  x0, [host]
  blr  host->CopyFromStorage(host, CFSTR("jp_co_roland_RDUSB0151Dev_Device"), &dict)
  ...
  mov  w8, #1                 ; CACFDictionary(dict, /*release=*/true)   <-- patched to #0
  strh w8, [sp, #0x10]
  ...                          ; ~CACFDictionary -> CFRelease(dict)      (1st release)
  ldur x0, [x29, #-0x28]
  bl   CFRelease               ; CFRelease(dict)                         (2nd release: crash)
  ```
