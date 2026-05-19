"""MSBuild integration for bazel-sonarqube."""

load("@rules_msbuild//dotnet/private:providers.bzl", "NuGetPackageVersionInfo")

SqMsbuildInfo = provider(
    doc = "MSBuild scanner info for a C# sq_project module.",
    fields = {
        "csproj_files": "depset of .csproj File objects to build",
        "bazel_targets": "list of Bazel target label strings to build via bazel build",
        "dotnet": "dotnet executable File",
        "sonar_scanner_msbuild": "dotnet-sonarscanner executable File",
        "sonar_scanner_msbuild_runfiles": "runfiles needed by the sonar_scanner_msbuild tool",
        "dotnet_runfiles": "runfiles needed by the dotnet binary",
    },
)

def _msbuild_csproj_aspect_impl(target, ctx):
    """Collect .csproj files from msbuild_binary / msbuild_test targets."""
    csproj = []
    if hasattr(ctx.rule.attr, "project_file") and ctx.rule.attr.project_file != None:
        for f in ctx.rule.attr.project_file.files.to_list():
            if f.extension == "csproj":
                csproj.append(f)
    return [OutputGroupInfo(_sq_csproj = depset(csproj))]

msbuild_csproj_aspect = aspect(
    implementation = _msbuild_csproj_aspect_impl,
    attr_aspects = [],
)

def build_msbuild_info(ctx):
    """Build SqMsbuildInfo from an _sq_project rule context.

    Returns a (SqMsbuildInfo | None, runfiles) tuple.
    """
    if not ctx.attr.msbuild_targets:
        return None, ctx.runfiles(files = [])

    csproj_files = []
    for t in ctx.attr.msbuild_targets:
        for f in t[OutputGroupInfo]._sq_csproj.to_list():
            csproj_files.append(f)

    if not csproj_files or not ctx.attr.dotnet or not ctx.attr.sonar_scanner_msbuild:
        return None, ctx.runfiles(files = [])

def collect_csproj_files(ctx):
    """Collect .csproj files and target labels from an _sq_project rule context.

    Returns a (csproj_files list, bazel_targets list) tuple.
    Used when dotnet is not provided at sq_project level but will be supplied
    by the parent sonarqube rule.
    """
    if not ctx.attr.msbuild_targets:
        return [], []

    csproj_files = []
    for t in ctx.attr.msbuild_targets:
        for f in t[OutputGroupInfo]._sq_csproj.to_list():
            csproj_files.append(f)

    bazel_targets = [
        "//%s:%s" % (t.label.package, t.label.name)
        for t in ctx.attr.msbuild_targets
    ]
    return csproj_files, bazel_targets

