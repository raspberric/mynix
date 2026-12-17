{...}: {
  services.pipewire.extraConfig.pipewire-pulse."99-discord-microphone-volume" = {
    "pulse.rules" = [
      {
        matches = [
          {"application.process.binary" = ".Discord-wrapped";}
          {"application.process.binary" = "Discord";}
          {"application.process.binary" = "discord";}
        ];
        # Keep Discord from changing microphone gain, including on device hotplug.
        actions.quirks = ["block-source-volume"];
      }
    ];
  };
}
