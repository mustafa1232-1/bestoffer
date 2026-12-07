#!/bin/sh
# Puts the Firebase config of a staff app (store / delivery / captain) into the
# built bundle. Does nothing for the customer app (Debug / Release / Profile).
set -eu

case "${CONFIGURATION}" in
  *-store) flavor=store ;;
  *-delivery) flavor=delivery ;;
  *-captain) flavor=captain ;;
  *) exit 0 ;;
esac

src="${PROJECT_DIR}/config/${flavor}/GoogleService-Info.plist"
dest="${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}/GoogleService-Info.plist"

if [ ! -f "${src}" ]; then
  # Archives are what gets uploaded: never ship one without push.
  if [ "${ACTION}" = "install" ]; then
    echo "error: ${src} is missing. Add the Firebase iOS app for com.maslaki.${flavor}."
    exit 1
  fi
  echo "warning: ${src} is missing; push notifications will not work in this build."
  rm -f "${dest}"
  exit 0
fi

bundle_id=$(/usr/libexec/PlistBuddy -c 'Print :BUNDLE_ID' "${src}")
if [ "${bundle_id}" != "com.maslaki.${flavor}" ]; then
  echo "error: ${src} is for ${bundle_id}, expected com.maslaki.${flavor}."
  exit 1
fi

mkdir -p "$(dirname "${dest}")"
cp "${src}" "${dest}"
