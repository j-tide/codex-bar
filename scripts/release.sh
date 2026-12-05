#!/usr/bin/env bash
set -euo pipefail

PROJECT="codexBar.xcodeproj"
SCHEME="codexBar"
CONFIGURATION="Release"
ARCHIVE_PATH="build/codexBar.xcarchive"
APP_RELATIVE_PATH="Products/Applications/Gauge.app"
DEFAULT_REPO="j-tide/gauge"

REPO="$DEFAULT_REPO"
TAG=""
NOTES_FILE=""
ASSUME_YES=0
DRY_RUN=0
ALLOW_DIRTY=0
TASK_STARTED=0
CANCELED=0
TEMP_FILES=()
LOG_DIR=""
LOG_INDEX=0
SIGN_IDENTITY=""
SIGN_LABEL=""
SIGN_IS_DEVELOPER_ID=0
SIGN_WARNING=""

if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
  RESET=$'\033[0m'
  BOLD=$'\033[1m'
  DIM=$'\033[2m'
  RED=$'\033[38;5;203m'
  GREEN=$'\033[38;5;149m'
  BLUE=$'\033[38;5;81m'
  YELLOW=$'\033[38;5;221m'
  MUTED=$'\033[38;5;245m'
  BG_BLUE=$'\033[48;5;81m\033[38;5;236m'
  BG_GREEN=$'\033[48;5;149m\033[38;5;236m'
else
  RESET=""
  BOLD=""
  DIM=""
  RED=""
  GREEN=""
  BLUE=""
  YELLOW=""
  MUTED=""
  BG_BLUE=""
  BG_GREEN=""
fi

task_start() {
  TASK_STARTED=1
  printf '\n%s%s Release task start %s\n\n' "$BG_BLUE" "$BOLD" "$RESET"
}

task_end() {
  printf '\n%s%s Release task end %s\n' "$BG_GREEN" "$BOLD" "$RESET"
}

step() {
  printf '%s│%s\n' "$DIM" "$RESET"
  printf '%s◇%s %s%s%s\n' "$GREEN" "$RESET" "$BOLD" "$1" "$RESET"
}

prompt_step() {
  printf '%s│%s\n' "$DIM" "$RESET"
  printf '%s■%s %s%s%s\n' "$RED" "$RESET" "$BOLD" "$1" "$RESET"
}

print_box() {
  local title="$1"
  local body="$2"
  step "$title"
  printf '%s┌────────────────────────────────────────%s\n' "$DIM" "$RESET"
  while IFS= read -r line; do
    printf '%s│%s  %s%s%s\n' "$DIM" "$RESET" "$BLUE" "${line:- }" "$RESET"
  done <<< "$body"
  printf '%s└────────────────────────────────────────%s\n' "$DIM" "$RESET"
}

ensure_log_dir() {
  if [[ -z "$LOG_DIR" ]]; then
    LOG_DIR="$(mktemp -d -t codexbar-release-logs.XXXXXX)"
  fi
}

slugify_label() {
  printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr -cs '[:alnum:]' '-' | sed 's/^-//;s/-$//'
}

print_log_tail() {
  local log_file="$1"
  printf '%s│%s  %s日志：%s%s\n' "$DIM" "$RESET" "$MUTED" "$log_file" "$RESET" >&2
  if [[ -s "$log_file" ]]; then
    printf '%s│%s  %s最近 80 行输出：%s\n' "$DIM" "$RESET" "$MUTED" "$RESET" >&2
    tail -n 80 "$log_file" >&2
  fi
}

