#!/usr/bin/env bash
# Shared packaging helpers sourced by scripts/package-mac-app.sh and scripts/run-dev-sandbox.sh.

write_zh_hant_lproj() {
  local app_bundle="$1"
  local display_name="$2"
  mkdir -p "$app_bundle/Contents/Resources/zh-Hant.lproj"
  cat > "$app_bundle/Contents/Resources/zh-Hant.lproj/InfoPlist.strings" <<STRINGS
/* Localized bundle metadata for Traditional Chinese macOS system menus */
"CFBundleDisplayName" = "$display_name";
"CFBundleName" = "$display_name";
STRINGS
}

zh_hant_info_plist_fragment() {
  cat <<'PLIST'
  <key>CFBundleDevelopmentRegion</key><string>zh_TW</string>
  <key>CFBundleLocalizations</key>
  <array>
    <string>zh-Hant</string>
  </array>
PLIST
}

build_reading_app_if_needed() {
  local bin_path="$1"
  if [[ "${SKIP_SWIFT_BUILD:-0}" != "1" ]]; then
    swift build --product ReadingApp
    return 0
  fi

  echo "⚠️  [警告] 已啟用 SKIP_SWIFT_BUILD=1：跳過 swift build，本次將直接沿用既有編譯產物（${bin_path}），請確認未誤包舊版程式！" >&2
  if [[ ! -x "$bin_path" ]]; then
    echo "錯誤：已啟用 SKIP_SWIFT_BUILD=1，但找不到既有可執行檔：${bin_path}" >&2
    return 1
  fi
}

stop_running_app_bundle() {
  local process_pattern="$1"
  APP_WAS_RUNNING=false
  if pgrep -f "$process_pattern" >/dev/null 2>&1; then
    APP_WAS_RUNNING=true
    pkill -f "$process_pattern" 2>/dev/null || true
    sleep 0.3
  fi
}

install_and_relaunch_app_bundle() {
  local app_bundle="$1"
  local install_app="$2"
  local display_name="$3"
  local should_install="$4"
  local was_running="$5"
  local do_open="$6"
  local use_new_instance="$7"
  shift 7
  local open_args=("$@")

  if [[ "$should_install" == true || -d "$install_app" ]]; then
    if [[ -w "/Applications" ]]; then
      rm -rf "$install_app"
      cp -R "$app_bundle" "$install_app"
      echo "已同步更新：$install_app"
    else
      echo "提示：無法寫入 $install_app，請手動執行：rm -rf \"$install_app\" && cp -R \"$app_bundle\" \"$install_app\""
    fi
  fi

  if [[ "$do_open" == "1" ]]; then
    if [[ "$use_new_instance" == "1" ]]; then
      open -n ${open_args[@]+"${open_args[@]}"} "$app_bundle"
    else
      open ${open_args[@]+"${open_args[@]}"} "$app_bundle"
    fi
    echo "已開啟「${display_name}」。"
  elif [[ "$was_running" == true ]]; then
    local reopen_target="$app_bundle"
    [[ -d "$install_app" ]] && reopen_target="$install_app"
    if [[ "$use_new_instance" == "1" ]]; then
      open -n ${open_args[@]+"${open_args[@]}"} "$reopen_target"
    else
      open ${open_args[@]+"${open_args[@]}"} "$reopen_target"
    fi
    echo "已重新開啟「${display_name}」。"
  fi
}
