// Runs once for each new user: tall panel, big desktop icons.
var ps = panels();
for (var i = 0; i < ps.length; ++i) { ps[i].height = 84; }
var ds = desktops();
for (var j = 0; j < ds.length; ++j) {
  ds[j].currentConfigGroup = ["General"];
  ds[j].writeConfig("iconSize", 6);
  ds[j].wallpaperPlugin = "org.kde.image";
  ds[j].currentConfigGroup = ["Wallpaper", "org.kde.image", "General"];
  ds[j].writeConfig("Image", "file:///usr/share/backgrounds/switch/1-neon-rain.jpg");
}
