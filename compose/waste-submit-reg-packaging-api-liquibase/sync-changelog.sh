#!/bin/sh
# Fetches waste-submit-reg-packaging-api's Liquibase changelog (its changelog/ folder) at SOURCE_REF into the cache,
# for waste-submit-reg-packaging-api-liquibase to apply. The API's image doesn't contain it: in CDP the changelog is
# published separately and applied from the Portal.
set -eu

: "${SOURCE_URL:=https://github.com/DEFRA/waste-submit-reg-packaging-api.git}"
: "${SOURCE_REF:=main}"
: "${SOURCE_CACHE_DIRECTORY:=/cache/source}"

case "${SOURCE_CACHE_DIRECTORY}" in
    /cache/*) ;;
    *)
        echo "SOURCE_CACHE_DIRECTORY must be within /cache." >&2
        exit 2
        ;;
esac

if [ -d "${SOURCE_CACHE_DIRECTORY}/.git" ]; then
    echo "Refreshing ${SOURCE_URL} (${SOURCE_REF})"
    git -C "${SOURCE_CACHE_DIRECTORY}" remote set-url origin "${SOURCE_URL}"
    git -C "${SOURCE_CACHE_DIRECTORY}" fetch --depth 1 origin "${SOURCE_REF}"
    git -C "${SOURCE_CACHE_DIRECTORY}" checkout --detach --force FETCH_HEAD
    git -C "${SOURCE_CACHE_DIRECTORY}" clean -ffd
else
    echo "Fetching ${SOURCE_URL} (${SOURCE_REF})"
    rm -rf "${SOURCE_CACHE_DIRECTORY}"
    git clone --depth 1 --single-branch --branch "${SOURCE_REF}" "${SOURCE_URL}" "${SOURCE_CACHE_DIRECTORY}"
fi

echo "Changelog from $(git -C "${SOURCE_CACHE_DIRECTORY}" rev-parse HEAD)"
