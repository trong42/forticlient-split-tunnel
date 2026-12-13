#!/usr/bin/env bash
# Semver helpers shared by the build script and tests.

bump_semver() {
  local version="$1" kind="$2"
  local major minor patch
  [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "版本必須是 x.y.z" >&2; return 1; }
  IFS=. read -r major minor patch <<<"$version"
  case "$kind" in
    patch) patch=$((patch + 1)) ;;
    minor) minor=$((minor + 1)); patch=0 ;;
    major) major=$((major + 1)); minor=0; patch=0 ;;
    *) echo "進版方式必須是 patch、minor 或 major" >&2; return 1 ;;
  esac
  echo "$major.$minor.$patch"
}
