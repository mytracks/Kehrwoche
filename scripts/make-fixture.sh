#!/bin/bash
# Creates a synthetic home for trying out the app, including removals, without touching real data:
#   scripts/make-fixture.sh /tmp/kehrwoche-fixture
#   KEHRWOCHE_FIXTURE=/tmp/kehrwoche-fixture <path to a debug build>/Kehrwoche.app/Contents/MacOS/Kehrwoche
set -euo pipefail

: "${1:?Usage: scripts/make-fixture.sh <folder that does not exist yet>}"
[[ -e "$1" ]] && { echo "$1 exists already" >&2; exit 1; }
mkdir -p "$1"/{home,tmp,usertmp,Volumes,commands}
cd "$1"
readonly BASE="$(pwd -P)"
readonly HOME_FOLDER="$BASE/home"
readonly XCODE="$HOME_FOLDER/Library/Developer/Xcode"

# fill <folder> <megabytes> <days ago>
fill() {
    mkdir -p "$1"
    dd if=/dev/zero of="$1/data.bin" bs=1m count="$2" 2>/dev/null
    age "$1" "$3"
}
age() { find "$1" -exec touch -t "$(date -v-"$2"d +%Y%m%d%H%M)" {} +; }

derived_data() { # <name> <project path> <megabytes> <days ago>
    local folder="$XCODE/DerivedData/$1-abcdefghijklmnopqrstuvwxyzab"
    fill "$folder" "$3" "$4"
    plutil -create xml1 "$folder/info.plist"
    plutil -insert WorkspacePath -string "$2" "$folder/info.plist"
    age "$folder" "$4"
}

mkdir -p "$HOME_FOLDER/Projects/Weather/Weather.xcodeproj"
derived_data Weather "$HOME_FOLDER/Projects/Weather/Weather.xcodeproj" 60 2
derived_data OldGame "$HOME_FOLDER/Projects/OldGame/OldGame.xcodeproj" 120 90
fill "$XCODE/DerivedData/ModuleCache.noindex" 40 30
fill "$XCODE/iOS DeviceSupport/iPhone17,1 26.1 (23B85)" 80 60
fill "$XCODE/iOS DeviceSupport/iPhone17,1 27.2 (24B156)" 80 10
fill "$XCODE/Archives/2025-01-01/Weather.xcarchive" 30 300

weather="$HOME_FOLDER/Projects/Weather"
echo "build/" > "$weather/.gitignore"
echo "code" > "$weather/main.swift"
git -C "$weather" init -q
git -C "$weather" add -A
git -C "$weather" -c user.name=Fixture -c user.email=fixture@example.com -c commit.gpgsign=false commit -qm "Fixture"
for name in clean dirty; do
    git -C "$weather" worktree add -q -b "claude/$name" "$weather/.claude/worktrees/$name"
    fill "$weather/.claude/worktrees/$name/build/Build/Products" 25 20
done
echo "unfinished" > "$weather/.claude/worktrees/dirty/new.swift"
fill "$weather/build/release/Weather.xcarchive" 45 20
mkdir -p "$HOME_FOLDER/Projects/Library"
echo "// package" > "$HOME_FOLDER/Projects/Library/Package.swift"
fill "$HOME_FOLDER/Projects/Library/.build" 70 40

# The number belongs to this session ID, see ClaudeSessionNames.
fill "$BASE/tmp/claude-$(id -u)/s/646178507792" 150 5
sessions="$HOME_FOLDER/Library/Application Support/Claude/claude-code-sessions/account/organization"
mkdir -p "$sessions"
echo '{"title": "Weather redesign", "cliSessionId": "00000000-0000-4000-8000-000000000001"}' > "$sessions/local_1.json"
fill "$BASE/tmp/claude-$(id -u)/s/210987654321" 35 0
# Many entries below the minimum size, as in a real folder for temporary files.
for number in $(seq 5000); do echo "$number" > "$BASE/usertmp/small-$number"; done
fill "$HOME_FOLDER/Library/Caches/Homebrew" 55 50
fill "$HOME_FOLDER/Library/Caches/com.example.Editor" 65 5
fill "$HOME_FOLDER/.Trash/Old folder" 20 5

device() { # <udid> <name> <state> <available>
    fill "$HOME_FOLDER/Library/Developer/CoreSimulator/Devices/$1/data" 50 40
    printf '{"udid":"%s","name":"%s","state":"%s","isAvailable":%s,"lastUsedAt":"2026-01-01T10:00:00Z","dataPath":"%s"}' \
        "$1" "$2" "$3" "$4" "$HOME_FOLDER/Library/Developer/CoreSimulator/Devices/$1/data"
}
readonly RUNTIME="com.apple.CoreSimulator.SimRuntime"
printf '{"devices":{"%s.iOS-27-0":[%s,%s],"%s.iOS-18-0":[%s]}}' \
    "$RUNTIME" "$(device A1 "iPhone 18 Pro" Booted true)" "$(device B2 "iPad Air" Shutdown true)" \
    "$RUNTIME" "$(device C3 "iPhone 15" Shutdown false)" > commands/xcrun_simctl_list_devices_-j
printf '{"R1":{"identifier":"R1","runtimeIdentifier":"%s.iOS-27-0","build":"24A434","deletable":true,"sizeBytes":8000000000}}' \
    "$RUNTIME" > commands/xcrun_simctl_runtime_list_-j

echo '[{"Name":"machine","URI":"ssh://core@127.0.0.1:1/x","Default":true}]' > commands/podman_system_connection_list_--format_json
echo '[{"Name":"machine","Running":true}]' > commands/podman_machine_list_--format_json
echo '[{"Id":"aa","Names":["localhost/server:latest"],"Size":4000000000,"Containers":0},{"Id":"bb","Size":4100000000,"Created":1700000000,"Containers":0},{"Id":"cc","Size":4100000000,"Created":1700000000,"Containers":0}]' > commands/podman_images_--format_json
echo '[{"Type":"Images","RawReclaimable":5000000000}]' > commands/podman_system_df_--format_json
echo '[]' > commands/podman_ps_--all_--size_--format_json
echo '[{"Name":"database"}]' > commands/podman_volume_ls_--filter_dangling=true_--format_json
printf 'VOLUME NAME  LINKS  SIZE\ndatabase  0  1.5GB\n' > commands/podman_system_df_--verbose
echo "$BASE"
