#!/usr/bin/env bash
## 众神擂台：英雄牌局 —— Android 打包脚本
## 用法：
##   tools/package.sh              # 运行测试并导出 debug APK
##   tools/package.sh --release    # 运行测试并导出 release APK
##   tools/package.sh --skip-tests # 跳过自动化测试
## 可通过 GODOT_BIN、ANDROID_HOME、JAVA_HOME 覆盖环境探测结果。

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODE="debug"
PRESET="Android"
OUTPUT=""
RUN_TESTS=1
LOG_DIR="$ROOT/build/logs"

usage() {
	cat <<'EOF'
用法：tools/package.sh [选项]

选项：
  --debug                 导出 debug APK（默认）
  --release               导出 release APK（需要配置正式 keystore）
  --skip-tests            跳过导出前的自动化测试
  --preset <名称>         指定 export_presets.cfg 中的预设名（默认 Android）
  -o, --output <路径>     指定输出文件路径（默认 build/android/gods_arena-<模式>.apk）
  -h, --help              显示本帮助

环境变量：
  GODOT_BIN               指定 Godot 可执行文件（默认优先使用 .tools/Godot.app）
  ANDROID_HOME            指定 Android SDK 路径
  JAVA_HOME               指定 JDK 17+ 路径
EOF
}

