#!/usr/bin/env bash
# Signs the release files, uploads them to the Maven Central Portal and waits until the Portal has
# validated them. It does not publish: that is a button on
# https://central.sonatype.com/publishing/deployments, where the upload can also be dropped.
# A published version can never be changed or removed.
#
# Usage: ci/publish-central.sh <directory with the three jars>
# Needs: CENTRAL_TOKEN_USERNAME and CENTRAL_TOKEN_PASSWORD, a user token of the Portal account that
#        owns the namespace (the group ID in pom.xml); GPG_PRIVATE_KEY, ASCII-armored, whose public
#        key is on a key server Maven Central reads; GPG_PASSPHRASE, if the key has one.
set -euo pipefail
jars=$1
pom=$(dirname "$0")/../pom.xml
api=https://central.sonatype.com/api/v1/publisher

for name in CENTRAL_TOKEN_USERNAME CENTRAL_TOKEN_PASSWORD GPG_PRIVATE_KEY; do
  [ -n "${!name:-}" ] || { echo "FAIL $name is not set, see 'Building and releasing' in README.md"; exit 1; }
done

field() { python3 -c "import sys, xml.etree.ElementTree as ET; print(ET.parse(sys.argv[1]).getroot().findtext('{http://maven.apache.org/POM/4.0.0}' + sys.argv[2]))" "$pom" "$1"; }
group=$(field groupId)
artifact=$(field artifactId)
version=$(field version)

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# The layout of a Maven repository: io/github/<user>/opencv/<version>/opencv-<version>.jar, ...
dir=$work/bundle/${group//.//}/$artifact/$version
mkdir -p "$dir"
cp "$pom" "$dir/$artifact-$version.pom"
cp "$jars/$artifact-$version.jar" "$jars/$artifact-$version-sources.jar" "$jars/$artifact-$version-javadoc.jar" "$dir"

# A keyring of its own, deleted with $work, so the key does not stay on the machine.
export GNUPGHOME=$work/gnupg
mkdir -m 700 "$GNUPGHOME"
gpg --batch --quiet --import <<< "$GPG_PRIVATE_KEY"
for file in "$dir"/*; do
  gpg --batch --quiet --pinentry-mode loopback --passphrase-fd 0 --armor --detach-sign "$file" <<< "${GPG_PASSPHRASE:-}"
  md5sum "$file" | cut -d' ' -f1 > "$file.md5"
  sha1sum "$file" | cut -d' ' -f1 > "$file.sha1"
done
(cd "$work/bundle" && python3 -m zipfile -c ../bundle.zip "${group%%.*}")

auth="Authorization: Bearer $(printf '%s:%s' "$CENTRAL_TOKEN_USERNAME" "$CENTRAL_TOKEN_PASSWORD" | base64 -w0)"
id=$(curl -sS --fail-with-body -H "$auth" --form "bundle=@$work/bundle.zip" \
  "$api/upload?name=$artifact-$version&publishingType=USER_MANAGED") || { echo "FAIL the upload was refused: $id"; exit 1; }
echo "Uploaded $group:$artifact:$version as deployment $id"

# shortcut: gives up after 30 minutes, raise the count if the Portal needs longer to validate.
for _ in $(seq 90); do
  status=$(curl -sS --fail-with-body --retry 3 -X POST -H "$auth" "$api/status?id=$id") || { echo "FAIL no status for deployment $id: $status"; exit 1; }
  state=$(jq -r .deploymentState <<< "$status")
  case $state in PENDING|VALIDATING) sleep 20 ;; *) break ;; esac
done
[ "$state" = VALIDATED ] || { echo "FAIL the Central Portal reports $state for deployment $id:"; jq . <<< "$status"; exit 1; }
echo "Validated. Nothing is published yet: press Publish for deployment $id on https://central.sonatype.com/publishing/deployments"
