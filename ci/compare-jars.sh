#!/usr/bin/env bash
# Compares a newly built jar with the last published one and fails on anything that would break
# people who already use the package:
#   linkage - a Linux library needs more shared libraries, a newer glibc or a newer libstdc++
#             than before, or a macOS library needs a newer macOS
#   JNI     - a native method in the jar has no exported function in one of the bundled libraries
#             (the Windows libraries come from OpenCV's own build, not from ours)
#   API     - a public class or member is gone
# A difference that was looked at and accepted goes in the allowlist, one line each, exactly as
# this script prints it (without "FAIL "). It is then reported, not failed.
#
# Usage: ci/compare-jars.sh <baseline jar> <new jar> [allowlist]
# Needs: unzip, javap, llvm-readelf, llvm-nm, llvm-objdump, llvm-readobj.
set -euo pipefail

allowlist=${3:-/dev/null}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
unzip -q "$1" -d "$work/old"
unzip -q "$2" -d "$work/new"
status=0
fail() {
  if grep -qxF -- "$*" "$allowlist"; then echo "ALLOWED $*"
  else echo "FAIL $*"; status=1
  fi
}

classes() { (cd "$1" && find org nu -name '*.class') | sed 's/\.class$//; s#/#.#g' | sort; }

# javap prints "public class a.b.C extends a.b.D {"; this awk snippet leaves "a.b.C" in c.
class_name='/ \{$/ { c = $0; sub(/ (extends|implements) .*| \{$/, "", c); sub(/.* /, "", c); sub(/<.*/, "", c); next }'

# One line per public member, e.g. "org.opencv.core.Mat ::  public int rows();"
api() {
  # shellcheck disable=SC2046  # class names contain no spaces
  javap -public -cp "$1" $(classes "$1" | grep -v '\$[0-9]') |
    awk "$class_name"' /^Compiled from/ || /^}/ { next }  NF { print c " ::" $0 }' | sort -u
}

# JNI function name, without the overload suffix, of every native method declared in the jar.
natives() {
  # shellcheck disable=SC2046
  javap -p -cp "$1" $(classes "$1") |
    awk "$class_name"' / native / { m = $0; sub(/\(.*/, "", m); sub(/.* /, "", m)
                                    n = c "." m; gsub(/_/, "_1", n); gsub(/\$/, "_00024", n); gsub(/\./, "_", n)
                                    print "Java_" n }' | sort -u
}

# JNI function names a library exports, without overload suffix or platform decoration.
exports() {
  case $1 in
    *.dll)   llvm-readobj --coff-exports "$1" ;;
    *.dylib) llvm-nm -g --defined-only "$1" ;;
    *)       llvm-nm -D --defined-only "$1" ;;
  esac | grep -oE 'Java_[A-Za-z0-9_]+' | sed 's/__.*//' | sort -u
}

needed()    { llvm-readelf -d "$1" | sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p' | sort; }
# Newest symbol version of glibc (GLIBC) or libstdc++ (GLIBCXX) that a library asks for.
max_version() { llvm-readelf -V "$2" | { grep -oE "$1_[0-9.]+" || true; } | sort -uV | tail -1; }
# awk reads to the end on purpose: exiting early would kill llvm-objdump with SIGPIPE and fail the script.
min_macos() { llvm-objdump --macho --private-headers "$1" | awk '$1 == "minos" && !seen++ { print $2 }'; }
newer()     { [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -1)" = "$1" ]; }

natives "$work/new" > "$work/natives"
echo "$(wc -l < "$work/natives") native methods in the jar"

for platform in $(cd "$work/old/nu/pattern/opencv" && find . -mindepth 2 -maxdepth 2 -type d | sed 's#^\./##' | sort); do
  old_lib=$(find "$work/old/nu/pattern/opencv/$platform" -type f ! -name 'README*')
  [ -n "$old_lib" ] || continue
  new_lib=$(find "$work/new/nu/pattern/opencv/$platform" -type f ! -name 'README*' 2>/dev/null || true)
  [ -n "$new_lib" ] || { fail "$platform: library is missing"; continue; }

  case $platform in
    linux/*)
      extra=$(comm -13 <(needed "$old_lib") <(needed "$new_lib") | tr '\n' ' ')
      [ -z "$extra" ] || fail "$platform: links against additional libraries: $extra"
      for runtime in GLIBC GLIBCXX; do
        old=$(max_version $runtime "$old_lib"); new=$(max_version $runtime "$new_lib")
        ! newer "$new" "$old" || fail "$platform: needs $new, the baseline needed $old"
        echo "$platform: $new (baseline $old)"
      done
      ;;
    osx/*)
      old=$(min_macos "$old_lib"); new=$(min_macos "$new_lib")
      [ -n "$new" ] || fail "$platform: the library does not state a minimum macOS version"
      ! newer "$new" "$old" || fail "$platform: needs macOS $new, the baseline needed $old"
      echo "$platform: macOS $new (baseline $old)"
      ;;
  esac

  missing=$(comm -23 "$work/natives" <(exports "$new_lib"))
  [ -z "$missing" ] || fail "$platform: $(wc -l <<< "$missing") native methods have no exported function, e.g. $(head -1 <<< "$missing")"
done

removed=$(comm -23 <(api "$work/old") <(api "$work/new") | grep -vxFf "$allowlist" || true)
[ -z "$removed" ] || { fail "public API removed:"; echo "$removed"; }

[ $status -ne 0 ] || echo "No unaccepted difference from the baseline in linkage, JNI exports and public API"
exit $status