def build_msbuild_info_from_parent(ctx, csproj_files, bazel_target_labels):
    """Build SqMsbuildInfo using dotnet/scanner attrs from the sonarqube rule context.

    This allows dotnet, dotnet_sdk, and sonar_scanner_msbuild to be defined once
    on the sonarqube rule rather than repeated on every sq_project module.

    Args:
        ctx: sonarqube rule context with dotnet, dotnet_sdk, sonar_scanner_msbuild attrs.
        csproj_files: list of .csproj File objects collected from modules.
        bazel_target_labels: list of Bazel target label strings.

    Returns a (SqMsbuildInfo | None, runfiles) tuple.
    """
    if not csproj_files or not ctx.attr.dotnet or not ctx.attr.sonar_scanner_msbuild:
        return None, ctx.runfiles(files = [])

    dotnet_file = ctx.files.dotnet[0]

    if NuGetPackageVersionInfo in ctx.attr.sonar_scanner_msbuild:
        pkg_files = ctx.attr.sonar_scanner_msbuild[NuGetPackageVersionInfo].all_files.to_list()
        pkg_dlls = [f for f in pkg_files if f.basename == "SonarScanner.MSBuild.dll"]
        if not pkg_dlls:
            pkg_dlls = [f for f in pkg_files if f.extension == "dll" and "SonarScanner" in f.basename and "MSBuild" in f.basename]
        if not pkg_dlls:
            fail("sonar_scanner_msbuild: no SonarScanner.MSBuild.dll found in NuGet package")
        scanner_file = pkg_dlls[0]
        scanner_runfiles = ctx.runfiles(files = pkg_files)
    else:
        scanner_file = ctx.files.sonar_scanner_msbuild[0]
        scanner_runfiles = ctx.attr.sonar_scanner_msbuild[DefaultInfo].default_runfiles

    sdk_files = []
    for t in ctx.attr.dotnet_sdk:
        sdk_files += t[DefaultInfo].files.to_list()

    msbuild_info = SqMsbuildInfo(
        csproj_files = depset(csproj_files),
        bazel_targets = bazel_target_labels,
        dotnet = dotnet_file,
        sonar_scanner_msbuild = scanner_file,
        sonar_scanner_msbuild_runfiles = scanner_runfiles,
        dotnet_runfiles = ctx.attr.dotnet[DefaultInfo].default_runfiles,
    )
    extra_runfiles = (
        ctx.runfiles(files = csproj_files + [dotnet_file, scanner_file] + sdk_files)
            .merge(scanner_runfiles)
            .merge(ctx.attr.dotnet[DefaultInfo].default_runfiles)
    )
    return msbuild_info, extra_runfiles

    dotnet_file = ctx.files.dotnet[0]

    # sonar_scanner_msbuild accepts either a NuGetPackageVersionInfo target
    # (e.g. @nuget_deps//dotnet-sonarscanner:11.2.0) or a plain file label.
    if NuGetPackageVersionInfo in ctx.attr.sonar_scanner_msbuild:
        pkg_files = ctx.attr.sonar_scanner_msbuild[NuGetPackageVersionInfo].all_files.to_list()
        # dotnet-sonarscanner is a .NET global tool: entry point is SonarScanner.MSBuild.dll
        pkg_dlls = [f for f in pkg_files if f.basename == "SonarScanner.MSBuild.dll"]
        if not pkg_dlls:
            pkg_dlls = [f for f in pkg_files if f.extension == "dll" and "SonarScanner" in f.basename and "MSBuild" in f.basename]
        if not pkg_dlls:
            fail("sonar_scanner_msbuild: no SonarScanner.MSBuild.dll found in NuGet package")
        scanner_file = pkg_dlls[0]
        scanner_runfiles = ctx.runfiles(files = pkg_files)
    else:
        scanner_file = ctx.files.sonar_scanner_msbuild[0]
        scanner_runfiles = ctx.attr.sonar_scanner_msbuild[DefaultInfo].default_runfiles

    # Collect extra SDK files (fxr, shared, etc.) needed by dotnet at runtime.
    sdk_files = []
    for t in ctx.attr.dotnet_sdk:
        sdk_files += t[DefaultInfo].files.to_list()

    msbuild_info = SqMsbuildInfo(
        csproj_files = depset(csproj_files),
        bazel_targets = ["//%s:%s" % (t.label.package, t.label.name) for t in ctx.attr.msbuild_targets],
        dotnet = dotnet_file,
        sonar_scanner_msbuild = scanner_file,
        sonar_scanner_msbuild_runfiles = scanner_runfiles,
        dotnet_runfiles = ctx.attr.dotnet[DefaultInfo].default_runfiles,
    )
    extra_runfiles = (
        ctx.runfiles(files = csproj_files + [dotnet_file, scanner_file] + sdk_files)
            .merge(scanner_runfiles)
            .merge(ctx.attr.dotnet[DefaultInfo].default_runfiles)
    )
    return msbuild_info, extra_runfiles

