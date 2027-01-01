// Liberalis: a newly added application launcher gets the Liberalis mark
// (unless the user already chose a custom icon).
var icon = applet.readConfig("icon", "");
if (icon === "" || icon === "start-here" || icon === "start-here-kde" ||
    icon === "start-here-kde-symbolic" || icon === "start-here-kde-plasma" ||
    icon === "start-here-kde-fedora") {
    applet.currentConfigGroup = ["General"];
    applet.writeConfig("icon", "liberalis-logo");
}
