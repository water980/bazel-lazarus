LazBuildToolchainInfo = provider(
    doc = "Toolchain configuration for building Lazarus/FPC projects.",
    fields = {
        "lazbuild": "File or string path to the lazbuild executable.",
        "tools": "depset of tool files required at execution time.",
        "default_ws": "Optional default widgetset (e.g. gtk2, qt5, cocoa, win32).",
    },
)

def _lazbuild_toolchain_impl(ctx):
    tool_file = ctx.file.lazbuild_bin
    tool_path = tool_file.path if tool_file else ctx.attr.lazbuild_cmd
    tool_deps = depset([tool_file]) if tool_file else depset()
    return [
        platform_common.ToolchainInfo(
            lazbuild_info = LazBuildToolchainInfo(
                lazbuild = tool_path,
                tools = tool_deps,
                default_ws = ctx.attr.default_ws,
            ),
        ),
    ]

lazbuild_toolchain = rule(
    implementation = _lazbuild_toolchain_impl,
    attrs = {
        "lazbuild_bin": attr.label(
            allow_single_file = True,
            doc = "Hermetic or repository-provided lazbuild binary.",
        ),
        "lazbuild_cmd": attr.string(
            default = "lazbuild",
            doc = "Fallback command name if no lazbuild_bin label is provided.",
        ),
        "default_ws": attr.string(
            default = "",
            doc = "Optional default LCL widgetset passed via --ws=.",
        ),
    },
)

def _lazbuild_impl(ctx):
    tc = ctx.toolchains["//tools/lazbuild:toolchain_type"].lazbuild_info
    project = ctx.file.project
    output = ctx.actions.declare_file(ctx.label.name + ctx.attr.out_ext)

    inputs = depset([project] + ctx.files.srcs, transitive = [tc.tools])
    ws = ctx.attr.widgetset if ctx.attr.widgetset else tc.default_ws

    args = ctx.actions.args()
    args.add(project.path)
    args.add(project.dirname)
    args.add(ctx.attr.binary)
    args.add(output.path)
    args.add(tc.lazbuild)
    args.add(ws)
    args.add("1" if ctx.attr.build_all else "0")
    args.add_all(ctx.attr.lazbuild_args)
    args.add("--")
    args.add_all([f.path for f in ctx.files.srcs])

    script = "\n".join([
        "set -eu",
        'PROJECT="$1"',
        'PROJECT_DIR="$2"',
        'BINARY="$3"',
        'OUTPUT="$4"',
        'LAZBUILD="$5"',
        'WS="$6"',
        'BUILD_ALL="$7"',
        "shift 7",
        "EXTRA_ARGS=()",
        'while [ "$#" -gt 0 ]; do',
        '  if [ "$1" = "--" ]; then',
        "    shift",
        "    break",
        "  fi",
        '  EXTRA_ARGS+=("$1")',
        "  shift",
        "done",
        'EXECROOT="$PWD"',
        'TMP="$(mktemp -d)"',
        'trap \'rm -rf "$TMP"\' EXIT',
        'mkdir -p "$TMP/$PROJECT_DIR"',
        'cp "$EXECROOT/$PROJECT" "$TMP/$PROJECT"',
        'for FILE in "$@"; do',
        '  mkdir -p "$TMP/$(dirname "$FILE")"',
        '  cp "$EXECROOT/$FILE" "$TMP/$FILE"',
        "done",
        'cd "$TMP"',
        "CMD=(\"$LAZBUILD\" --no-write-project --pcp=\"$TMP/.lazarus\")",
        'if [ "$BUILD_ALL" = "1" ]; then',
        '  CMD+=("--build-all")',
        "fi",
        'if [ -n "$WS" ]; then',
        '  CMD+=("--ws=$WS")',
        "fi",
        'if [ "${#EXTRA_ARGS[@]}" -gt 0 ]; then',
        '  CMD+=("${EXTRA_ARGS[@]}")',
        "fi",
        'CMD+=("$PROJECT")',
        '"${CMD[@]}"',
        'test -f "$TMP/$PROJECT_DIR/$BINARY"',
        'cp "$TMP/$PROJECT_DIR/$BINARY" "$EXECROOT/$OUTPUT"',
    ])

    ctx.actions.run_shell(
        inputs = inputs,
        outputs = [output],
        arguments = [args],
        command = script,
        mnemonic = "LazBuild",
        progress_message = "Building Lazarus project %{label}",
        use_default_shell_env = True,
    )

    return DefaultInfo(files = depset([output]))

lazbuild = rule(
    implementation = _lazbuild_impl,
    attrs = {
        "project": attr.label(
            mandatory = True,
            allow_single_file = [".lpi"],
        ),
        "srcs": attr.label_list(allow_files = True),
        "binary": attr.string(mandatory = True),
        "out_ext": attr.string(default = ""),
        "widgetset": attr.string(default = ""),
        "build_all": attr.bool(default = True),
        "lazbuild_args": attr.string_list(default = []),
    },
    toolchains = ["//tools/lazbuild:toolchain_type"],
)
