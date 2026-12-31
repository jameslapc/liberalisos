// Liberalis default layout: KDE's default panel, Liberalis wallpaper,
// Liberalis mark on the application launcher.
loadTemplate("org.kde.plasma.desktop.defaultPanel")

var desktopsArray = desktopsForActivity(currentActivity());
for (var j = 0; j < desktopsArray.length; j++) {
    desktopsArray[j].wallpaperPlugin = 'org.kde.image';
    desktopsArray[j].currentConfigGroup = ["Wallpaper", "org.kde.image", "General"];
    desktopsArray[j].writeConfig("Image", "file:///usr/share/wallpapers/Liberalis/");
}

var allPanels = panels();
for (var p = 0; p < allPanels.length; p++) {
    var launchers = allPanels[p].widgets("org.kde.plasma.kickoff");
    for (var k = 0; k < launchers.length; k++) {
        launchers[k].currentConfigGroup = ["General"];
        launchers[k].writeConfig("icon", "liberalis-logo");
    }
}
