#!/bin/sh
# Installs the Jarvis client b5557. With `--guide`, on a Mac, the one with the Guide.
# Everything is in functions, called on the last line: a script that arrives cut does nothing.
set -eu

fail() {
  printf 'Not installed: %s\n' "$1" >&2
  exit 1
}

digest() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum <"$1" | cut -d ' ' -f 1
  else
    shasum -a 256 <"$1" | cut -d ' ' -f 1
  fi
}

find_target() {
  case "$(uname -s):$(uname -m)" in
    Linux:x86_64 | Linux:amd64) target=x86_64-unknown-linux-musl ;;
    Linux:aarch64 | Linux:arm64) fail 'there are no new Jarvis builds for Linux on ARM64 for now.' ;;
    Darwin:arm64) target=aarch64-apple-darwin ;;
    Darwin:x86_64)
      # A terminal that runs under Rosetta calls a Mac with Apple silicon an Intel one.
      [ "$(sysctl -n sysctl.proc_translated 2>/dev/null)" = 1 ] ||
        fail 'there are no new Jarvis builds for Macs with an Intel processor for now.'
      target=aarch64-apple-darwin
      ;;
    MINGW* | MSYS* | CYGWIN*)
      fail 'on Windows, copy the command for Windows from CLI & ACP on Jarvis Web and run it in PowerShell.'
      ;;
    *) fail 'Jarvis needs Linux on x64 or a Mac with Apple silicon.' ;;
  esac
  case "${guide}:${target}" in
    :*) ;;
    -guide:aarch64-apple-darwin) target=${target}-guide ;;
    *) fail 'the Guide needs a Mac with Apple silicon. Without --guide this installs Jarvis alone.' ;;
  esac
  expected=
  case "${target}" in
    x86_64-unknown-linux-musl) expected=c5fffef015c1f0581ae079543be1ec44ce801e9afb281fce052ba1a5326721b0 ;;
    aarch64-apple-darwin) expected=b44d151bd73c9d579bec0fd66713b2c242b18f100fb7f9bf8af9c7396618ebc1 ;;
    aarch64-apple-darwin-guide) expected=6de0aade8394e532c368ce0ff8e06a2b0715ac90e7b1f9f84ab726c26ed7bbb8 ;;
    *) ;;
  esac
  [ -n "${expected}" ] || fail 'this build of Jarvis has no Guide.'
}

download() {
  code=0
  if command -v curl >/dev/null 2>&1; then
    curl --disable -fsSL --proto '=https' --connect-timeout 15 --speed-limit 1 --speed-time 60 \
      --retry 2 -o "$2" "$1" || code=$?
  elif command -v wget >/dev/null 2>&1; then
    # Without limits it waits 15 minutes for a dead line, 20 times. Its codes: 3 for the disk, 8 for an
    # answer of the site.
    wget -q -T 60 -t 3 -O "$2" "$1" || code=$?
    case "${code}" in 3) code=23 ;; 8) code=22 ;; *) ;; esac
  else
    fail 'it takes curl or wget to download Jarvis. Install one of them, then run the command again.'
  fi
  case "${code}" in
    0) ;;
    22) fail 'the site gave no file. Try again in a few minutes.' ;;
    23) fail "there is no room for the download in ${bin}, or it cannot be written." ;;
    *) fail 'the download did not work. Check your connection, then run the command again.' ;;
  esac
}

# Not over a program that this did not put there. Its name is given to the user as a command to copy.
check_ours() {
  if [ -L "${receipt}" ] || [ -d "${receipt}" ]; then
    fail "${receipt} is a link or a folder. Delete it, then run the command again."
  fi
  if [ -L "${dest}" ]; then
    fail "${dest} is a link that this did not make. Delete it, then run the command again."
  fi
  old=
  [ -e "${dest}" ] || return 0
  if [ -f "${dest}" ] && [ -f "${receipt}" ]; then
    old=$(digest "${dest}")
    if grep -Fxq "${old}" "${receipt}"; then return 0; fi
  fi
  fail "${dest} is damaged or another program. Move it away, then run the command again:
  mv ~/.local/bin/jarvis ~/.local/bin/jarvis.old"
}

clean() {
  [ -z "${work}" ] || rm -rf "${work}"
  [ -e "${dest}" ] || rm -f "${lock}"
}

