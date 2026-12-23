{pkgs, ...}:
pkgs.python314Packages.buildPythonApplication (finalAttrs: {
  pname = "a0lite";
  version = "0.19.0";
  pyproject = true;

  src = pkgs.fetchPypi {
    inherit (finalAttrs) pname version;
    hash = "sha256-or9fduJflpy7v1i4l/l4ORAijyQ5MZDF9r1h+BonJMA=";
  };

  build-system = [pkgs.python314Packages.hatchling];

  postPatch = ''
    # sys.argv[0] is a Nix shell wrapper, which Python cannot run on restart.
    substituteInPlace a0lite/extensions/commands.py \
      --replace-fail '[sys.executable, sys.argv[0], *argv]' \
      '[sys.executable, str(paths.ROOT / "__main__.py"), *argv]'
  '';

  # The terminal tool launches bash by name.
  makeWrapperArgs = ["--prefix PATH : ${pkgs.lib.makeBinPath [pkgs.bash]}"];

  postInstall = ''
    cp -r --no-preserve=mode \
      ${../opencode/skills/matt-pocock/skills}/{engineering,productivity,misc,in-progress}/*/ \
      "$out/${pkgs.python314.sitePackages}/a0lite/skills/"

    if [ -s ${./system-prompt.md} ]; then
      printf '\n\n' >> "$out/${pkgs.python314.sitePackages}/a0lite/prompts/system.md"
      cat ${./system-prompt.md} >> "$out/${pkgs.python314.sitePackages}/a0lite/prompts/system.md"
    fi
  '';

  checkPhase = ''
    runHook preCheck
    export HOME="$(mktemp -d)"
    export A0LITE_HOME="$HOME/.a0lite"
    for command in a0 a0lite; do
      "$out/bin/$command" reload help
    done
    runHook postCheck
  '';

  pythonImportsCheck = ["a0lite.__main__"];

  meta = {
    description = "Agent Zero Lite terminal AI agent";
    homepage = "https://github.com/agent0ai/a0lite";
    license = pkgs.lib.licenses.mit;
    mainProgram = "a0lite";
    platforms = pkgs.lib.platforms.linux;
  };
})
