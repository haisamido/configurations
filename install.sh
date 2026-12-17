#!/bin/bash

# Official location, so formulae install from bottles. Same as brew shellenv sets
HOMEBREW_PREFIX=/opt/homebrew

# Don't stop to ask "Do you want to proceed with the installation? [y/n]"
export HOMEBREW_NO_ASK=1

# Apple Silicon only (Intel's /usr/local is shared with non-Homebrew software)
if [[ "$(uname -m)" != arm64 ]]; then
  echo "This script supports Apple Silicon Macs only"
  exit 1
fi

# Use this brew even if another one is first on PATH
if [[ ! -x "${HOMEBREW_PREFIX}/bin/brew" ]]; then
  echo "Homebrew isn't installed in ${HOMEBREW_PREFIX}. Install it first (README, step 1)"
  exit 1
fi

eval "$("${HOMEBREW_PREFIX}/bin/brew" shellenv)"

# Tap to click (takes effect after logging out and back in)
defaults write com.apple.AppleMultitouchTrackpad Clicking -bool true

# Keep the Mac awake until this script exits
caffeinate -is -w $$ &

# Prepare development and ssh area
mkdir -p "${HOME}/development/"
mkdir -p "${HOME}/.ssh" && chmod 700 "${HOME}/.ssh"

# Checking the admin group doesn't invoke sudo, so it never prompts or logs a failed attempt
if dseditgroup -o checkmember -m "${USER}" admin > /dev/null 2>&1; then
  HAS_ADMIN=true
else
  HAS_ADMIN=false
  echo "${USER} is not an administrator, apps (casks) will be skipped"
fi

# Homebrew needs the Command Line Tools
if ! xcode-select -p > /dev/null 2>&1; then
  echo "Command Line Tools not found. Starting the installer, re-run this script when it finishes."
  xcode-select --install
  exit 1
fi

# brew won't run as root, so every file in the prefix must be ours. Scanning the whole
# prefix takes a couple of seconds, so it runs only before brew changes anything
check_homebrew_owner() {
  local not_owned
  not_owned="$(find "${HOMEBREW_PREFIX}" ! -user "${USER}" -print -quit 2>/dev/null)"
  if [[ -n "${not_owned}" ]]; then
    echo "${HOMEBREW_PREFIX} isn't fully owned by ${USER} (e.g. ${not_owned})."
    echo "With admin rights (yours or IT's), fix it with:"
    echo "  sudo chown -R ${USER}:admin ${HOMEBREW_PREFIX}"
    exit 1
  fi
}

update_formulae() {
  check_homebrew_owner
  brew update
  brew upgrade --formula
  brew cleanup
}

