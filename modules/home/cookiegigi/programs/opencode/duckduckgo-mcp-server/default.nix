{pkgs}:
pkgs.buildNpmPackage rec {
  pname = "duckduckgo-mcp-server";
  version = "0.1.2";

  # The published npm artifact: ships prebuilt build/index.js (no tsc needed).
  src = pkgs.fetchurl {
    url = "https://registry.npmjs.org/${pname}/-/${pname}-${version}.tgz";
    hash = "sha256-/mm7Q8/4ILdTgqORzIt+6bA4KnQsSjbg13YwMRSevGk=";
  };

  # Tarballs carry no lockfile, so a generated one is vendored beside this
  # derivation (see docs/opencode.md for the bump procedure).
  postPatch = ''
    cp ${./package-lock.json} package-lock.json
  '';

  # build/ ships prebuilt in the tarball; the npm "build" script is the tsc
  # pipeline for unpublished TypeScript sources.
  dontNpmBuild = true;

  # The tarball's "prepare" script (pnpm run build) would fire during the
  # install hook's `npm pack` and fail (no pnpm in the sandbox), corrupting
  # its JSON output.
  npmPackFlags = ["--ignore-scripts"];

  npmDepsHash = "sha256-NoiAjn/ohmq381d0wwSHsLscTmAThQDLV+jOiMOyy+Q=";
}
