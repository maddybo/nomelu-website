#!/usr/bin/env bash
# Download and verify a Nomelu package before installing it.
set -euo pipefail
register_launcher() {
    local executable=$1 arguments=$2 icon=$3
    local appdir=${launcher%/*} temporary
    mkdir -p -- "$appdir"
    temporary=$(mktemp "$appdir/.nomelu.XXXXXXXX")
    # Exec paths must survive both desktop-entry string and command parsing.
    executable=${executable//%/%%}
    {
        printf '[Desktop Entry]\nType=Application\nName=Nomelu\nX-Nomelu-Installer=true\n'
        printf '%s\n' "$executable" | sed 's/\\/\\\\\\\\/g; s/["$`]/\\\\&/g' | {
            IFS= read -r escaped
            printf 'Exec="%s" %s\n' "$escaped" "$arguments"
        }
        printf 'Icon=%s\nTerminal=false\nCategories=Office;\nStartupWMClass=io.github.nomelu.Nomelu\n' "$icon"
    } > "$temporary"
    chmod 644 "$temporary"
    mv -f -- "$temporary" "$launcher"
}

install_nomelu() {
    if [[ $(uname -s) != Linux || $(uname -m) != x86_64 ]]; then
        echo "These packages require x86-64 Linux." >&2; return 1
    fi
    local format=${1:-auto} base='https://github.com/maddybo/nomelu-website/releases/download/desktop-0.0.7' file digest
    if [[ $format == auto ]]; then
        local ID='' ID_LIKE=''
        if [[ -r /etc/os-release ]]; then . /etc/os-release; fi
        case " $ID $ID_LIKE " in
            *' debian '*|*' ubuntu '*) format=deb ;;
            *) format=flatpak ;;
        esac
    fi
    case "$format" in
        deb) file='nomelu_0.0.7_amd64.deb'; digest='04911bceeaac9581d1ad918173fc537b085eb479a3c98324ac6fa34ecef0c534';;
        flatpak) file='Nomelu-0.0.7-x86_64.flatpak'; digest='32ee51ae16d67643b0d9f29ed86400ae6ce461a02785eebe3507b3e87315357c';;
        appimage) file='Nomelu-0.0.7-x86_64.AppImage'; digest='e89cf670acc86027285f40dc17ec8934bfecc039a2e3e3e1020caf60461452a6';;
        *) echo "Usage: bash install.sh [deb|flatpak|appimage]" >&2; return 2 ;;
    esac
    case "$format" in
        deb) command -v apt-get >/dev/null || { echo "The DEB package requires APT." >&2; return 1; };;
        flatpak) command -v flatpak >/dev/null || { echo "Install Flatpak using your distribution's package manager, then run this command again." >&2; return 1; };;
    esac
    local launcher="${XDG_DATA_HOME:-$HOME/.local/share}/applications/io.github.nomelu.Nomelu.desktop"
    stage=$(mktemp -d)
    trap 'rm -rf -- "$stage"' EXIT
    curl --proto '=https' --proto-redir '=https' --fail --show-error --location --retry 3 "$base/$file" -o "$stage/$file"
    (cd "$stage" && printf '%s  %s\n' "$digest" "$file" | sha256sum --check -)
    case "$format" in
        deb)
            chmod 755 "$stage"
            if (( EUID == 0 )); then apt-get install --reinstall "$stage/$file" </dev/tty
            else sudo apt-get install --reinstall "$stage/$file" </dev/tty; fi
            if [[ -f $launcher ]] && grep -qx 'X-Nomelu-Installer=true' "$launcher"; then
                rm -- "$launcher"
            fi ;;
        flatpak)
            flatpak install --user --reinstall --bundle "$stage/$file" </dev/tty
            local export_dir="${FLATPAK_USER_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/flatpak}/exports/share"
            register_launcher "$(command -v flatpak)" 'run io.github.nomelu.Nomelu %U' \
                "$export_dir/icons/hicolor/scalable/apps/io.github.nomelu.Nomelu.svg" ;;

        appimage)
            local bindir="${XDG_BIN_HOME:-$HOME/.local/bin}"
            mkdir -p "$bindir"
            bindir=$(cd "$bindir" && pwd -P)
            local tmp
            tmp=$(mktemp "$bindir/.nomelu.XXXXXXXX")
            install -m755 "$stage/$file" "$tmp"
            mv -f "$tmp" "$bindir/nomelu"
            local icon_dir="${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor/scalable/apps"
            local icon='io.github.nomelu.Nomelu.svg'
            (cd "$stage" && "$bindir/nomelu" --appimage-extract "usr/share/icons/hicolor/scalable/apps/$icon" >/dev/null)
            install -Dm644 "$stage/squashfs-root/usr/share/icons/hicolor/scalable/apps/$icon" "$icon_dir/$icon"
            register_launcher "$bindir/nomelu" '%U' io.github.nomelu.Nomelu
            printf 'Installed. Launch with "%s/nomelu".\n' "$bindir" ;;
    esac
    rm -rf -- "$stage"
    trap - EXIT
}
install_nomelu "$@"