place() {
  mkdir -p "${bin}" 2>/dev/null || fail "the folder ${bin} cannot be made."
  work=
  trap clean EXIT
  trap 'exit 129' HUP
  trap 'exit 130' INT
  trap 'exit 143' TERM
  if command -v flock >/dev/null 2>&1; then
    # A Jarvis that is open can be at its own update.
    { exec 9>"${lock}"; } 2>/dev/null || fail "nothing can be written in ${bin}."
    flock -n 9 || { sleep 5 && flock -n 9; } ||
      fail 'an open Jarvis is updating itself right now. Run the command again in a minute.'
  fi
  check_ours
  if [ "${old}" = "${expected}" ]; then
    said="Jarvis $("${dest}" --version | cut -d ' ' -f 2) is installed already."
    return 0
  fi
  work=$(mktemp -d "${bin}/.jarvis.XXXXXXXX" 2>/dev/null) || fail "nothing can be written in ${bin}."
  echo 'Downloading Jarvis...'
  download "https://github.com/NecturaLabs/app-updates/releases/download/jarvis-build-5557/jarvis-${target}" "${work}/jarvis"
  [ "$(digest "${work}/jarvis")" = "${expected}" ] ||
    fail 'the download is damaged or not the file that belongs here. Run the command again.'
  chmod 700 "${work}/jarvis"
  build=$("${work}/jarvis" --version | cut -d ' ' -f 2) || build=
  [ -n "${build}" ] || fail "the program does not start on this computer. Programs may not be allowed to run in ${bin}."
  # Settings that cannot be read are told at the first start.
  settings=$("${work}/jarvis" --agent server 2>/dev/null) || settings=
  case "${settings}" in
    *'"source":"none"'*) "${work}/jarvis" server 'https://jarvis-api.necturalabs.com' >/dev/null ;;
    *) ;;
  esac
  said="Installed Jarvis ${build}."
  if [ -n "${old}" ]; then
    was=$("${dest}" --version 2>/dev/null | cut -d ' ' -f 2) || was=
    # With the Guide or without it, one build has two programs.
    if [ "${was}" = "${build}" ]; then
      said="Replaced the program of Jarvis ${build}."
    else
      said="Updated Jarvis from ${was:-another build} to ${build}."
    fi
    said="${said} A Jarvis that is open keeps the old one until you close it."
    # It starts its own program again for a preview, and finds it here. A later start deletes this.
    if [ "$(uname -s)" = Linux ]; then
      ln "${dest}" "${bin}/.jarvis-previous-${old}" 2>/dev/null || true
    fi
  fi
  printf '%s\n' "${expected}" >"${work}/receipt"
  {
    if [ -n "${old}" ]; then printf '%s\n' "${old}"; fi
    printf '%s\n' "${expected}"
  } >"${work}/pending"
  mv -f "${work}/pending" "${receipt}"
  mv -f "${work}/jarvis" "${dest}"
  mv -f "${work}/receipt" "${receipt}"
}

say_the_next_step() {
  echo "${said}"
  found=$(command -v jarvis || true)
  # The PATH can write the same folder in another way than HOME does.
  if [ "${found}" -ef "${dest}" ]; then
    echo 'Run jarvis in your project folder.'
    return 0
  fi
  # The words for the user hold ~ and $HOME as they type them.
  # shellcheck disable=SC2016,SC2088
  case "${found}" in
    '')
      line='export PATH="$HOME/.local/bin:$PATH"'
      case "${SHELL:-}" in
        */fish) line='fish_add_path ~/.local/bin' ;;
        */zsh) line="echo '${line}' >> ~/.zshrc" ;;
        */bash) line="echo '${line}' >> ~/$([ "$(uname -s)" = Darwin ] && echo .bash_profile || echo .bashrc)" ;;
        *) line="echo '${line}' >> ~/.profile" ;;
      esac
      echo 'Your shell does not look in ~/.local/bin yet. Run this once:'
      ;;
    *)
      echo "Another jarvis is on your PATH: ${found} comes first."
      echo 'Remove that one, or put ~/.local/bin before it in your PATH.'
      return 0
      ;;
  esac
  printf '  %s\n' "${line}"
  echo 'Then open a new terminal in your project folder and run jarvis.'
}

main() {
  umask 077
  case "$*" in
    '') guide= ;;
    --guide) guide=-guide ;;
    *) fail "it knows only --guide, not $*." ;;
  esac
  case "${HOME:-}" in
    /*) ;;
    *) fail 'HOME must be the full path of your home folder.' ;;
  esac
  if [ "$(id -u)" = 0 ] && [ "${SUDO_USER:-root}" != root ]; then
    fail 'Jarvis goes into your own home folder. Run the same command without sudo.'
  fi
  bin="${HOME}/.local/bin"
  dest="${bin}/jarvis"
  receipt="${bin}/.jarvis.sha256"
  lock="${bin}/.jarvis-update.lock"
  find_target
  place
  say_the_next_step
}

main "$@"