run_progress() {
  local running_label="$1"
  local done_label="$2"
  shift 2

  if [[ "$DRY_RUN" == 1 ]]; then
    step "$running_label"
    run "$@"
    return
  fi

  ensure_log_dir

  local slug log_file pid status frame_index frame
  slug="$(slugify_label "$running_label")"
  [[ -z "$slug" ]] && slug="command"
  LOG_INDEX=$((LOG_INDEX + 1))
  log_file="${LOG_DIR}/$(printf '%02d' "$LOG_INDEX")-${slug}.log"

  printf '%s│%s\n' "$DIM" "$RESET"

  set +e
  "$@" >"$log_file" 2>&1 &
  pid=$!

  if [[ -t 1 ]]; then
    local frames=("-" "\\" "|" "/")
    frame_index=0
    while kill -0 "$pid" >/dev/null 2>&1; do
      frame="${frames[$frame_index]}"
      printf '\r\033[K%s◇%s %s%s%s %s%s%s' "$GREEN" "$RESET" "$BLUE" "$frame" "$RESET" "$BOLD" "$running_label" "$RESET"
      frame_index=$(((frame_index + 1) % ${#frames[@]}))
      sleep 0.12
    done
  else
    printf '%s◇%s %s...%s %s%s%s\n' "$GREEN" "$RESET" "$BLUE" "$RESET" "$BOLD" "$running_label" "$RESET"
  fi

  wait "$pid"
  status=$?
  set -e

  if [[ "$status" == 0 ]]; then
    if [[ -t 1 ]]; then
      printf '\r\033[K%s◇%s %s✓%s %s%s%s\n' "$GREEN" "$RESET" "$GREEN" "$RESET" "$BOLD" "$done_label" "$RESET"
    else
      printf '%s│%s  %s✓%s %s%s%s\n' "$DIM" "$RESET" "$GREEN" "$RESET" "$BOLD" "$done_label" "$RESET"
    fi
    return 0
  fi

  if [[ -t 1 ]]; then
    printf '\r\033[K%s◇%s %s✕%s %s%s%s\n' "$RED" "$RESET" "$RED" "$RESET" "$BOLD" "$running_label" "$RESET" >&2
  else
    printf '%s│%s  %s✕%s %s%s%s\n' "$DIM" "$RESET" "$RED" "$RESET" "$BOLD" "$running_label" "$RESET" >&2
  fi
  print_log_tail "$log_file"
  return "$status"
}

cancel_release() {
  CANCELED=1
  exit 0
}

cleanup_and_finish() {
  local status=$?
  local file
  for file in "${TEMP_FILES[@]:-}"; do
    [[ -n "$file" ]] && rm -f "$file"
  done

  if [[ -n "$LOG_DIR" ]]; then
    if [[ "$status" == 0 || "$CANCELED" == 1 ]]; then
      rm -rf "$LOG_DIR"
    else
      printf '%sRelease logs: %s%s\n' "$MUTED" "$LOG_DIR" "$RESET" >&2
    fi
  fi

  if [[ "$TASK_STARTED" == 1 ]]; then
    if [[ "$CANCELED" == 1 ]]; then
      printf '\n%sOperation canceled%s\n' "$RED" "$RESET"
    elif [[ "$status" != 0 ]]; then
      printf '\n%sRelease task failed%s\n' "$RED" "$RESET"
    fi
    task_end
  fi
}

trap cleanup_and_finish EXIT

usage() {
  cat <<'EOF'
Usage: scripts/release.sh [options]

Options:
  --tag TAG          指定日期版本 tag；格式为 vYYYY.MM.DD[.N]，冲突时自动递增为 .1/.2
  --repo OWNER/REPO  GitHub 仓库；默认 j-tide/gauge
  --notes-file FILE  使用自定义中文 release notes 文件
  --sign-identity ID 指定签名证书（如哈希或名称，或 '-' 使用 ad-hoc；也可设 CODEXBAR_RELEASE_SIGN_IDENTITY / CODEXBAR_SIGNING_IDENTITY）
  --yes             跳过交互确认
  --dry-run         只打印将执行的发布信息，不创建 tag、不推送、不发 release
  --allow-dirty     允许 tracked 文件有未提交改动
  -h, --help        显示帮助

脚本会执行：
  1. 交互式查询并选择发布 tag
  2. 读取上一个 GitHub Release tag，并用 git log 生成中文 release notes
  3. xcodebuild clean archive
  4. 自动选择 Developer ID Application / Apple Development 证书签名并校验（无唯一证书时回退 ad-hoc）
  5. 生成干净 ZIP 和含 Applications 快捷方式的 DMG，并校验完整性
  6. 创建 annotated tag、推送 main/tag、创建 GitHub Release
  7. 校验两个上传产物的 SHA-256，并更新 dist/.last_tag、.last_asset 和 .last_assets

正常发布时会隐藏底层命令日志，只显示当前步骤和加载动画；失败时会打印对应日志尾部。
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --tag)
      TAG="${2:-}"
      shift 2
      ;;
    --repo)
      REPO="${2:-}"
      shift 2
      ;;
    --notes-file)
      NOTES_FILE="${2:-}"
      shift 2
      ;;
    --sign-identity)
      SIGN_IDENTITY="${2:-}"
      shift 2
      ;;
    --yes)
      ASSUME_YES=1
      shift
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    --allow-dirty)
      ALLOW_DIRTY=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

