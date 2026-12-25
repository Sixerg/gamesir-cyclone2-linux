#!/usr/bin/env bash
# Install the GameSir Cyclone 2 Linux fixes.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
QUIRK_IDS='3537:0575:r,3537:100b:r'
QUIRK_PARAM='usbcore.quirks='
TARGET_USER=${SUDO_USER:-${USER}}
TARGET_HOME=$(getent passwd "${TARGET_USER}" | cut -d: -f6)

need_root() {
  if [[ ${EUID} -ne 0 ]]; then
    exec sudo -E "$0" "$@"
  fi
}

have() { command -v "$1" >/dev/null 2>&1; }

merge_quirks() {
  local current=$1
  local merged=${current}
  if [[ -z ${merged} ]]; then
    printf '%s\n' "${QUIRK_IDS}"
    return
  fi
  [[ ${merged} == *3537:0575:r* ]] || merged="${merged},3537:0575:r"
  [[ ${merged} == *3537:100b:r* ]] || merged="${merged},3537:100b:r"
  printf '%s\n' "${merged}"
}

cmdline_with_quirk() {
  local line=$1
  local existing merged
  if [[ ${line} =~ usbcore\.quirks=([^[:space:]]+) ]]; then
    existing=${BASH_REMATCH[1]}
    merged=$(merge_quirks "${existing}")
    printf '%s\n' "${line//usbcore.quirks=${existing}/usbcore.quirks=${merged}}"
  else
    printf '%s usbcore.quirks=%s\n' "${line}" "${QUIRK_IDS}"
  fi
}

persist_cmdline_file() {
  local file=$1
  [[ -f ${file} ]] || return 0
  local current updated
  current=$(tr '\n' ' ' < "${file}" | sed 's/[[:space:]]*$//')
  updated=$(cmdline_with_quirk "${current}")
  if [[ ${current} != "${updated}" ]]; then
    printf '%s\n' "${updated}" > "${file}"
    echo "Updated ${file}"
  else
    echo "Quirk already present in ${file}"
  fi
}

persist_grub() {
  local file=/etc/default/grub
  [[ -f ${file} ]] || return 0
  local current updated
  current=$(grep -E '^GRUB_CMDLINE_LINUX_DEFAULT=' "${file}" | head -1 || true)
  if [[ -z ${current} ]]; then
    echo 'GRUB_CMDLINE_LINUX_DEFAULT="usbcore.quirks='"${QUIRK_IDS}"'"' >> "${file}"
    echo "Added GRUB_CMDLINE_LINUX_DEFAULT in ${file}"
  else
    local value
    value=$(sed -E 's/^GRUB_CMDLINE_LINUX_DEFAULT="(.*)"/\1/' <<< "${current}")
    updated=$(cmdline_with_quirk "${value}")
    if [[ ${value} != "${updated}" ]]; then
      sed -i -E "s|^GRUB_CMDLINE_LINUX_DEFAULT=.*|GRUB_CMDLINE_LINUX_DEFAULT=\"${updated}\"|" "${file}"
      echo "Updated ${file}"
    else
      echo "Quirk already present in ${file}"
    fi
  fi
  if have grub-mkconfig; then
    if [[ -d /boot/grub ]]; then
      grub-mkconfig -o /boot/grub/grub.cfg >/dev/null
      echo "Regenerated /boot/grub/grub.cfg"
    elif [[ -d /boot/grub2 ]]; then
      grub-mkconfig -o /boot/grub2/grub.cfg >/dev/null
      echo "Regenerated /boot/grub2/grub.cfg"
    fi
  elif have update-grub; then
    update-grub >/dev/null
    echo "Ran update-grub"
  fi
}

