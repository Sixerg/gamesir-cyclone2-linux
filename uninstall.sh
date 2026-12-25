#!/usr/bin/env bash
# Remove the GameSir Cyclone 2 Linux fixes installed by install.sh.
set -euo pipefail

TARGET_USER=${SUDO_USER:-${USER}}
TARGET_HOME=$(getent passwd "${TARGET_USER}" | cut -d: -f6)

need_root() {
  if [[ ${EUID} -ne 0 ]]; then
    exec sudo -E "$0" "$@"
  fi
}

strip_quirk() {
  local text=$1
  text=${text//usbcore.quirks=3537:0575:r,3537:100b:r/}
  text=${text//,3537:0575:r/}
  text=${text//,3537:100b:r/}
  text=${text//3537:0575:r,/}
  text=${text//3537:100b:r,/}
  text=${text//usbcore.quirks=3537:0575:r/}
  text=${text//usbcore.quirks=3537:100b:r/}
  printf '%s\n' "${text}" | sed -E 's/[[:space:]]+/ /g; s/^ //; s/ $//'
}

need_root "$@"

echo "Removing GameSir Cyclone 2 Linux fixes"

if [[ -f /etc/kernel/cmdline ]]; then
  strip_quirk "$(tr '\n' ' ' < /etc/kernel/cmdline)" > /etc/kernel/cmdline
fi

if [[ -f /etc/default/grub ]]; then
  current=$(grep -E '^GRUB_CMDLINE_LINUX_DEFAULT=' /etc/default/grub | head -1 || true)
  if [[ -n ${current} ]]; then
    value=$(sed -E 's/^GRUB_CMDLINE_LINUX_DEFAULT="(.*)"/\1/' <<< "${current}")
    updated=$(strip_quirk "${value}")
    sed -i -E "s|^GRUB_CMDLINE_LINUX_DEFAULT=.*|GRUB_CMDLINE_LINUX_DEFAULT=\"${updated}\"|" /etc/default/grub
    if command -v grub-mkconfig >/dev/null && [[ -d /boot/grub ]]; then
      grub-mkconfig -o /boot/grub/grub.cfg >/dev/null || true
    elif command -v update-grub >/dev/null; then
      update-grub >/dev/null || true
    fi
  fi
fi

shopt -s nullglob
for entry in /boot/loader/entries/*.conf /boot/efi/loader/entries/*.conf /efi/loader/entries/*.conf; do
  current=$(grep -E '^[[:space:]]*options ' "${entry}" | head -1 || true)
  [[ -n ${current} ]] || continue
  updated=$(strip_quirk "${current#*options }")
  sed -i -E "s|^[[:space:]]*options .*|options ${updated}|" "${entry}"
done

for conf in /boot/limine.conf /boot/EFI/BOOT/limine.conf /boot/EFI/limine/limine.conf /efi/limine.conf; do
  [[ -f ${conf} ]] || continue
  tmp=$(mktemp)
  while IFS= read -r line || [[ -n ${line} ]]; do
    if [[ ${line} =~ ^[[:space:]]*cmdline: ]]; then
      prefix=${line%%cmdline:*}
      value=${line#*cmdline:}
      value=${value# }
      printf '%scmdline: %s\n' "${prefix}" "$(strip_quirk "${value}")"
    else
      printf '%s\n' "${line}"
    fi
  done < "${conf}" > "${tmp}"
  cat "${tmp}" > "${conf}"
  rm -f "${tmp}"
done
shopt -u nullglob

rm -f /etc/udev/rules.d/70-gamesir-cyclone2.rules
rm -f /etc/modules-load.d/xpad.conf
udevadm control --reload-rules || true

if [[ -n ${TARGET_HOME} ]]; then
  sudo -u "${TARGET_USER}" XDG_RUNTIME_DIR="/run/user/$(id -u "${TARGET_USER}")" \
    systemctl --user disable --now cyclone2-share-screenshot.service >/dev/null 2>&1 || true
  rm -f "${TARGET_HOME}/.local/bin/cyclone2-share-screenshot"
  rm -f "${TARGET_HOME}/.config/systemd/user/cyclone2-share-screenshot.service"
fi

echo "Removed. Reboot to drop the USB quirk from the running kernel."
