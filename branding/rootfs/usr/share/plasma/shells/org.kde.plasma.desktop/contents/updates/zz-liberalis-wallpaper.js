// Plasma "update script": runs once per user (tracked in plasmashellrc) and sets
// the Liberalis wallpaper on every desktop. Users can change it afterwards.
var all = desktops();
for (var i = 0; i < all.length; i++) {
    var d = all[i];
    d.wallpaperPlugin = "org.kde.image";
    d.currentConfigGroup = ["Wallpaper", "org.kde.image", "General"];
    d.writeConfig("Image", "file:///usr/share/wallpapers/Liberalis/");
}