persist_systemd_boot() {
  local entry
  shopt -s nullglob
  for entry in /boot/loader/entries/*.conf /boot/efi/loader/entries/*.conf /efi/loader/entries/*.conf; do
    local current updated
    current=$(grep -E '^[[:space:]]*options ' "${entry}" | head -1 || true)
    [[ -n ${current} ]] || continue
    updated=$(cmdline_with_quirk "${current#*options }")
    if [[ ${current#*options } != "${updated}" ]]; then
      sed -i -E "s|^[[:space:]]*options .*|options ${updated}|" "${entry}"
      echo "Updated ${entry}"
    else
      echo "Quirk already present in ${entry}"
    fi
  done
  shopt -u nullglob
}

persist_limine() {
  local conf
  for conf in /boot/limine.conf /boot/EFI/BOOT/limine.conf /boot/EFI/limine/limine.conf /efi/limine.conf; do
    [[ -f ${conf} ]] || continue
    if grep -q 'usbcore.quirks=.*3537:0575:r' "${conf}"; then
      echo "Quirk already present in ${conf}"
      continue
    fi
    cp -a "${conf}" "${conf}.bak-cyclone2"
    local tmp
    tmp=$(mktemp)
    while IFS= read -r line || [[ -n ${line} ]]; do
      if [[ ${line} =~ ^[[:space:]]*cmdline: ]]; then
        local prefix=${line%%cmdline:*}
        local value=${line#*cmdline:}
        value=${value# }
        printf '%scmdline: %s\n' "${prefix}" "$(cmdline_with_quirk "${value}")"
      else
        printf '%s\n' "${line}"
      fi
    done < "${conf}" > "${tmp}"
    cat "${tmp}" > "${conf}"
    rm -f "${tmp}"
    echo "Updated ${conf}"
  done
}

apply_runtime_quirk() {
  local current merged
  current=$(cat /sys/module/usbcore/parameters/quirks 2>/dev/null || true)
  merged=$(merge_quirks "${current}")
  printf '%s\n' "${merged}" > /sys/module/usbcore/parameters/quirks
  echo "Runtime USB quirk: $(cat /sys/module/usbcore/parameters/quirks)"
}

install_system_files() {
  install -Dm644 "${ROOT}/files/70-gamesir-cyclone2.rules" /etc/udev/rules.d/70-gamesir-cyclone2.rules
  install -Dm644 "${ROOT}/files/xpad.conf" /etc/modules-load.d/xpad.conf
  udevadm control --reload-rules || true
  modprobe xpad || true
  echo "Installed udev rule and xpad boot module"
}

install_user_service() {
  if [[ -z ${TARGET_HOME} || ! -d ${TARGET_HOME} ]]; then
    echo "Could not find a home directory for ${TARGET_USER}; skipped the screenshot service."
    return 0
  fi
  install -d -o "${TARGET_USER}" -g "${TARGET_USER}" "${TARGET_HOME}/.local/bin"
  install -d -o "${TARGET_USER}" -g "${TARGET_USER}" "${TARGET_HOME}/.config/systemd/user"
  install -m755 -o "${TARGET_USER}" -g "${TARGET_USER}" \
    "${ROOT}/files/cyclone2-share-screenshot" \
    "${TARGET_HOME}/.local/bin/cyclone2-share-screenshot"
  install -m644 -o "${TARGET_USER}" -g "${TARGET_USER}" \
    "${ROOT}/files/cyclone2-share-screenshot.service" \
    "${TARGET_HOME}/.config/systemd/user/cyclone2-share-screenshot.service"

  if have systemctl; then
    sudo -u "${TARGET_USER}" XDG_RUNTIME_DIR="/run/user/$(id -u "${TARGET_USER}")" \
      systemctl --user daemon-reload || true
    sudo -u "${TARGET_USER}" XDG_RUNTIME_DIR="/run/user/$(id -u "${TARGET_USER}")" \
      systemctl --user enable --now cyclone2-share-screenshot.service || true
  fi
  echo "Installed the share-button screenshot service for ${TARGET_USER}"
}

need_root "$@"

echo "Installing GameSir Cyclone 2 Linux fixes"
echo

apply_runtime_quirk
persist_cmdline_file /etc/kernel/cmdline
persist_grub
persist_systemd_boot
persist_limine
install_system_files
install_user_service

echo
echo "Install finished."
echo "1. Reboot so the USB quirk is loaded from the boot command line."
echo "2. After reboot, unplug the 2.4 GHz dongle, wait a second, and plug it back in."
echo "3. Check with: lsusb | grep -E '3537|054c'"
echo "   Xbox mode looks like 3537:100b. PS4 fallback looks like 054c:09cc."
echo
echo "The share-button screenshot currently captures the focused monitor on KDE Plasma."
echo "Other desktops are documented in README.md."
