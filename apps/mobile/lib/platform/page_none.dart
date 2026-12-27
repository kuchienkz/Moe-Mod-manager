/// Where the web remote's page came from: the PC. Null outside a browser.
({String host, int port})? pageOrigin() => null;

/// The pairing token from the page link (`#pair=<token>`), if any.
String? pairTokenInLink() => null;

/// Forgets the pairing token (after pairing, or to type a code).
void clearPairToken() {}

/// A name for this browser, like "iPhone · Safari". Null outside one.
String? browserName() => null;

/// Running as an installed app (home screen), not in a browser tab.
bool isInstalledApp() => true;

/// The browser offers its own install prompt right now.
bool canPromptInstall() => false;

/// Shows the browser's install prompt. True if the user accepted.
Future<bool> promptInstall() async => false;

/// Which install steps to show.
enum InstallHelp { ios, android, desktop }

InstallHelp installHelp() => InstallHelp.desktop;

/// Removes `#pair=...` from the address bar (after "Disconnect").
void dropKeyFromAddress() {}

/// [url] on a mod source as this page loads it: through the PC in a
/// browser (`/v1/source`, CORS), as is elsewhere. [session] is the
/// link's token; without one the browser tries [url] itself.
String sourceUrlViaPc(Uri url, String? session) => url.toString();

/// The web remote build this page runs (the PC stamps it into
/// `index.html`). Null outside a browser.
String? pageBuild() => null;

/// Loads the page again, with the PC's newest files. Nothing outside a
/// browser.
void reloadPage() {}
