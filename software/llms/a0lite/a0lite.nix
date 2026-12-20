{pkgs, ...}:
pkgs.python314Packages.buildPythonApplication (finalAttrs: {
  pname = "a0lite";
  version = "0.16.0";
  pyproject = true;

  src = pkgs.fetchPypi {
    inherit (finalAttrs) pname version;
    hash = "sha256-9z6tI7m5dq4IMtmPcIXHcL1PEQ9TVWRSgkbtqJT5qnI=";
  };

  build-system = [pkgs.python314Packages.hatchling];

  # The terminal tool launches bash by name.
  makeWrapperArgs = ["--prefix PATH : ${pkgs.lib.makeBinPath [pkgs.bash]}"];

  pythonImportsCheck = ["a0lite.__main__"];

  meta = {
    description = "Agent Zero Lite terminal AI agent";
    homepage = "https://github.com/agent0ai/a0lite";
    license = pkgs.lib.licenses.mit;
    mainProgram = "a0lite";
    platforms = pkgs.lib.platforms.linux;
  };
})
