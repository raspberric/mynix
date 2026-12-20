{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  makeWrapper,
  wrapGAppsHook4,
  unzip,
  glib,
  gobject-introspection,
  gtk4,
  libadwaita,
  gst_all_1,
  pipewire,
  python3,
  libevdev,
  json_c,
  curl,
  openssl,
  wayland,
  libusb1,
  systemd,
  bash,
  coreutils,
  gnugrep,
  gnused,
  glibc,
  jq,
  util-linux,
  procps,
  cacert,
}: let
  version = "2.12.4";
  extensionUuid = "breezydesktop@xronlinux.com";
  releaseUrl = "https://github.com/wheaney/breezy-desktop/releases/download/v${version}";
  sdk = fetchurl {
    url = "${releaseUrl}/breezyGNOME-libs-x86_64.tar.gz";
    hash = "sha256-dfxrM9tSo3hp3ZToA+/QEYc1EJqEx9Gu+WBjN1dMR3E=";
  };
  pythonEnv = python3.withPackages (ps: [ps.pygobject3 ps.gst-python ps.pydbus]);
  cliPath = lib.makeBinPath [bash coreutils gnugrep gnused glibc.bin jq curl util-linux systemd];
in
  stdenv.mkDerivation {
    pname = "breezy-desktop";
    inherit version;

    src = fetchurl {
      url = "${releaseUrl}/breezyGNOME-x86_64.tar.gz";
      hash = "sha256-CBprAOAQeIziwJC6SNRaSOh6FiEJ7P/p1bIu+JgVfJU=";
    };
    sourceRoot = "breezy_gnome";

    nativeBuildInputs = [autoPatchelfHook makeWrapper wrapGAppsHook4 unzip glib gobject-introspection];
    buildInputs = [
      libevdev
      json_c
      curl
      openssl
      wayland
      libusb1
      systemd
      stdenv.cc.cc.lib
      gtk4
      libadwaita
      gst_all_1.gstreamer
      gst_all_1.gst-plugins-base
      pipewire
    ];

    dontConfigure = true;
    dontBuild = true;
    dontWrapGApps = true;

    installPhase = ''
      runHook preInstall

      tar -xzf xrDriver-x86_64.tar.gz
      tar -xzf ${sdk}
      tar -xzf breezy_desktop_lib/xrDriver-libs-x86_64.tar.gz
      install -Dm755 xr_driver/bin/xrDriver "$out/bin/xrDriver"
      install -Dm755 xr_driver/bin/xr_driver_cli "$out/bin/xr_driver_cli"

      # Keep the matching VITURE positional-tracking SDK and its OpenCV 4.2 libraries.
      mkdir -p "$out/lib/xr_driver"
      cp -a xr_driver_lib/. "$out/lib/xr_driver/"

      mkdir -p "$out/lib/udev/rules.d"
      cp xr_driver/udev/*.rules "$out/lib/udev/rules.d/"
      substituteInPlace "$out/lib/udev/rules.d/70-uinput-xr.rules" \
        --replace-fail 'SUBSYSTEM=="misc" MODE' 'SUBSYSTEM=="misc", MODE'
      # Keep USB access on change/bind events, including across the GDM login.
      # An add-only rule drops the current uaccess tag and leaves the SDK unable
      # to open the Luma Ultra's control device.
      substituteInPlace "$out/lib/udev/rules.d/70-viture-xr.rules" \
        --replace-fail 'ACTION=="add"' 'ACTION!="remove"'

      extensionDir="$out/share/gnome-shell/extensions/${extensionUuid}"
      mkdir -p "$extensionDir"
      unzip -q ${extensionUuid}.shell-extension.zip -d "$extensionDir"
      glib-compile-schemas "$extensionDir/schemas"

      # Upstream searches ~/.local/bin and /usr/bin instead of PATH.
      substituteInPlace "$extensionDir/extension.js" \
        --replace-fail "const XDG_CLI_PATH = GLib.build_filenamev([BIN_HOME, 'xr_driver_cli']);" \
                       "const XDG_CLI_PATH = '$out/bin/xr_driver_cli';" \
        --replace-fail "['bash', '-c'," "['${bash}/bin/bash', '-c'," \
        --replace-fail 'pkill -f' '${procps}/bin/pkill -f'

      mkdir -p "$out/share" "$out/libexec"
      cp -r breezy_ui/data/. "$out/share/"
      # GLib's Nix hook relocates schemas but does not compile prebuilt releases.
      glib-compile-schemas --strict "$out/share/glib-2.0/schemas"
      install -Dm644 custom_banner.png "$out/share/breezydesktop/custom_banner.png"
      install -Dm755 breezy_ui/bin/breezydesktop "$out/libexec/breezydesktop"
      install -Dm755 breezy_ui/bin/virtualdisplay "$out/libexec/virtualdisplay"
      substituteInPlace "$out/share/applications/com.xronlinux.BreezyDesktop.desktop" \
        --replace-fail 'Exec=breezydesktop' "Exec=$out/bin/breezydesktop"

      runHook postInstall
    '';

    preFixup = ''
      addAutoPatchelfSearchPath "$out/lib/xr_driver"
    '';

    postFixup = ''
      # The VITURE SDK loads positional-tracking libraries with dlopen.
      wrapProgram "$out/bin/xrDriver" \
        --prefix LD_LIBRARY_PATH : "$out/lib/xr_driver"
      wrapProgram "$out/bin/xr_driver_cli" \
        --prefix PATH : "${cliPath}"

      # Nix manages the installation; upstream's verifier expects mutable user files.
      makeWrapper ${pythonEnv}/bin/python3 "$out/bin/breezydesktop" \
        "''${gappsWrapperArgs[@]}" \
        --add-flags "$out/libexec/breezydesktop --skip-verification" \
        --set APPDIR "$out/share" \
        --set BINDIR "$out/bin" \
        --prefix PATH : "${lib.makeBinPath [systemd]}" \
        --set-default SSL_CERT_FILE "${cacert}/etc/ssl/certs/ca-bundle.crt"
      makeWrapper ${pythonEnv}/bin/python3 "$out/bin/virtualdisplay" \
        "''${gappsWrapperArgs[@]}" \
        --add-flags "$out/libexec/virtualdisplay" \
        --set APPDIR "$out/share" \
        --set BINDIR "$out/bin"
    '';

    doInstallCheck = true;
    installCheckPhase = ''
      runHook preInstallCheck
      ${glib.bin}/bin/gsettings --schemadir "$out/share/gsettings-schemas/$name/glib-2.0/schemas" \
        list-keys com.xronlinux.BreezyDesktop > /dev/null
      runHook postInstallCheck
    '';

    passthru = {inherit extensionUuid;};
    meta = {
      description = "Head-tracked virtual monitors for GNOME using XR glasses";
      homepage = "https://github.com/wheaney/breezy-desktop";
      license = [lib.licenses.gpl3Only lib.licenses.unfree];
      platforms = ["x86_64-linux"];
      mainProgram = "breezydesktop";
    };
  }