info() { printf '[信息] %s\n' "$*"; }
warn() { printf '[警告] %s\n' "$*" >&2; }
fail() { printf '[错误] %s\n' "$*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
	case "$1" in
		--debug) MODE="debug" ;;
		--release) MODE="release" ;;
		--skip-tests) RUN_TESTS=0 ;;
		--preset)
			[[ $# -ge 2 ]] || fail "--preset 需要指定预设名称"
			PRESET="$2"
			shift
			;;
		-o|--output)
			[[ $# -ge 2 ]] || fail "$1 需要指定输出路径"
			OUTPUT="$2"
			shift
			;;
		-h|--help)
			usage
			exit 0
			;;
		*)
			printf '[错误] 未知参数：%s\n\n' "$1" >&2
			usage >&2
			exit 2
			;;
	esac
	shift
done

cd "$ROOT"

# 读取 Godot 编辑器设置中的路径（优先命令行环境变量，其次编辑器配置）
editor_setting() {
	local key="$1" major_minor="$2" file value
	local files=(
		"$HOME/Library/Application Support/Godot/editor_settings-${major_minor}.tres"
		"${XDG_CONFIG_HOME:-$HOME/.config}/godot/editor_settings-${major_minor}.tres"
	)
	for file in "${files[@]}"; do
		[[ -f "$file" ]] || continue
		value="$(grep -m1 "^${key}=" "$file" 2>/dev/null | sed -E 's/^[^=]+="?//; s/"?$//' || true)"
		if [[ -n "$value" ]]; then
			printf '%s' "$value"
			return 0
		fi
	done
	return 1
}

# 1. 定位 Godot 可执行文件
GODOT="${GODOT_BIN:-}"
if [[ -z "$GODOT" ]]; then
	for candidate in "$ROOT/.tools/Godot.app/Contents/MacOS/Godot" "$(command -v godot 2>/dev/null || true)" "$(command -v godot4 2>/dev/null || true)"; do
		if [[ -n "$candidate" && -x "$candidate" ]]; then
			GODOT="$candidate"
			break
		fi
	done
fi
[[ -n "$GODOT" && -x "$GODOT" ]] || fail "未找到 Godot 可执行文件，请安装 Godot 4.4+ 或设置 GODOT_BIN。"

# 2. 解析 Godot 版本（示例：4.8.stable.official.6b1d9928d → 4.8.stable / 4.8）
GODOT_VERSION_RAW="$("$GODOT" --version 2>/dev/null | tr -d '\r' | tail -n 1 || true)"
if [[ "$GODOT_VERSION_RAW" =~ ^([0-9]+\.[0-9]+(\.[0-9]+)?\.[A-Za-z0-9]+) ]]; then
	VERSION_TAG="${BASH_REMATCH[1]}"
else
	VERSION_TAG="$GODOT_VERSION_RAW"
fi
[[ -n "$VERSION_TAG" ]] || fail "无法读取 Godot 版本号：$GODOT"
MAJOR_MINOR="$(printf '%s' "$VERSION_TAG" | sed -E 's/^([0-9]+\.[0-9]+).*/\1/')"
info "Godot：$GODOT（$GODOT_VERSION_RAW）"

# 3. 检查预设
PRESET_FILE="$ROOT/export_presets.cfg"
[[ -f "$PRESET_FILE" ]] || fail "缺少 export_presets.cfg。"
grep -Fq "name=\"$PRESET\"" "$PRESET_FILE" || fail "export_presets.cfg 中未找到预设「$PRESET」。"

# 4. 检查导出模板（Godot 仅从固定目录读取，必须与编辑器版本严格一致）
EXPECTED_TEMPLATES_DIR="$HOME/Library/Application Support/Godot/export_templates/$VERSION_TAG"
if [[ ! -d "$HOME/Library/Application Support/Godot" ]]; then
	EXPECTED_TEMPLATES_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/godot/export_templates/$VERSION_TAG"
fi
MISSING_TEMPLATES=()
for template_file in android_debug.apk android_release.apk; do
	if [[ ! -f "$EXPECTED_TEMPLATES_DIR/$template_file" ]]; then
		MISSING_TEMPLATES+=("$template_file")
	fi
done
if (( ${#MISSING_TEMPLATES[@]} > 0 )); then
	printf '[错误] 未找到 Godot %s 的 Android 导出模板：%s\n' "$VERSION_TAG" "${MISSING_TEMPLATES[*]}" >&2
	printf '  期望目录：%s\n' "$EXPECTED_TEMPLATES_DIR" >&2
	printf '  解决方式：打开 Godot 编辑器 → Editor → Manage Export Templates → Download and Install（版本须为 %s）。\n' "$VERSION_TAG" >&2
	printf '  或手动下载对应版本的导出模板（.tpz 解压后的内容）放到上述目录。\n' >&2
	exit 1
fi
info "导出模板：$EXPECTED_TEMPLATES_DIR"

# 5. 检查 Android SDK
SDK_DIR="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
if [[ -z "$SDK_DIR" ]]; then
	SDK_DIR="$(editor_setting 'export/android/android_sdk_path' "$MAJOR_MINOR" || true)"
fi
[[ -n "$SDK_DIR" && -d "$SDK_DIR" ]] || fail "未找到 Android SDK，请设置 ANDROID_HOME 或在 Godot 编辑器中配置 Export → Android。"
compgen -G "$SDK_DIR/platforms/android-*" >/dev/null || fail "Android SDK 缺少 platforms 组件：$SDK_DIR/platforms"
compgen -G "$SDK_DIR/build-tools/*" >/dev/null || fail "Android SDK 缺少 build-tools 组件：$SDK_DIR/build-tools"
info "Android SDK：$SDK_DIR"

# 6. 检查 JDK（Godot Android 导出要求 JDK 17+）
JAVA_BIN=""
JDK_DIR="${JAVA_HOME:-}"
if [[ -z "$JDK_DIR" ]]; then
	JDK_DIR="$(editor_setting 'export/android/java_sdk_path' "$MAJOR_MINOR" || true)"
fi
if [[ -n "$JDK_DIR" && -x "$JDK_DIR/bin/java" ]]; then
	JAVA_BIN="$JDK_DIR/bin/java"
elif command -v java >/dev/null 2>&1; then
	JAVA_BIN="$(command -v java)"
fi
[[ -n "$JAVA_BIN" ]] || fail "未找到 Java，请安装 JDK 17+ 并设置 JAVA_HOME。"
JAVA_VERSION_LINE="$("$JAVA_BIN" -version 2>&1 | head -n 1 || true)"
JAVA_VERSION="$(printf '%s' "$JAVA_VERSION_LINE" | sed -E 's/.*"([^"]+)".*/\1/')"
JAVA_MAJOR="${JAVA_VERSION%%.*}"
if [[ "$JAVA_MAJOR" == "1" ]]; then
	JAVA_MAJOR="$(printf '%s' "$JAVA_VERSION" | cut -d. -f2)"
fi
if [[ "$JAVA_MAJOR" =~ ^[0-9]+$ ]] && (( JAVA_MAJOR < 17 )); then
	fail "JDK 版本过低（当前 $JAVA_VERSION），Android 导出需要 JDK 17+。"
fi
info "JDK：$JAVA_BIN（$JAVA_VERSION）"

# 7. release 签名提示
if [[ "$MODE" == "release" ]]; then
	RELEASE_STORE="$(grep -m1 '^keystore/release=' "$PRESET_FILE" | sed -E 's/^[^=]+="?//; s/"?$//' || true)"
	if [[ -z "$RELEASE_STORE" ]]; then
		warn "export_presets.cfg 未配置 keystore/release，将使用 Godot 默认签名配置；正式发布前请配置正式 keystore（不要提交到仓库）。"
	fi
fi

# 8. 默认输出路径
if [[ -z "$OUTPUT" ]]; then
	OUTPUT="build/android/gods_arena-${MODE}.apk"
fi
mkdir -p "$(dirname "$OUTPUT")" "$LOG_DIR"

# 9. 导入资源与运行测试
info "导入项目资源..."
if ! "$GODOT" --headless --path "$ROOT" --import > "$LOG_DIR/import.log" 2>&1; then
	printf '[错误] 资源导入失败，日志：%s\n' "$LOG_DIR/import.log" >&2
	tail -n 20 "$LOG_DIR/import.log" >&2 || true
	exit 1
fi

run_test() {
	local scene="$1" log_name="$2"
	info "运行测试：$scene"
	if ! "$GODOT" --headless --path "$ROOT" "$scene" 2>&1 | tee "$LOG_DIR/$log_name"; then
		printf '[错误] 测试失败：%s（日志：%s）\n' "$scene" "$LOG_DIR/$log_name" >&2
		exit 1
	fi
}

if [[ "$RUN_TESTS" -eq 1 ]]; then
	run_test "res://tests/test_runner.tscn" "test_runner.log"
	run_test "res://tests/ui_smoke.tscn" "ui_smoke.log"
else
	warn "已跳过自动化测试（--skip-tests）。"
fi

# 10. 导出 APK
EXPORT_FLAG="--export-debug"
if [[ "$MODE" == "release" ]]; then
	EXPORT_FLAG="--export-release"
fi
info "开始导出 $PRESET（$MODE）→ $OUTPUT"
rm -f "$OUTPUT"
if ! "$GODOT" --headless --path "$ROOT" "$EXPORT_FLAG" "$PRESET" "$OUTPUT" 2>&1 | tee "$LOG_DIR/export-${MODE}.log"; then
	printf '[错误] 导出失败，日志：%s\n' "$LOG_DIR/export-${MODE}.log" >&2
	exit 1
fi
if [[ ! -s "$OUTPUT" ]]; then
	printf '[错误] 导出命令已结束，但未生成有效文件：%s（日志：%s）\n' "$OUTPUT" "$LOG_DIR/export-${MODE}.log" >&2
	exit 1
fi

SIZE="$(du -h "$OUTPUT" | awk '{print $1}')"
if command -v shasum >/dev/null 2>&1; then
	SHA256="$(shasum -a 256 "$OUTPUT" | awk '{print $1}')"
else
	SHA256="$(sha256sum "$OUTPUT" | awk '{print $1}')"
fi
printf '\n[完成] 打包成功：%s（%s）\n' "$OUTPUT" "$SIZE"
printf '       SHA256：%s\n' "$SHA256"