require_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "Missing required command: $1" >&2
    exit 1
  fi
}

extract_identity_name() {
  local line="$1"
  if [[ "$line" =~ \"([^\"]+)\" ]]; then
    printf '%s\n' "${BASH_REMATCH[1]}"
  fi
  return 0
}

resolve_signing_identity() {
  local identities explicit matched_name=""
  identities="$(security find-identity -v -p codesigning 2>/dev/null || true)"
  explicit="${SIGN_IDENTITY:-${CODEXBAR_RELEASE_SIGN_IDENTITY:-${CODEXBAR_SIGNING_IDENTITY:-}}}"

  SIGN_IS_DEVELOPER_ID=0
  SIGN_WARNING=""

  if [[ -n "$explicit" ]]; then
    if [[ "$explicit" == "-" ]]; then
      SIGN_IDENTITY="-"
      SIGN_LABEL="ad-hoc (-)"
      SIGN_WARNING="当前使用 ad-hoc 签名，跨版本更新会重置 macOS 辅助功能权限。"
      return 0
    fi

    SIGN_IDENTITY="$explicit"
    SIGN_LABEL="$explicit"
    while IFS= read -r line; do
      [[ -z "$line" ]] && continue
      local hash name
      hash="$(awk '{print $2}' <<< "$line")"
      name="$(extract_identity_name "$line")"
      if [[ "$explicit" == "$hash" || "$explicit" == "$name" ]]; then
        matched_name="$name"
        break
      fi
    done <<< "$identities"

    if [[ -n "$matched_name" ]]; then
      SIGN_LABEL="$matched_name"
      if [[ "$matched_name" == "Developer ID Application:"* ]]; then
        SIGN_IS_DEVELOPER_ID=1
      fi
    elif [[ "$explicit" == "Developer ID Application:"* ]]; then
      SIGN_IS_DEVELOPER_ID=1
    fi
    return 0
  fi

  local dev_id_lines apple_dev_lines dev_id_count apple_dev_count
  dev_id_lines="$(grep -F '"Developer ID Application:' <<< "$identities" || true)"
  dev_id_count="$(awk 'NF { count++ } END { print count + 0 }' <<< "$dev_id_lines")"
  if [[ "$dev_id_count" == 1 ]]; then
    SIGN_IDENTITY="$(awk 'NF { print $2; exit }' <<< "$dev_id_lines")"
    SIGN_LABEL="$(extract_identity_name "$dev_id_lines")"
    if [[ -z "$SIGN_LABEL" ]]; then
      SIGN_LABEL="$SIGN_IDENTITY"
    fi
    SIGN_IS_DEVELOPER_ID=1
    return 0
  fi
  if [[ "$dev_id_count" -gt 1 ]]; then
    SIGN_IDENTITY="-"
    SIGN_LABEL="ad-hoc (-)"
    SIGN_WARNING="检测到多张 Developer ID Application 证书，已回退为 ad-hoc 签名；请用 --sign-identity 或 CODEXBAR_RELEASE_SIGN_IDENTITY 指定证书。"
    return 0
  fi

  apple_dev_lines="$(grep -F '"Apple Development:' <<< "$identities" || true)"
  apple_dev_count="$(awk 'NF { count++ } END { print count + 0 }' <<< "$apple_dev_lines")"
  if [[ "$apple_dev_count" == 1 ]]; then
    SIGN_IDENTITY="$(awk 'NF { print $2; exit }' <<< "$apple_dev_lines")"
    SIGN_LABEL="$(extract_identity_name "$apple_dev_lines")"
    if [[ -z "$SIGN_LABEL" ]]; then
      SIGN_LABEL="$SIGN_IDENTITY"
    fi
    return 0
  fi
  if [[ "$apple_dev_count" -gt 1 ]]; then
    SIGN_IDENTITY="-"
    SIGN_LABEL="ad-hoc (-)"
    SIGN_WARNING="检测到多张 Apple Development 证书，已回退为 ad-hoc 签名；请用 --sign-identity 或 CODEXBAR_RELEASE_SIGN_IDENTITY 指定证书。"
    return 0
  fi

  SIGN_IDENTITY="-"
  SIGN_LABEL="ad-hoc (-)"
  SIGN_WARNING="未检测到可用的唯一签名证书，回退为 ad-hoc 签名；跨版本更新会重置 macOS 辅助功能权限。可用 --sign-identity 或 CODEXBAR_RELEASE_SIGN_IDENTITY 指定证书。"
}

run() {
  if [[ "$DRY_RUN" == 1 ]]; then
    printf '+'
    printf ' %q' "$@"
    printf '\n'
  else
    "$@"
  fi
}

confirm() {
  local prompt="$1"
  if [[ "$ASSUME_YES" == 1 ]]; then
    return 0
  fi
  if [[ ! -t 0 ]]; then
    echo "非交互环境请加 --yes。" >&2
    exit 1
  fi
  prompt_step "$prompt"
  read -r -p "  Continue? [y/N] " reply
  [[ "$reply" == "y" || "$reply" == "Y" ]]
}

choose_release_tag() {
  local suggested="$1"
  local choice custom

  if [[ -n "$TAG" ]]; then
    print_box "Selected release tag" "$TAG"
    return
  fi

  if [[ "$ASSUME_YES" == 1 || ! -t 0 ]]; then
    TAG="$suggested"
    print_box "Selected release tag" "$TAG"
    return
  fi

  prompt_step "Select the version to release"
  printf '  %s1)%s %s%s%s  %srecommended%s\n' "$YELLOW" "$RESET" "$BOLD" "$suggested" "$RESET" "$MUTED" "$RESET"
  printf '  %s2)%s Custom tag\n' "$YELLOW" "$RESET"
  printf '  %sq)%s Cancel\n' "$YELLOW" "$RESET"
  read -r -p "  Choose [1]: " choice

  case "${choice:-1}" in
    1)
      TAG="$suggested"
      ;;
    2)
      read -r -p "  Enter custom tag: " custom
      if [[ -z "$custom" ]]; then
        cancel_release
      fi
      if tag_exists "$custom"; then
        echo "tag 或 release 已存在：$custom" >&2
        exit 1
      fi
      TAG="$custom"
      ;;
    q|Q)
      cancel_release
      ;;
    *)
      echo "无效选择：$choice" >&2
      exit 1
      ;;
  esac

  print_box "Selected release tag" "$TAG"
}

