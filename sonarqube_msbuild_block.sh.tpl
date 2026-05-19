# Bash fragment for one C# module's begin/build/end block.
# _SQ_TOKEN and _SQ_HOST must be set in the outer script before these blocks run.
# MSYS_NO_PATHCONV / MSYS2_ARG_CONV_EXCL prevent MSYS bash from converting
# /k: and /d: arguments into Windows drive paths (stripping the leading /).
# DOTNET_ROOT is resolved from the real (non-symlink) dotnet.exe location so the
# SDK directories (sdk/, shared/, host/) are discoverable at runtime.
echo 'Resolving DOTNET_ROOT from {dotnet}...'
_DOTNET_REAL=$(realpath "{dotnet}" 2>/dev/null || readlink -f "{dotnet}" 2>/dev/null || "{dotnet}")
_DOTNET_WIN=$(cygpath -w "$_DOTNET_REAL")
export DOTNET_ROOT=$(cygpath -w "$(dirname "$_DOTNET_REAL")")
echo "DOTNET_ROOT=$DOTNET_ROOT"

echo 'Dereferencing Bazel runfile symlinks for analysis...'
find . -type d \( -name 'bin' -o -name 'obj' \) -prune -o -type l -print | grep -E '\.(cs|js|ts|mjs|cjs|vue|jsx|tsx|properties)$' | while IFS= read -r _f; do
    _tgt=$(readlink -f "$_f" 2>/dev/null)
    if [ -n "$_tgt" ] && [ -f "$_tgt" ]; then
        cp -L "$_f" "$_f.sonar_real" 2>/dev/null && rm "$_f" && mv "$_f.sonar_real" "$_f"
    fi
done
echo '...done.'

echo 'Running SonarScanner MSBuild begin for {project_key}...'
_SQ_BASEDIR=$(cygpath -w "$PWD")
MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL="*" "$_DOTNET_WIN" "{sonar_scanner_msbuild}" begin /k:"{project_key}" /n:"{project_name}" /d:sonar.token="${_SQ_TOKEN}" /d:sonar.host.url="${_SQ_HOST}" /d:sonar.projectBaseDir="$_SQ_BASEDIR" /d:sonar.exclusions="**/bin/**,**/obj/**" /d:sonar.test.exclusions="**/bin/**,**/obj/**"

echo 'Building MSBuild targets...'
{build_commands}
echo 'Running SonarScanner MSBuild end...'
MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL="*" "$_DOTNET_WIN" "{sonar_scanner_msbuild}" end /d:sonar.token="${_SQ_TOKEN}"

