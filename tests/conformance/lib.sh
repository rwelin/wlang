# The test metadata and layout of the suite (README "Layout", "Metadata",
# "Running a test"), as shell functions: sourced by run.sh, and by the
# scripts of an implementation that walk the suite too (w1's
# compiler/tests/check_valid.sh). Set SUITE, the suite's directory, first.

# header FILE KEY...: the values of the "// KEY: value" lines of FILE's
# leading comment block (every line of a .meta file), one line per KEY in
# order; the values of a repeated key are joined by spaces.
header() {
    _meta=$1; shift
    awk -v keys="$*" '
        BEGIN { n = split(keys, k, " ") }
        FILENAME !~ /\.meta$/ && !/^\/\// { exit }
        { s = $0; sub(/^\/\/[ \t]*/, "", s)
          for (i = 1; i <= n; i++) if (index(s, k[i] ":") == 1) {
              v = substr(s, length(k[i]) + 2); sub(/^[ \t]+/, "", v); sub(/[ \t]+$/, "", v)
              out[i] = out[i] (out[i] == "" ? "" : " ") v } }
        END { for (i = 1; i <= n; i++) print out[i] }' "$_meta"
}

# test_info T: sets name meta prog base kind flags args cmd stderr_mode
# stdout_mode rules
test_info() {
    case $1 in
    */) name=${1%/}; meta=$SUITE/$name.meta; prog=$(basename "$name") ;;
    *)  name=${1%.w}; meta=$SUITE/$1; prog=$(basename "$1")
        [ -f "$SUITE/$name.meta" ] && meta=$SUITE/$name.meta ;;
    esac
    base=$SUITE/$name
    { read -r kind; read -r flags; read -r args; read -r cmd
      read -r stderr_mode; read -r stdout_mode; read -r rules; } <<END
$(header "$meta" kind flags args cmd stderr stdout rules)
END
}

# list_tests: every test, sorted: S/NAME.w (a file test) and S/NAME/ (a
# directory test, with S/NAME.meta)
list_tests() {
    (cd "$SUITE" && {
        for f in */*.w; do [ -f "$f" ] && echo "$f"; done
        for m in */*.meta; do [ -d "${m%.meta}" ] && echo "${m%.meta}/"; done
    } | sort)
}

# copy_test T DIR: the program of test T (NAME.w or NAME/) and the contents
# of NAME.files/ into the directory DIR
copy_test() {
    cp -R "$SUITE/${1%/}" "$2/"
    _files=$SUITE/${1%/}; _files=${_files%.w}.files
    if [ -d "$_files" ]; then cp -R "$_files/." "$2/"; fi
}