tag_exists() {
  local candidate="$1"
  git rev-parse -q --verify "refs/tags/$candidate" >/dev/null 2>&1 && return 0
  git ls-remote --exit-code --tags origin "refs/tags/$candidate" >/dev/null 2>&1 && return 0
  gh release view "$candidate" --repo "$REPO" >/dev/null 2>&1 && return 0
  return 1
}

next_date_tag() {
  local base candidate suffix
  base="v$(date '+%Y.%m.%d')"
  candidate="$base"
  suffix=1
  while tag_exists "$candidate"; do
    candidate="${base}.${suffix}"
    suffix=$((suffix + 1))
  done
  printf '%s\n' "$candidate"
}

release_notes_from_git() {
  local last_tag="$1"
  local range="$2"
  local asset_name="$3"
  local public_version="$4"
  local bundle_version="$5"
  local sha256="$6"
  local dmg_name="$7"
  local dmg_sha256="$8"
  local changelog

  if [[ -n "$range" ]]; then
    changelog="$(git log "$range" --pretty=format:'- %s（%h）' --no-merges || true)"
  else
    changelog="$(git log --pretty=format:'- %s（%h）' --no-merges || true)"
  fi

  {
    echo "## 更新内容"
    echo
    if [[ -n "$last_tag" ]]; then
      echo "自 ${last_tag} 以来的变更："
      echo
    fi
    if [[ -n "$changelog" ]]; then
      echo "$changelog"
    else
      echo "- 本次发布包含重新打包和发布产物更新。"
    fi
    echo
    echo "## 构建信息"
    echo
    echo "- 发布版本：${public_version}"
    echo "- 构建号：${bundle_version}"
    echo "- 发布产物：${asset_name}"
    echo "- SHA-256：${sha256}"
    echo "- DMG 安装包：${dmg_name}（打开后拖入 Applications）"
    echo "- SHA-256：${dmg_sha256}"
  }
}

