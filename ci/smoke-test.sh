#!/usr/bin/env bash
# Loads the packaged native library on this machine, then checks that it is the expected OpenCV
# version and that it was built the same way as the last published release: same modules, same
# CPU requirements, same video and GUI backends, same bundled image codecs.
#
# Usage: ci/smoke-test.sh <new jar> <expected OpenCV version> <baseline jar>
set -euo pipefail
here=$(dirname "$0")

version=$(java -cp "$1" nu.pattern.PrintVersion | tr -d '\r')
[ "$version" = "$2" ] || { echo "FAIL expected OpenCV $2, the jar reports '$version'"; exit 1; }
echo "OpenCV $version loads"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
old_config=$work/baseline.txt
new_config=$work/new.txt
java -cp "$3" "$here/BuildInfo.java" | tr -d '\r' > "$old_config"
java -cp "$1" "$here/BuildInfo.java" | tr -d '\r' > "$new_config"

# Value of the first "<key>: <value>" line of OpenCV's build information.
value() { sed -n "\|^ *$2: |{s|^ *$2: *||p;q;}" "$1"; }
first_word() { value "$1" "$2" | awk '{ print $1 }'; }
status=0
platform=$(uname -sm)
# A difference listed in config-allowlist.txt was looked at and accepted: it is reported, not failed.
fail() {
  if grep -qxF -- "$platform: $*" "$here/config-allowlist.txt"; then echo "ALLOWED $platform: $*"
  else echo "FAIL $platform: $*"; status=1
  fi
}

# Switches: the first word (YES, NO, build, NONE, ...) has to stay the same.
# A key that a platform does not have is empty on both sides.
for key in 'Built as dynamic libs?' 'Non-free algorithms' GUI FFMPEG GStreamer 'v4l/v4l2' AVFoundation \
           DirectShow 'Media Foundation' JPEG WEBP PNG TIFF 'JPEG 2000' OpenEXR OpenCL 'Parallel framework' 'Java wrappers'; do
  old=$(first_word "$old_config" "$key")
  new=$(first_word "$new_config" "$key")
  [ "$old" = "$new" ] || fail "$key: was '$old', now '$new'"
done

# Instruction sets every CPU must have. A longer list would crash on older machines.
old=$(value "$old_config" Baseline)
new=$(value "$new_config" Baseline)
[ "$old" = "$new" ] || fail "CPU baseline: was '$old', now '$new'"

new_modules=" $(value "$new_config" 'To be built') "
for module in $(value "$old_config" 'To be built'); do
  case $new_modules in *" $module "*) ;; *) fail "module $module is no longer built" ;; esac
done

[ -z "$(value "$old_config" 'Intel IPP')" ] || [ -n "$(value "$new_config" 'Intel IPP')" ] || fail "Intel IPP is no longer used"

[ $status -ne 0 ] || echo "No unaccepted difference from the baseline build configuration ($(value "$new_config" 'To be built'))"
exit $status