work_formulae() {
  brew install act \
    actionlint \
    age \
    amazon-ecs-cli \
    ansible \
    argocd \
    autoconf \
    aws-c-auth \
    aws-c-cal \
    aws-c-common \
    aws-c-compression \
    aws-c-event-stream \
    aws-c-http \
    aws-c-io \
    aws-c-mqtt \
    aws-c-s3 \
    aws-c-sdkutils \
    aws-checksums \
    aws-sam-cli \
    aws-shell \
    aws-vault \
    awscli \
    awslogs \
    bash \
    bash-completion@2 \
    bat \
    cask \
    cmake \
    colima \
    colordiff \
    coreutils \
    cosign \
    couchdb \
    cppcheck \
    cspice \
    curl \
    diffoci \
    direnv \
    dive \
    docker-compose \
    docker \
    docker-squash \
    docutils \
    dos2unix \
    duckdb \
    emscripten \
    espeak-ng \
    exiftool \
    eza \
    fd \
    ffmpeg \
    flux \
    fzf \
    gawk \
    gcc \
    gh \
    git \
    git-delta \
    gitlab-ci-local \
    gnu-getopt \
    gnu-sed \
    gnu-tar \
    gnupg \
    gnuplot \
    go \
    go-md2man \
    go-task \
    gradle \
    granted \
    graphviz \
    grep \
    grype \
    hadolint \
    helm \
    helmfile \
    hiredis \
    htop \
    iftop \
    ipython \
    jansson \
    javacc \
    jq \
    jupyter-r \
    jupytext \
    k3sup \
    derailed/k9s/k9s \
    kionsoftware/tap/kion-cli \
    kind \
    kompose \
    kubeconform \
    kubectl \
    kubectx \
    kustomize \
    lazydocker \
    libfido2 \
    links \
    lynx \
    make \
    maven \
    memcached \
    midnight-commander \
    minikube \
    nano \
    ncdu \
    netcat \
    nmap \
    nvm \
    octave \
    ollama \
    opencode \
    openjdk@21 \
    openmotif \
    openvpn \
    pandoc \
    p11-kit \
    p7zip \
    parallel \
    peco \
    perl \
    pgcli \
    pidof \
    pigz \
    pipx \
    podman \
    podman-compose \
    poppler \
    postgresql \
    pre-commit \
    pyqt \
    pyqt@5 \
    python \
    python-matplotlib \
    qemu \
    qt \
    r \
    rclone \
    redis \
    ripgrep \
    rpm2cpio \
    rsync \
    ruby \
    rust \
    s3cmd \
    scrcpy \
    shellcheck \
    shfmt \
    skopeo \
    sops \
    speedtest-cli \
    stern \
    swig \
    syft \
    tcpdump \
    hashicorp/tap/terraform \
    terraform-docs \
    terragrunt \
    tig \
    tmux \
    trivy \
    uv \
    watch \
    wget \
    wxwidgets \
    wxwidgets@3.2 \
    xcodes \
    xerces-c \
    xq \
    yamllint \
    yq \
    zstd \
    zsync
}