require_cmd git
require_cmd gh
require_cmd xcodebuild
require_cmd codesign
require_cmd security
require_cmd hdiutil
require_cmd ditto
require_cmd unzip
require_cmd shasum

resolve_signing_identity

task_start

if [[ ! -d .git ]]; then
  echo "请在仓库根目录运行 scripts/release.sh。" >&2
  exit 1
fi

current_branch="$(git branch --show-current)"
if [[ -z "$current_branch" ]]; then
  echo "当前处于 detached HEAD，不能发布。" >&2
  exit 1
fi

if [[ "$ALLOW_DIRTY" != 1 && -n "$(git status --porcelain --untracked-files=no)" ]]; then
  echo "存在未提交的 tracked 改动，先提交后再发布；如确实需要可加 --allow-dirty。" >&2
  git status --short --untracked-files=no >&2
  exit 1
fi

if [[ -n "$NOTES_FILE" && ! -f "$NOTES_FILE" ]]; then
  echo "notes 文件不存在：$NOTES_FILE" >&2
  exit 1
fi

run_progress "同步标签中" "标签已同步" git fetch origin --tags --prune --prune-tags

if [[ -n "$TAG" ]] && tag_exists "$TAG"; then
  echo "tag 或 release 已存在：$TAG" >&2
  exit 1
fi

last_release_tag="$(gh release list --repo "$REPO" --limit 1 --json tagName --jq '.[0].tagName' 2>/dev/null || true)"
if [[ -z "$last_release_tag" || "$last_release_tag" == "null" ]]; then
  last_release_tag="$(git describe --tags --abbrev=0 2>/dev/null || true)"
fi
print_box "Last release tag" "${last_release_tag:-undefined}"

suggested_tag="$(next_date_tag)"
choose_release_tag "$suggested_tag"

if [[ ! "$TAG" =~ ^v([0-9]{4})\.([0-9]{2})\.([0-9]{2})(\.([1-9][0-9]*))?$ ]]; then
  echo "发布 tag 必须使用日期版本格式 vYYYY.MM.DD[.N]，且序号不能有前导 0：$TAG" >&2
  exit 1
