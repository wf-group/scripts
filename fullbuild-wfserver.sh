#!/usr/bin/env bash
### ### ### ### ### ### ###
###
### wfserver (wfview version 3) full build script
###
### wfserver is the headless/console server component of wfview. It shares
### wfview's source tree but is built from wfserver.pro and has no graphical
### user interface, so its dependencies are a subset of wfview's.
###
### TO USE:
###  1. Download this file to ~/Downloads
###  2. Open a terminal
###  3. Type these commands (without the $)
###  $ cd ~/Downloads
###  $ chmod +x fullbuild-wfserver.sh
###  $ ./fullbuild-wfserver.sh
###
### Optional: specify a branch (or tag) as the first argument:
###  $ ./fullbuild-wfserver.sh some-branch-name
###
### Supported: Debian-based systems with apt and Qt 6, for example
### Ubuntu 24.04 / 26.04, current Linux Mint, Debian 12 / 13,
### and Ubuntu or Raspberry Pi OS on a Raspberry Pi (arm64).
###
### ### ### ### ### ### ###

REPO_URL="https://github.com/wf-group/wfview.git"
LOG=/tmp/build-wfserver.log

# Make "cmd | tee" report the failure of cmd, not of tee.
set -o pipefail

branch="unset"
if (($# < 1))
then
    branch="main"
else
    branch=$1
fi

### ### ### Helpers ### ### ###

say()  { echo "$@"; }
warn() { echo "WARNING: $*" >&2; }
die()  { echo "ERROR: $*" >&2; exit 1; }

# Write to the screen and the log.
log() { echo "$@" | tee -a "$LOG"; }

# Start a fresh log. Fall back to a private file if /tmp/build-wfserver.log
# belongs to another user.
if ! : > "$LOG" 2>/dev/null; then
    LOG=$(mktemp /tmp/wfserver-build-XXXXXX.log) || die "Could not create a log file in /tmp."
fi

# Stop the whole script on control-c. Without this, pressing control-c at
# a "[sudo] password" prompt only makes that one sudo command fail (sudo
# catches the keypress itself), and the script carries on to the next step.
trap 'echo; echo "Cancelled (control-c). Nothing further was done."; exit 130' INT

# Ask for the sudo password up front, so a cancelled or wrong password
# stops the script cleanly instead of failing step after step.
get_sudo() {
    echo "sudo is needed to $1."
    if ! sudo -v; then
        echo
        die "sudo was cancelled or the password was not accepted. Nothing further was done."
    fi
}

# Offer to upload the log to termbin and exit.
fail_with_log() {
    echo
    echo "$1"
    echo "Please consider posting the error(s) to https://forum.wfview.org/"
    echo "The error text was logged to $LOG"
    if command -v nc >/dev/null 2>&1; then
        read -p "Press enter to send the log to termbin (recommended). Press control-c to cancel."
        echo "Stand by, sending log to termbin: "
        nc termbin.com 9999 < "$LOG"
        echo "Please provide that URL to the wfview team."
    else
        echo "The 'nc' (netcat) command is not installed, so the log cannot be sent to termbin."
        echo "Please attach $LOG to your forum post instead."
    fi
    exit 1
}

### ### ### System checks ### ### ###

if ! command -v apt-get >/dev/null 2>&1 || ! command -v dpkg >/dev/null 2>&1; then
    die "This script needs a Debian-based system with apt (Ubuntu, Mint, Debian, Raspberry Pi OS)."
fi

if [[ $EUID -eq 0 ]]; then
    warn "You are running this script as root. Please run it as your normal user;"
    warn "it will use sudo when root access is needed."
    read -p "Press enter to continue anyway, or control-c to stop. "
fi

OS_NAME="unknown"
if [[ -r /etc/os-release ]]; then
    OS_NAME=$(. /etc/os-release; echo "${PRETTY_NAME:-$NAME $VERSION_ID}")
fi
ARCH=$(dpkg --print-architecture)

PI_MODEL=""
for f in /proc/device-tree/model /sys/firmware/devicetree/base/model; do
    if [[ -r $f ]]; then
        PI_MODEL=$(tr -d '\0' < "$f")
        break
    fi
done
[[ $PI_MODEL == *"Raspberry Pi"* ]] || PI_MODEL=""

### ### ### Memory and CPU: choose how many build jobs to run ### ### ###
#
# Each compiler job for wfserver can use well over 1 GB of RAM, so on
# small machines (such as a Raspberry Pi) we limit the job count by
# memory as well as by CPU cores.

total_ram_mb=$(free -m | awk '/^Mem:/ {print $2}')
total_swap_mb=$(free -m | awk '/^Swap:/ {print $2}')
ram_threshold=4096
mb_per_job=1536

if (( total_ram_mb < ram_threshold )); then
    NCORES=1
    echo "Low-RAM machine (${total_ram_mb} MB)."
else
    num_cores=$(nproc)
    NCORES=$(( (num_cores + 1) / 2 ))
    echo "Total CPU cores detected: ${num_cores}"
    ram_jobs=$(( total_ram_mb / mb_per_job ))
    (( ram_jobs < 1 )) && ram_jobs=1
    if (( NCORES > ram_jobs )); then
        echo "Limiting build jobs to ${ram_jobs} because of available RAM (${total_ram_mb} MB)."
        NCORES=$ram_jobs
    fi
fi
(( NCORES < 1 )) && NCORES=1

if (( total_ram_mb < 2048 && total_swap_mb < 1024 )); then
    warn "This machine has less than 2 GB of RAM and little swap space."
    warn "The build may fail with an 'out of memory' or 'killed' error."
    warn "Adding a swap file of 2 GB or more is recommended before building."
fi

echo "Using ${NCORES} core(s) for the build step."
echo "Using source code branch $branch"
echo "System: $OS_NAME ($ARCH)${PI_MODEL:+ on $PI_MODEL}"
echo ""
echo "This script will download dependencies, build, and install wfserver, "
echo "the headless (no graphical interface) server component of wfview. "
echo "It is designed for debian-based systems and "
echo "makes use of the apt command to satisfy dependencies. "
echo "wfview version 3 requires Qt 6."
echo
echo "If it has been a while since this script was downloaded,"
echo "or if there are build errors, please use this command to"
echo "download a newer version of this script:"
echo
echo "wget https://gitlab.com/eliggett/scripts/-/raw/master/fullbuild-wfserver.sh?inline=false -O fullbuild-wfserver.sh; chmod 755 fullbuild-wfserver.sh"
echo
echo "The 'sudo' command is used to run some commands as root."
echo "It (the sudo command) will ask for your password during this process."
echo "You should look at the source of this script if you have any doubts."
echo

{
    echo "wfserver build log"
    echo "date: $(date)"
    echo "system: $OS_NAME ($ARCH)${PI_MODEL:+ on $PI_MODEL}"
    echo "kernel: $(uname -r)"
    echo "ram: ${total_ram_mb} MB, swap: ${total_swap_mb} MB, cores: $(nproc), jobs: ${NCORES}"
    echo "branch: $branch"
} >> "$LOG"

### ### ### Package name resolution ### ### ###
#
# Package names drift between releases (for example, the "t64" rename
# in Ubuntu 24.04, or a soname bump such as librtaudio6 -> librtaudio7).
# To cope with this, every dependency is described by a list of
# candidates. A candidate is either:
#   - an exact package name, or
#   - "~REGEX": an extended regular expression matched against every
#     package name apt knows about. The highest matching name (by
#     version sort) that apt can install is used.
# The first candidate that apt can install wins.
#
# Wherever possible we name the "-dev" package, whose name rarely
# changes, and let apt pull in the runtime library with whatever name
# it has on this release.

APT_NAMES=""

# True if apt has an installable version of the package.
has_candidate() {
    local c
    c=$(apt-cache policy "$1" 2>/dev/null | awk '/Candidate:/ {print $2; exit}')
    [[ -n $c && $c != "(none)" ]]
}

# Print the first installable package from the candidate list.
resolve_pkg() {
    local cand name
    for cand in "$@"; do
        if [[ $cand == "~"* ]]; then
            while read -r name; do
                [[ -n $name ]] || continue
                if has_candidate "$name"; then
                    echo "$name"
                    return 0
                fi
            done < <(grep -E "${cand#\~}" <<< "$APT_NAMES" | sort -Vr)
        elif has_candidate "$cand"; then
            echo "$cand"
            return 0
        fi
    done
    return 1
}

REQUIRED_PKGS=()
OPTIONAL_PKGS=()
MISSING_REQUIRED=()

# need "description" candidate...
need() {
    local desc=$1; shift
    local p
    if p=$(resolve_pkg "$@"); then
        printf "  %-42s %s\n" "$desc" "$p" | tee -a "$LOG"
        REQUIRED_PKGS+=("$p")
    else
        printf "  %-42s %s\n" "$desc" "NOT FOUND (tried: $*)" | tee -a "$LOG"
        MISSING_REQUIRED+=("$desc")
    fi
}

# want "description" candidate...   (optional, a miss is only a note)
want() {
    local desc=$1; shift
    local p
    if p=$(resolve_pkg "$@"); then
        printf "  %-42s %s\n" "$desc" "$p" | tee -a "$LOG"
        OPTIONAL_PKGS+=("$p")
    else
        printf "  %-42s %s\n" "$desc" "not available (optional)" | tee -a "$LOG"
    fi
}

install_dependencies() {
    echo
    get_sudo "install packages with apt"
    echo "Updating the package lists (sudo apt-get update):"
    if ! sudo apt-get update; then
        warn "apt-get update reported errors. Continuing with the current package lists."
        warn "If packages are not found below, please fix 'sudo apt-get update' first."
    fi

    echo
    log "Resolving package names for this system:"
    APT_NAMES=$(apt-cache pkgnames 2>/dev/null)

    # --- Build tools ---
    need "C++ compiler and make"            build-essential
    need "git"                              git
    need "pkg-config"                       pkgconf pkg-config '~^pkgconf$'
    need "TLS certificates (for git)"       ca-certificates

    # --- Qt 6 development packages (wfserver is a console app: no QML/GUI) ---
    need "Qt 6 qmake"                       qmake6 qt6-qmake '~^qmake6$'
    need "Qt 6 base (Core/Gui/Network/Xml)" qt6-base-dev
    need "Qt 6 base tools (moc/rcc)"        qt6-base-dev-tools
    need "Qt 6 serial port"                 qt6-serialport-dev libqt6serialport6-dev '~^(lib)?qt6-?serialport[0-9]*-dev$'
    need "Qt 6 multimedia"                  qt6-multimedia-dev libqt6multimedia6-dev '~^(lib)?qt6-?multimedia[0-9]*-dev$'
    need "Qt 6 WebSockets"                  qt6-websockets-dev libqt6websockets6-dev '~^(lib)?qt6-?websockets[0-9]*-dev$'

    # --- Qt 6 multimedia run-time backend (used by the Qt audio backend) ---
    want "Qt 6 multimedia backend plugin"   qt6-multimedia-ffmpeg-plugin qt6-ffmpeg-multimedia-plugin \
                                            '~^(lib)?qt6-?[a-z0-9-]*(ffmpeg|gstreamer)[a-z0-9-]*plugins?$'

    # --- Other libraries ---
    need "Opus codec"                       libopus-dev
    need "Eigen 3"                          libeigen3-dev '~^libeigen[0-9]+-dev$'
    need "PortAudio"                        portaudio19-dev '~^portaudio[0-9]+-dev$' libportaudio-dev
    need "RtAudio"                          librtaudio-dev '~^librtaudio[0-9]*-dev$'
    need "PulseAudio client"                libpulse-dev

    # --- Used to send the build log to termbin if something fails ---
    if ! command -v nc >/dev/null 2>&1; then
        want "netcat (for termbin log upload)" netcat-openbsd netcat-traditional ncat
    fi

    if (( ${#MISSING_REQUIRED[@]} > 0 )); then
        echo
        echo "The following required dependencies could not be found in apt:"
        printf "   - %s\n" "${MISSING_REQUIRED[@]}"
        echo
        echo "Please check that your system is up to date and that the 'universe'"
        echo "repository is enabled (Ubuntu/Mint), then run this script again."
        echo "wfview version 3 requires Qt 6 (Ubuntu 22.04 and older are not supported)."
        fail_with_log "Dependency resolution failed."
    fi

    echo
    echo "Installing packages:"
    local all=("${REQUIRED_PKGS[@]}" "${OPTIONAL_PKGS[@]}")
    if ! sudo apt-get -y install "${all[@]}" 2>&1 | tee -a "$LOG"; then
        # The batch failed. Install one at a time to find the culprit,
        # and treat failures of optional packages as non-fatal.
        warn "Installing all packages at once failed; trying one at a time."
        local p failed=()
        for p in "${REQUIRED_PKGS[@]}"; do
            sudo apt-get -y install "$p" 2>&1 | tee -a "$LOG" || failed+=("$p")
        done
        for p in "${OPTIONAL_PKGS[@]}"; do
            sudo apt-get -y install "$p" 2>&1 | tee -a "$LOG" || warn "Optional package $p could not be installed."
        done
        if (( ${#failed[@]} > 0 )); then
            fail_with_log "These required packages failed to install: ${failed[*]}"
        fi
    fi

    echo "Done installing dependencies."
}

### ### ### Verify the build environment ### ### ###
#
# This runs whether or not dependencies were installed above. It checks
# what the build actually needs (Qt modules, libraries), rather than
# package names, so it works no matter what the packages are called.

QMAKE=""

find_qmake() {
    local q v
    for q in qmake6 /usr/lib/qt6/bin/qmake "/usr/lib/$(gcc -dumpmachine 2>/dev/null)/qt6/bin/qmake" qmake-qt6 qmake; do
        command -v "$q" >/dev/null 2>&1 || continue
        v=$("$q" -query QT_VERSION 2>/dev/null)
        if [[ $v == 6.* ]]; then
            QMAKE=$(command -v "$q")
            return 0
        fi
    done
    return 1
}

verify_build_env() {
    local problems=()

    echo
    log "Checking the build environment:"

    for t in g++ make git pkg-config; do
        command -v "$t" >/dev/null 2>&1 || problems+=("command '$t' not found")
    done

    if ! find_qmake; then
        problems+=("Qt 6 qmake not found (package qmake6 / qt6-base-dev)")
    else
        local qtver hdrs
        qtver=$("$QMAKE" -query QT_VERSION)
        hdrs=$("$QMAKE" -query QT_INSTALL_HEADERS)
        log "  qmake: $QMAKE (Qt $qtver)"
        local minor=${qtver#6.}; minor=${minor%%.*}
        if (( minor < 4 )); then
            warn "Qt $qtver is older than 6.4; the build may fail."
        fi

        # wfserver uses: QT += core gui network xml serialport multimedia websockets
        local m
        for m in QtCore QtGui QtNetwork QtXml QtSerialPort QtMultimedia QtWebSockets; do
            [[ -d $hdrs/$m ]] || problems+=("Qt module headers missing: $m")
        done
    fi

    local pc
    for pc in opus eigen3 portaudio-2.0 rtaudio libpulse-simple; do
        pkg-config --exists "$pc" 2>/dev/null || problems+=("library not found by pkg-config: $pc")
    done

    if (( ${#problems[@]} > 0 )); then
        log "The following build requirements are missing:"
        printf "   - %s\n" "${problems[@]}" | tee -a "$LOG"
        echo
        echo "Please run this script again and press 'y' to install dependencies."
        fail_with_log "The build environment is incomplete."
    fi

    log "  All build requirements found."
}

### ### ### Main ### ### ###

echo "Do you wish to install dependencies first? "
echo "If this is your first time building wfserver version 3,"
echo "or, if you have not done so in a while,"
echo "please select 'y', otherwise, press 'n'."
echo "If you are not sure, select 'y' to be safe."
echo
read -r -p "Type Y and press Enter to install dependencies (y/n): "
if [[ $REPLY =~ ^[[:space:]]*[Yy]([Ee][Ss])?[[:space:]]*$ ]]
then
    install_dependencies
else
    echo "Skipping dependency install steps. "
fi

verify_build_env

echo
read -p "Press enter to download wfserver's source code."

SRCDIR=wfserver--$(date +%Y%m%d--%H-%M-%S)

echo "Now downloading the latest source code from the branch $branch"
echo "You can specify an alternate branch name as the argument to this script if you wish."
echo "The files will be downloaded into a directory named: $SRCDIR"

mkdir "$SRCDIR" || die "Error making download directory."

cd "$SRCDIR" || die "Could not enter $SRCDIR."

### BRANCH SELECTION ###
# You may specify alternate branches using the first argument to this script
# example:
# ./fullbuild-wfserver.sh some-feature-branch
# the main branch is selected by default.
# see here for a list of branches: https://github.com/wf-group/wfview/branches
if ! git clone --depth 1 --recurse-submodules --shallow-submodules -b "$branch" "$REPO_URL" wfview 2>&1 | tee -a "$LOG"; then
    echo "Error cloning source."
    echo "The git clone command failed to download wfview/wfserver. "
    echo "Check your internet connection and that the branch '$branch' exists."
    exit 1
fi

cd wfview || die "Could not enter the wfview source directory."

echo "wfserver source log: "
git log -1 --format='%h %ad %an: %s' --date=short
echo "revision: "
git rev-parse --short HEAD
{
    echo "revision: $(git rev-parse HEAD)"
    echo "commit: $(git log -1 --format='%ad %s' --date=iso)"
} >> "$LOG"
echo

# Pick up any submodules (none at the time of writing, harmless if empty).
if ! git submodule update --init --recursive; then
    echo "Error updating submodules."
    echo "The git submodule update command failed. "
    exit 1
fi

# Remember where the source tree is, so we can install the systemd unit later.
SRCTREE=$(pwd)

cd ..

echo "Creating build directory 'build':"

mkdir build || die "Error making build directory."

cd build || die "Could not enter the build directory."
echo "The build process may take a few minutes."
[[ -n $PI_MODEL ]] && echo "On a Raspberry Pi it may take considerably longer."
read -p "Press enter to start. "

echo "Starting build process."

log "Running: $QMAKE ../wfview/wfserver.pro"
if ! "$QMAKE" ../wfview/wfserver.pro 2>&1 | tee -a "$LOG"; then
    fail_with_log "Error in qmake step."
fi

time make -j"${NCORES}" 2>&1 | tee -a "$LOG"
make_rc=$?
if (( make_rc != 0 )); then
    if [[ -n $(dmesg 2>/dev/null | tail -50 | grep -i "out of memory\|oom-kill") ]] || grep -q "Killed signal terminated program" "$LOG"; then
        log "The compiler appears to have run out of memory."
        log "Try adding swap space, or re-run 'make -j1' from the build folder."
    fi
    fail_with_log "Error in make step. wfserver was not compiled."
fi

echo
read -r -p "Type Y and press Enter to install wfserver into your system (y/n): "

if [[ $REPLY =~ ^[[:space:]]*[Yy]([Ee][Ss])?[[:space:]]*$ ]]
then
    get_sudo "install wfserver into /usr/local"
    echo "Now installing: "
    if sudo make install; then
        # These paths match the install rules in wfserver.pro (PREFIX=/usr/local).
        echo
        echo "wfserver install locations: "
        echo "    Program:                     /usr/local/bin/wfserver"
        echo "    Rig files:                   /usr/local/share/wfview/rigs/"

        # --- Optional: install the systemd service for autostart ---
        SERVICE_SRC="$SRCTREE/systemd/wfserver.service"
        if [[ -r $SERVICE_SRC ]]; then
            echo
            echo "wfserver ships with a systemd service file so it can start"
            echo "automatically at boot and restart if it stops. It would be"
            echo "installed to /etc/systemd/system/wfserver.service and set to"
            echo "run as the user '$(id -un)'."
            echo
            read -r -p "Type Y and press Enter to install the systemd service (y/n): "
            if [[ $REPLY =~ ^[[:space:]]*[Yy]([Ee][Ss])?[[:space:]]*$ ]]
            then
                get_sudo "install the systemd service"
                # The shipped unit file hardcodes 'User=pi'; substitute the
                # current user so the service runs as whoever installed it.
                tmp_unit=$(mktemp /tmp/wfserver-service-XXXXXX.service) \
                    || die "Could not create a temporary file for the service."
                sed "s/^User=.*/User=$(id -un)/" "$SERVICE_SRC" > "$tmp_unit"
                if sudo install -m 0644 "$tmp_unit" /etc/systemd/system/wfserver.service; then
                    rm -f "$tmp_unit"
                    sudo systemctl daemon-reload
                    echo "    Service file:                /etc/systemd/system/wfserver.service"
                    echo
                    echo "The service is installed but not yet started. Enable it to"
                    echo "start at boot, and start it now, with:"
                    echo "    sudo systemctl enable --now wfserver"
                    echo "Check its status at any time with:"
                    echo "    systemctl status wfserver"
                    echo
                    echo "NOTE: configure wfserver (see 'wfserver --setup' below) before"
                    echo "starting the service, so it has a working configuration to run."
                else
                    rm -f "$tmp_unit"
                    warn "The systemd service could not be installed."
                fi
            else
                echo "Skipping systemd service install."
                echo "You can install it later by copying $SERVICE_SRC"
                echo "to /etc/systemd/system/wfserver.service (edit 'User=' first)."
            fi
        fi

        echo
        echo "If you connect to your radio over USB, add yourself to the dialout group"
        echo "(then log out and log back in):"
        echo "    sudo usermod -aG dialout \$USER"
        echo
        echo "To configure wfserver, run the interactive setup wizard:"
        echo "    wfserver --setup"
        echo "This walks you through selecting your radio, serial port, audio"
        echo "devices, and network settings, and writes the configuration file."
        echo
        echo "Done running script."
    else
        echo "The install step failed."
    fi
else
    echo "Did not install. Program may be manually installed by running \"sudo make install\" from the build folder."
    echo
    echo "Once installed, configure wfserver with the interactive setup wizard:"
    echo "    wfserver --setup"
fi