# Homebrew can record a cask as installed after its app was deleted (or a .pkg step failed),
# and then `brew install` skips it. For every installed cask whose .app artifact is missing from
# /Applications and ~/Applications, reinstall it. Pkg-only casks have no .app to check, so they're skipped
repair_casks() {
  local cask app
  local -a broken=()
  [[ -z "$(brew list --cask)" ]] && return 0
  command -v jq > /dev/null 2>&1 || brew install jq
  while IFS=' ' read -r cask app; do
    # An app folder with no Contents/Info.plist is an empty shell (macOS calls it damaged), so it's broken too
    if [[ ! -f "/Applications/${app}/Contents/Info.plist" && ! -f "${HOME}/Applications/${app}/Contents/Info.plist" ]]; then
      echo
      echo "${cask}: ${app} is missing, will reinstall ${cask}"
      broken+=("${cask}")
    fi
  done < <(brew info --cask --json=v2 $(brew list --cask) 2>/dev/null \
    | jq -r '.casks[] | .token as $t | (.artifacts // [])[] | (.app // [])[]
        | select(type == "string" and (contains("/") | not)) | "\($t) \(.)"')
  if (( ${#broken[@]} )); then
    for cask in $(printf '%s\n' "${broken[@]}" | sort -u); do
      brew reinstall --cask "${cask}"
    done
  fi
}

work_casks() {
  repair_casks
  brew install --cask \
    appcleaner \
    blender \
    box-drive \
    box-tools \
    brave-browser \
    claude-code \
    dbeaver-community \
    docker-desktop \
    eclipse-ide \
    freecad \
    gimp \
    github \
    headlamp \
    inkscape \
    kiro-cli \
    lens \
    ollama-app \
    pgadmin4 \
    podman-desktop \
    postgres-app \
    processing \
    quarto \
    r-app \
    rstudio \
    session-manager-plugin \
    sublime-text \
    tigervnc \
    utm \
    vagrant \
    virtualbox \
    visual-studio-code \
    vlc \
    xquartz
}

# Casks go to /Applications, which only admins can write to, and .pkg casks call sudo.
# Ask for the password (or PIN) only here, once per run, and keep it cached so brew's own
# sudo calls don't stop and ask again
can_install_casks() {
  if [[ "${HAS_ADMIN}" != true ]]; then
    echo "Skipping apps: installing into /Applications needs admin"
    return 1
  fi
  # Already asked this run: don't ask again
  case "${SUDO_READY}" in
    true) return 0 ;;
    false) echo "Skipping apps"; return 1 ;;
  esac
  echo "Installing apps next. Some use .pkg installers that need sudo, so enter your"
  echo "password or smart-card PIN once. It stays cached until this script finishes."
  if ! sudo -v; then
    SUDO_READY=false
    echo "sudo failed (wrong password, cancelled, or admin expired). Skipping apps"
    return 1
  fi
  SUDO_READY=true
  while kill -0 $$ 2>/dev/null; do sudo -n true; sleep 60; done > /dev/null 2>&1 &
}

# Apps that update themselves (VS Code, browsers) are left to their own updaters
update_casks() {
  check_homebrew_owner
  can_install_casks || return 0
  brew update
  repair_casks
  brew upgrade --cask
  brew cleanup
}

# Both together, with the ownership scan and brew update run once
update() {
  check_homebrew_owner
  brew update
  brew upgrade --formula
  if can_install_casks; then
    repair_casks
    brew upgrade --cask
  fi
  brew cleanup
}

# Inuvika OVD Enterprise Desktop Client isn't in Homebrew. Its .pkg also installs root
# helpers for USB, webcam, sound, scanner and folder redirection, so it needs sudo
INUVIKA_URL='https://files.inuvika.com/t/ovd/edc-macos-universal:latest'
INUVIKA_SIGNER='Developer ID Installer: Inuvika Inc. (39W2356835)'
INUVIKA_APP='/Applications/Inuvika OVD Enterprise Desktop Client.app'
install_inuvika() {
  # The download's file name carries the version (Inuvika-OVD-26.10.0.845-...pkg), so compare
  # it with the installed app before downloading anything or asking for the password
  local latest installed=""
  latest="$(curl -fsSIL "${INUVIKA_URL}" | tr -d '\r' | sed -n 's/.*filename="Inuvika-OVD-\([0-9.]*\)-.*/\1/p' | tail -1)"
  if [[ -f "${INUVIKA_APP}/Contents/Info.plist" ]]; then
    installed="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "${INUVIKA_APP}/Contents/Info.plist")"
  fi
  if [[ -n "${latest}" && "${latest}" == "${installed}" ]]; then
    echo "Inuvika OVD client ${installed} is already the latest version"
    return 0
  fi
  echo "Inuvika OVD client: installed ${installed:-none}, latest ${latest:-unknown}"

  can_install_casks || return 0
  local tmp pkg
  tmp="$(mktemp -d)"
  pkg="${tmp}/inuvika.pkg"
  echo "Downloading the Inuvika OVD Enterprise Desktop Client"
  if ! curl -fsSL -o "${pkg}" "${INUVIKA_URL}"; then
    echo "Download failed"
    rm -rf "${tmp}"
    return 1
  fi
  # Only install it if Inuvika signed it
  if ! pkgutil --check-signature "${pkg}" | grep -qF "${INUVIKA_SIGNER}"; then
    echo "${pkg} isn't signed by ${INUVIKA_SIGNER}, not installing it"
    rm -rf "${tmp}"
    return 1
  fi
  sudo installer -pkg "${pkg}" -target /
  rm -rf "${tmp}"
}

# Background services started with `brew services start` (per-user LaunchAgents, no sudo).
# Not installed ones are skipped. Colima is left out: it starts a VM, so run it by hand
SERVICES=(
  ollama
  postgresql@18
  redis
  memcached
  couchdb
)

start_services() {
  local svc failed=false
  for svc in "${SERVICES[@]}"; do
    if ! brew list --formula "${svc}" > /dev/null 2>&1; then
      echo "${svc} isn't installed, skipping"
      continue
    fi
    echo "Starting ${svc}"
    if ! brew services start "${svc}"; then
      echo "Failed to start ${svc}"
      failed=true
    fi
  done
  [[ "${failed}" == false ]]
}

work() {
  check_homebrew_owner
  work_formulae
  can_install_casks && work_casks
}

home() {
  work

  brew install fluid-synth \
    lilypond

  can_install_casks || return 0

  brew install --cask \
    ableton-live-suite \
    android-platform-tools \
    arduino-ide \
    audacity \
    firefox \
    google-chrome \
    lmms \
    openscad \
    reaper \
    steam

  # These use .pkg installers
  brew install --cask \
    adobe-acrobat-reader \
    google-drive \
    surge-xt
}

# Snapshot of what's installed, written next to this script, so the repo always matches the Mac.
# Rewritten through a temp file so a failed brew call can't leave it half-written
update_brew_installs() {
  local out tmp
  out="$(cd "$(dirname "$0")" && pwd)/brew_installs.txt"
  tmp="$(mktemp)"
  cat > "${tmp}" <<'HEADER'
# Generated from the repo root with:
#   f=brew_installs.txt
#   cat > "$f" <<'EOF'   # writes this header, up to the closing EOF
#   echo "# formulae" >> "$f"
#   brew leaves --installed-on-request | sort >> "$f"
#   printf '\n# casks\n' >> "$f"
#   brew list --cask | sort >> "$f"

HEADER
  # Each line has its own redirection, as in the README header
  echo "# formulae" >> "${tmp}"
  brew leaves --installed-on-request | sort >> "${tmp}"
  printf '\n# casks\n' >> "${tmp}"
  brew list --cask | sort >> "${tmp}"
  chmod 644 "${tmp}"
  mv "${tmp}" "${out}"
  echo "Updated ${out}"
}

echo "Select action:"
echo "  1) Install work (formulae, then casks)"
echo "  2) Install work formulae only"
echo "  3) Install work casks only"
echo "  4) Install home (formulae, then casks)"
echo "  5) update (formulae, then casks)"
echo "  6) update formulae only"
echo "  7) update casks only"
echo "  8) Install Inuvika OVD client (not in Homebrew)"
echo "  9) Start services (ollama, postgresql, redis, memcached, couchdb)"
read -r -p "Choice [1/2/3/4/5/6/7/8/9]: " choice

case "${choice}" in
  1) echo; echo "Selected 1) Install work (formulae, then casks)" ;;
  2) echo; echo "Selected 2) Install work formulae only" ;;
  3) echo; echo "Selected 3) Install work casks only" ;;
  4) echo; echo "Selected 4) Install home (formulae, then casks)" ;;
  5) echo; echo "Selected 5) update (formulae, then casks)" ;;
  6) echo; echo "Selected 6) update formulae only" ;;
  7) echo; echo "Selected 7) update casks only" ;;
  8) echo; echo "Selected 8) Install Inuvika OVD client (not in Homebrew)" ;;
  9) echo; echo "Selected 9) Start services" ;;
esac

case "${choice}" in
  1) work ;;
  2) check_homebrew_owner; work_formulae ;;
  3) check_homebrew_owner; can_install_casks && work_casks ;;
  4)
    read -r -p "Are you sure you want to install home packages? [y/N]: " confirm
    if [[ "${confirm}" =~ ^[Yy]$ ]]; then
      home
    else
      echo "Aborted."
      exit 0
    fi
    ;;
  5) update ;;
  6) update_formulae ;;
  7) update_casks ;;
  8) install_inuvika ;;
  9) start_services ;;
  *) echo "Invalid choice"; exit 1 ;;
esac

# Only the install and update choices change what's installed
case "${choice}" in
  1|2|3|4|5|6|7) update_brew_installs ;;
esac