fi

release_year="${BASH_REMATCH[1]}"
release_month="${BASH_REMATCH[2]}"
release_day="${BASH_REMATCH[3]}"
release_sequence="${BASH_REMATCH[5]:-}"
release_date="${release_year}-${release_month}-${release_day}"
validated_release_date="$(date -j -f '%Y-%m-%d' "$release_date" '+%Y-%m-%d' 2>/dev/null || true)"
if [[ "$validated_release_date" != "$release_date" ]]; then
  echo "发布 tag 包含无效日期：$TAG" >&2
  exit 1
fi

release_range=""
if [[ -n "$last_release_tag" ]] && git rev-parse -q --verify "${last_release_tag}^{commit}" >/dev/null 2>&1; then
  release_range="${last_release_tag}..HEAD"
fi

date_suffix="${release_year}${release_month}${release_day}"
if [[ -n "$release_sequence" ]]; then
  date_suffix="${date_suffix}.${release_sequence}"
fi
bundle_version="$date_suffix"
marketing_version="${release_year}.${release_month}.${release_day}"
public_version="$TAG"
# Older installed versions match this ZIP prefix on GitHub’s web fallback.
asset_name="codexAppBar-${public_version}-release.zip"
asset_path="dist/${asset_name}"
# Keep the ZIP before the DMG in GitHub's filename ordering. Older clients
# pair the ZIP URL with the first page digest, so they need ZIP first to upgrade.
dmg_name="Gauge-${public_version}-setup.dmg"
dmg_path="dist/${dmg_name}"
app_path="${ARCHIVE_PATH}/${APP_RELATIVE_PATH}"

print_box "Release target" "Repo:   $REPO
Branch: $current_branch
Tag:    $TAG
Range:  ${release_range:-<all commits>}
Version: $public_version
Marketing: $marketing_version
Build:  $bundle_version
Signing: $SIGN_LABEL
ZIP:    $asset_path
DMG:    $dmg_path"

if [[ -n "$SIGN_WARNING" ]]; then
  printf '%s│%s  %s警告：%s%s\n' "$DIM" "$RESET" "$YELLOW" "$SIGN_WARNING" "$RESET" >&2
fi

confirm "确认开始构建并发布 ${TAG}？" || {
  cancel_release
}

archive_cmd=(
  xcodebuild
  -project "$PROJECT"
  -scheme "$SCHEME"
  -configuration "$CONFIGURATION"
  -archivePath "$ARCHIVE_PATH"
  clean archive
  "MARKETING_VERSION=$marketing_version"
  "CURRENT_PROJECT_VERSION=$bundle_version"
  CODE_SIGNING_ALLOWED=YES
  "CODE_SIGN_IDENTITY=$SIGN_IDENTITY"
  CODE_SIGN_STYLE=Manual
  DEVELOPMENT_TEAM=
)
if [[ "$SIGN_IS_DEVELOPER_ID" == 1 ]]; then
  archive_cmd+=("OTHER_CODE_SIGN_FLAGS=--timestamp")
fi

run_progress "编译并签名中" "编译并签名完成" "${archive_cmd[@]}"

if [[ "$DRY_RUN" != 1 && ! -d "$app_path" ]]; then
  echo "archive 中未找到 app：$app_path" >&2
  exit 1
fi

run_progress "签名校验中" "签名校验完成" codesign --verify --deep --strict --verbose=2 "$app_path"

if [[ "$DRY_RUN" != 1 && "$SIGN_IDENTITY" != "-" ]]; then
  if codesign -dvv "$app_path" 2>&1 | grep -q '^Signature=adhoc$'; then
    echo "签名校验失败：预期使用证书 ${SIGN_LABEL}，但产物仍是 ad-hoc 签名。" >&2
    exit 1
  fi
fi

run mkdir -p dist
run rm -f "$asset_path"
run_progress "打包中" "打包完成" ditto --norsrc -c -k --keepParent "$app_path" "$asset_path"