def generate_msbuild_script(ctx, msbuild_infos, template_file, sq_properties_file, sonar_scanner, script_file):
    """Generate the MSBuild + SonarScanner bash script via Bazel actions.

    Expands the per-module block template for each entry in msbuild_infos, then
    concatenates header + blocks + footer into script_file via a shell action.

    Args:
        ctx: Rule context.
        msbuild_infos: List of SqMsbuildInfo values.
        template_file: sonarqube_msbuild_block.sh.tpl File.
        sq_properties_file: The sonar-project.properties File.
        sonar_scanner: sonar_scanner executable File.
        script_file: Pre-declared output File to write the final bash script to.
    """

    # Header: parse -Dsonar.token / -Dsonar.host.url from args, then hide the
    # sonar-project.properties file so the MSBuild scanner does not reject it.
    header_content = (
        "#!/bin/bash\n" +
        "set -e\n\n" +
        "_SQ_TOKEN=\"\"\n" +
        "_SQ_HOST=\"\"\n" +
        "for _SQ_ARG in \"$@\"; do\n" +
        "  case \"$_SQ_ARG\" in\n" +
        "    -Dsonar.token=*) _SQ_TOKEN=\"${_SQ_ARG#-Dsonar.token=}\" ;;\n" +
        "    -Dsonar.host.url=*) _SQ_HOST=\"${_SQ_ARG#-Dsonar.host.url=}\" ;;\n" +
        "  esac\n" +
        "done\n\n" +
        # The MSBuild scanner rejects any sonar-project.properties it finds under
        # sonar.projectBaseDir. Hide the file for the duration of the MSBuild blocks
        # and restore it before the final CLI scanner call.
        "_SQ_PROPS=\"" + sq_properties_file.short_path + "\"\n" +
        "if [ -f \"$_SQ_PROPS\" ]; then mv \"$_SQ_PROPS\" \"${_SQ_PROPS}.bak\"; fi\n\n"
    )
    header_file = ctx.actions.declare_file(ctx.label.name + "_sq_msbuild_hdr.sh")
    ctx.actions.write(output = header_file, content = header_content)

    # Single begin/build/end block — all C# modules in one scanner session.
    # Using one block per module would create multiple begin/end pairs, causing
    # each end to submit a separate analysis report that overwrites the previous.
    first_mi = msbuild_infos[0]
    all_build_commands = "\n".join([
        "\"$_DOTNET_WIN\" build \"" + f.short_path + "\""
        for mi in msbuild_infos
        for f in mi.csproj_files.to_list()
    ]) + "\n"

    block_file = ctx.actions.declare_file(ctx.label.name + "_sq_msbuild_block.sh")
    ctx.actions.expand_template(
        template = template_file,
        output = block_file,
        substitutions = {
            "{dotnet}": first_mi.dotnet.short_path,
            "{sonar_scanner_msbuild}": first_mi.sonar_scanner_msbuild.short_path,
            "{project_key}": ctx.attr.project_key,
            "{project_name}": ctx.attr.project_name,
            "{build_commands}": all_build_commands,
        },
        is_executable = False,
    )

    # Footer: restore the properties file only.
    # The MSBuild scanner end above is the sole analysis submission;
    # do NOT run the CLI sonar_scanner when MSBuild has already submitted.
    footer_content = (
        "\n# Restore sonar-project.properties\n" +
        "if [ -f \"${_SQ_PROPS}.bak\" ]; then mv \"${_SQ_PROPS}.bak\" \"$_SQ_PROPS\"; fi\n"
    )
    footer_file = ctx.actions.declare_file(ctx.label.name + "_sq_msbuild_ftr.sh")
    ctx.actions.write(output = footer_file, content = footer_content)

    # Concatenate all parts into the final executable script.
    all_parts = [header_file, block_file, footer_file]
    ctx.actions.run_shell(
        inputs = all_parts,
        outputs = [script_file],
        command = "cat %s > %s && chmod +x %s" % (
            " ".join([f.path for f in all_parts]),
            script_file.path,
            script_file.path,
        ),
    )