if [[ "$DRY_RUN" != 1 ]]; then
  if unzip -l "$asset_path" | grep -qE '(^|/)\._|\.DS_Store'; then
    echo "zip 中包含 ._* 或 .DS_Store，请检查打包命令。" >&2
    exit 1
  fi
fi

run_progress "ZIP 完整性校验中" "ZIP 校验完成" unzip -t "$asset_path"
run_progress "DMG 打包及校验中" "DMG 打包及校验完成" bash scripts/package-dmg.sh "$app_path" "$dmg_path" "Gauge $public_version"

sha256="dry-run"
dmg_sha256="dry-run"
if [[ "$DRY_RUN" != 1 ]]; then
  dmg_sha256="$(shasum -a 256 "$dmg_path" | awk '{print $1}')"
  sha256="$(shasum -a 256 "$asset_path" | awk '{print $1}')"
fi

notes_tmp="$(mktemp -t codexbar-release-notes.XXXXXX.md)"
TEMP_FILES+=("$notes_tmp")
if [[ -n "$NOTES_FILE" ]]; then
  cp "$NOTES_FILE" "$notes_tmp"
else
  release_notes_from_git "$last_release_tag" "$release_range" "$asset_name" "$public_version" "$bundle_version" "$sha256" "$dmg_name" "$dmg_sha256" > "$notes_tmp"
fi

echo
step "Release notes preview"
cat "$notes_tmp"
echo

confirm "确认创建 tag、推送并发布 GitHub Release？" || {
  cancel_release
}

run_progress "创建 tag 中" "tag 已创建" git tag -a "$TAG" -m "Gauge $TAG"
run_progress "推送 main 中" "main 已推送" git push origin "$current_branch"
run_progress "推送 tag 中" "tag 已推送" git push origin "$TAG"

run_progress "发布 GitHub Release 中" "GitHub Release 已发布" gh release create "$TAG" "$asset_path" "$dmg_path" \
  --repo "$REPO" \
  --title "Gauge $TAG" \
  --notes-file "$notes_tmp" \
  --latest

release_url=""
asset_url=""
if [[ "$DRY_RUN" != 1 ]]; then
  for package in "$asset_path" "$dmg_path"; do
    package_name="${package##*/}"
    expected_digest="sha256:$(shasum -a 256 "$package" | awk '{print $1}')"
    remote_digest="$(gh release view "$TAG" --repo "$REPO" --json assets --jq ".assets[] | select(.name == \"${package_name}\") | .digest")"
    if [[ "$remote_digest" != "$expected_digest" ]]; then
      echo "远端 ${package_name} SHA 缺失或不一致：${remote_digest} != ${expected_digest}" >&2
      exit 1
    fi
  done
  release_url="$(gh release view "$TAG" --repo "$REPO" --json url --jq '.url' 2>/dev/null || true)"
  asset_url="$(gh release view "$TAG" --repo "$REPO" --json assets --jq ".assets[] | select(.name == \"${asset_name}\") | .url" 2>/dev/null || true)"
fi

run_progress "同步本地标签中" "本地标签已同步" git fetch --tags --prune --prune-tags
if [[ "$DRY_RUN" != 1 ]]; then
  printf '%s\n' "$TAG" > dist/.last_tag
  printf '%s\n' "$asset_name" > dist/.last_asset
  printf '%s\n' "$asset_name" "$dmg_name" > dist/.last_assets
fi

echo
echo "发布完成：${TAG}"
if [[ -n "${release_url:-}" ]]; then
  echo "Release：${release_url}"
fi
if [[ -n "${asset_url:-}" ]]; then
  echo "GitHub 包：${asset_url}"
fi
echo "产物：${asset_path}"
echo "SHA-256：${sha256}"
echo "DMG：${dmg_path}"
echo "DMG SHA-256：${dmg_sha256}"
