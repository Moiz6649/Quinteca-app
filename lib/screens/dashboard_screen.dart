import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:http/http.dart' as http;
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

import '../brand.dart';
import '../models/home_server.dart';
import '../services/connection.dart';
import '../services/css_color.dart';
import '../services/display.dart';
import '../services/ha_auth.dart';
import '../services/permissions.dart';
import '../services/phone_link.dart';
import '../services/storage.dart';
import '../services/alert_service.dart';
import '../services/back_key.dart';
import '../widgets/floating_menu_button.dart';
import '../widgets/brand_background.dart';
import '../widgets/brand_mark.dart';
import '../app_routes.dart';
import 'homes_screen.dart';
import 'login_screen.dart';
import 'settings_screen.dart';

/// The dashboard's address for the answer of its version API: it moved from
/// /quint to /intellect in version 1.138.
String panelPathForVersion(String body) {
  try {
    final running = (jsonDecode(body) as Map)['running'].toString();
    final n = running.split('.').map(int.parse).toList();
    final moved = n[0] > 1 || (n[0] == 1 && n[1] >= 138);
    return moved ? Brand.panelPath : Brand.oldPanelPath;
  } catch (_) {
    return Brand.panelPath;
  }
}

/// Finds the Intellect panel inside Home Assistant's page and says how far it is.
const String _panelStateJs = '''
(function () {
  function find(n, d) {
    if (!n || d > 14) return null;
    if (n.tagName === 'QUINT-PANEL') return n;
    var kids = Array.prototype.slice.call(n.children || []);
    if (n.shadowRoot) kids = kids.concat(Array.prototype.slice.call(n.shadowRoot.children));
    for (var i = 0; i < kids.length; i++) {
      var x = find(kids[i], d + 1);
      if (x) return x;
    }
    return null;
  }
  var p = find(document.querySelector('home-assistant'), 0);
  if (!p) return 'none';
  return p.shadowRoot && p.shadowRoot.childElementCount > 1 ? 'ready' : 'mounting';
})();
''';

/// The panel's background colour, so the status and navigation bars match.
const String _readColorsJs = '''
(function () {
  function find(n, d) {
    if (!n || d > 14) return null;
    if (n.tagName === 'QUINT-PANEL') return n;
    var kids = Array.prototype.slice.call(n.children || []);
    if (n.shadowRoot) kids = kids.concat(Array.prototype.slice.call(n.shadowRoot.children));
    for (var i = 0; i < kids.length; i++) {
      var x = find(kids[i], d + 1);
      if (x) return x;
    }
    return null;
  }
  function bg(el) {
    for (var i = 0; el && i < 6; i++) {
      var c = getComputedStyle(el).backgroundColor;
      if (c && c !== 'rgba(0, 0, 0, 0)' && c !== 'transparent') return c;
      el = el.firstElementChild;
    }
    return '';
  }
  var c = '';
  var p = find(document.querySelector('home-assistant'), 0);
  if (p) {
    c = bg(p);
    var kids = p.shadowRoot ? p.shadowRoot.children : [];
    for (var i = 0; i < kids.length && !c; i++) {
      if (kids[i].tagName !== 'STYLE') c = bg(kids[i]);
    }
  }
  // The strip above the page (camera cutout in full screen) takes the
  // colour of what the panel shows at its top edge: its header.
  var t = '';
  try {
    var x = Math.round(window.innerWidth / 2), el = document.elementFromPoint(x, 1);
    while (el && el.shadowRoot) {
      var inner = el.shadowRoot.elementFromPoint(x, 1);
      if (!inner || inner === el) break;
      el = inner;
    }
    for (var j = 0; el && j < 40 && !t; j++) {
      var cc = getComputedStyle(el).backgroundColor;
      if (cc && cc !== 'rgba(0, 0, 0, 0)' && cc !== 'transparent') t = cc;
      el = el.parentElement || (el.getRootNode && el.getRootNode().host) || null;
    }
  } catch (e) {}
  // No fallback to Home Assistant's own (light) page colour: until the
  // panel has drawn its background the app keeps its own colour.
  return JSON.stringify({ top: (c && t) || c || '', bottom: c || '' });
})();
''';

/// Keeps Home Assistant's own interface out of sight: hides the sidebar,
/// blocks its menu button and always brings the page back to the panel.
String _appShellJs(String panelPath) => '''
(function () {
  if (window.__quintecaApp) return;
  window.__quintecaApp = true;
  var PATH = '$panelPath';
  // The dashboard moved from /quint to /intellect; the old address forwards to
  // the new one. Both are the panel: never send the page from one to the other.
  function at(p) { return location.pathname === p || location.pathname.indexOf(p + '/') === 0; }
  function inPanel() { return at(PATH) || at('/intellect') || at('/quint'); }
  function isAuth() { return location.pathname.indexOf('/auth') === 0; }
  function go() {
    history.replaceState(null, '', PATH);
    window.dispatchEvent(new CustomEvent('location-changed'));
  }
  function check() { if (!inPanel() && !isAuth()) go(); }
  function hide() {
    try {
      var ha = document.querySelector('home-assistant');
      var main = ha && ha.shadowRoot && ha.shadowRoot.querySelector('home-assistant-main');
      if (!main) return;
      if (!main.__quintecaDock) {
        main.__quintecaDock = true;
        main.dispatchEvent(new CustomEvent('hass-dock-sidebar', { detail: { dock: 'always_hidden' } }));
      }
      var root = main.shadowRoot;
      if (root && !root.getElementById('quinteca-app-style')) {
        var st = document.createElement('style');
        st.id = 'quinteca-app-style';
        st.textContent = 'ha-sidebar{display:none!important}';
        root.appendChild(st);
      }
    } catch (e) {}
  }
  window.addEventListener('hass-toggle-menu', function (e) { e.stopPropagation(); }, true);
  window.addEventListener('location-changed', function () { setTimeout(check, 0); });
  window.addEventListener('popstate', function () { setTimeout(check, 0); });
  hide();
  check();
  setInterval(function () { hide(); check(); }, 800);
})();
''';

/// Fits the panel to the app on a phone:
///
/// * The app already keeps the page clear of the status and navigation
///   bars, but the web view still reports those bars as "safe area", so
///   Home Assistant (with its light page colour) and the panel added the
///   same space a second time: a white band on top and extra space below.
/// * Camera view on a phone: one-line title, buttons that can be scrolled
///   to (a centred row that is wider than the screen cuts off its start).
/// * Android only: camera sound goes through the page's audio engine;
///   Android's web view plays live (WebRTC) sound of a video as silence.
String _phoneFitJs({required bool android}) => '''
(function () {
  if (window.__quintecaFit) return;
  window.__quintecaFit = true;
  var ANDROID = $android;
  function addDocStyle() {
    if (document.getElementById('quinteca-fit')) return;
    var st = document.createElement('style');
    st.id = 'quinteca-fit';
    st.textContent = 'html{--safe-area-inset-top:0px!important;--safe-area-inset-bottom:0px!important;' +
      '--safe-area-inset-left:0px!important;--safe-area-inset-right:0px!important;background:transparent!important}';
    (document.head || document.documentElement).appendChild(st);
  }
  var PANEL_CSS =
    '.camv .vf{justify-content:safe center}' +
    ':host([data-dev="phone"]) .camv .vh{gap:10px;padding:12px 14px}' +
    ':host([data-dev="phone"]) .camv .vt{flex:1 1 auto;min-width:0;font-size:19px;line-height:1.25;' +
      'white-space:nowrap;overflow:hidden;text-overflow:ellipsis}' +
    ':host([data-dev="phone"]) .camv .vh .grow{display:none}' +
    ':host([data-dev="phone"]) .camv .vb{padding:0 12px}' +
    ':host([data-dev="phone"]) .camv .vic{flex-wrap:wrap;justify-content:center;row-gap:10px;padding:0 12px 6px}' +
    ':host([data-dev="phone"]) .camv .vic .dst{flex-basis:100%;justify-content:center;text-align:center}';
  var ENV = /env\\(\\s*safe-area-inset-(top|bottom|left|right)\\s*(,[^)]*)?\\)/g;
  function find(n, d) {
    if (!n || d > 14) return null;
    if (n.tagName === 'QUINT-PANEL') return n;
    var kids = Array.prototype.slice.call(n.children || []);
    if (n.shadowRoot) kids = kids.concat(Array.prototype.slice.call(n.shadowRoot.children));
    for (var i = 0; i < kids.length; i++) { var x = find(kids[i], d + 1); if (x) return x; }
    return null;
  }
  function fitPanel() {
    var p = find(document.querySelector('home-assistant'), 0);
    var root = p && p.shadowRoot;
    if (!root) return;
    var styles = root.querySelectorAll('style');
    for (var i = 0; i < styles.length; i++) {
      var s = styles[i];
      if (s.__quintecaFit || s.id === 'quinteca-panel-fit') continue;
      s.__quintecaFit = true;
      if (s.textContent.indexOf('safe-area-inset') >= 0) s.textContent = s.textContent.replace(ENV, '0px');
    }
    if (!root.getElementById('quinteca-panel-fit')) {
      var st = document.createElement('style');
      st.id = 'quinteca-panel-fit';
      st.textContent = PANEL_CSS;
      root.appendChild(st);
    }
  }
  // Camera sound like in Edge: through the page's audio engine ("page
  // audio" in the panel). Android's web view plays live (WebRTC) sound from
  // the video itself as silence, but the page audio engine plays it fine.
  // A choice made in the panel (This device, sound method) is kept.
  function fixSound() {
    if (!ANDROID) return;
    try {
      if (!localStorage.getItem('quint_sndm')) localStorage.setItem('quint_sndm', 'route');
    } catch (e) {}
  }
  // When the live (WebRTC) camera once fails - slow start, app in the
  // background, network hiccup - the panel keeps showing a still picture
  // stream for the rest of the session: no sound and no speaker button.
  // Try the live connection again (a few times, then every 30 s).
  var tries = {}, lastTry = 0;
  function panel() { return find(document.querySelector('home-assistant'), 0); }
  function liveRetry(force) {
    if (document.hidden) return;
    var p = panel();
    if (!p) return;
    var id = p._cam;
    if (!id) { tries = {}; return; }
    if (!p._camFb && !(p._cvBad && p._cvBad.has(id))) return;
    var ic = null;
    try { ic = (p._ics ? p._ics() : []).find(function (x) { return x && x.camera === id; }); } catch (e) {}
    var always = !!(ic && ic.view === 'webrtc');
    var n = tries[id] || 0, now = Date.now();
    // Other cameras may not support live video at all: try those only twice.
    if (!always && n >= 2) return;
    var wait = force ? 0 : (n < 3 ? 4000 : 30000);
    if (now - lastTry < wait) return;
    try {
      var bad = !!(p._cvBad && p._cvBad.has(id));
      if (bad) p._cvBad.delete(id);
      // Does the panel play this camera with its own live player?
      if (typeof p._cvOn === 'function' ? !p._cvOn(ic, id) : !always) {
        if (bad) p._cvBad.add(id);
        return;
      }
      lastTry = now;
      tries[id] = n + 1;
      p._camFb = false;
      p._cvKey = null;
      p._last = null;
      p._draw(true);
    } catch (e) {}
  }
  // After a reconnect the panel can still say "Tap the speaker button" with a
  // muted icon while the sound is already playing: show the real state.
  function soundState() {
    var p = panel();
    if (!p || !p._cam || !p._camBlk || typeof p._camVideo !== 'function') return;
    var v = p._camVideo();
    if (v && !v.paused && (typeof p._vOn === 'function' ? p._vOn(v) : !v.muted)) {
      p._camBlk = false;
      p._last = null;
      try { p._draw(true); } catch (e) {}
    }
  }
  setInterval(function () { liveRetry(false); soundState(); }, 2000);
  document.addEventListener('visibilitychange', function () {
    if (!document.hidden) { tries = {}; setTimeout(function () { liveRetry(true); }, 1500); }
  });
  addDocStyle();
  fixSound();
  document.addEventListener('DOMContentLoaded', function () { addDocStyle(); fitPanel(); });
  setInterval(function () { addDocStyle(); fitPanel(); }, 700);
})();
''';

/// Tells the app the user signed out (in the panel or anywhere else) and
/// hides the page at once, so Home Assistant's own pages are never drawn.
const String _signOutHookJs = '''
(function () {
  if (window.__quintecaSignOutHook) return;
  window.__quintecaSignOutHook = true;
  function signedOut() {
    try { document.documentElement.style.visibility = 'hidden'; } catch (e) {}
    function tell() { window.flutter_inappwebview.callHandler('quintecaSignedOut'); }
    if (window.flutter_inappwebview && window.flutter_inappwebview.callHandler) tell();
    else window.addEventListener('flutterInAppWebViewPlatformReady', tell);
  }
  window.__quintecaSignedOut = signedOut;
  if (location.pathname.indexOf('/auth/') === 0) { signedOut(); return; }
  try {
    var rm = Storage.prototype.removeItem;
    Storage.prototype.removeItem = function (k) {
      if (this === window.localStorage && k === 'hassTokens') signedOut();
      return rm.apply(this, arguments);
    };
    var clr = Storage.prototype.clear;
    Storage.prototype.clear = function () {
      if (this === window.localStorage) signedOut();
      return clr.apply(this, arguments);
    };
  } catch (e) {}
})();
''';

/// Signs the page in before Home Assistant's frontend starts.
String _tokensJs(String json) => '''
(function () {
  if (location.pathname.indexOf('/auth/') === 0) return;
  try {
    var t = $json;
    var old = null;
    try { old = JSON.parse(localStorage.getItem('hassTokens') || 'null'); } catch (e) {}
    if (!old || old.refresh_token !== t.refresh_token || old.hassUrl !== t.hassUrl) {
      localStorage.setItem('hassTokens', JSON.stringify(t));
    }
    localStorage.setItem('dockedSidebar', '"always_hidden"');
  } catch (e) {}
})();
''';

/// The customer's Intellect dashboard, already signed in, inside the Quinteca app.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, required this.server});

  final HomeServer server;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with WidgetsBindingObserver {
  InAppWebViewController? _web;
  PullToRefreshController? _pullToRefresh;
  late final PhoneLink _link;

  String? _base; // the address currently in use (local or main)
  HaTokens? _tokens;
  bool _ready = false; // the panel has drawn
  bool _waiting = false;
  bool _checkingNetwork = false;
  bool _leaving = false;
  bool _handlingLeave = false;
  String? _error;
  Color? _topColor;
  Color? _bottomColor;

  HomeServer get server => widget.server;
  bool get _usingLocal => server.hasLocalUrl && _base == server.localUrl;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    BackKey.dashboard = () => _handleBack(false);
    BackKey.dashboardContext = context;
    appStorage.setLastServerId(server.id);
    _link =
        PhoneLink(server: server, baseUrl: () => _base, onOpenPath: _openPath);
    _pullToRefresh = PullToRefreshController(
      settings: PullToRefreshSettings(
        color: Brand.accent,
        enabled: appStorage.pullToRefresh,
      ),
      onRefresh: () async {
        final web = _web;
        if (web == null) {
          return;
        }
        if (Platform.isAndroid) {
          await web.reload();
        } else {
          final url = await web.getUrl();
          if (url != null) {
            await web.loadUrl(urlRequest: URLRequest(url: url));
          }
        }
      },
    );
    _boot();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pullToRefresh?.dispose();
    _bootRetry?.cancel();
    _colorTimer?.cancel();
    if (BackKey.dashboardContext == context) {
      BackKey.dashboard = null;
      BackKey.dashboardContext = null;
    }
    _link.stop();
    super.dispose();
  }

  // ------------------------------------------------------------- startup

  /// Picks the address, makes sure we are signed in and that the Quint
  /// panel exists, then shows the web view.
  Future<void> _boot() async {
    setState(() => _error = null);
    final base = await Connection.pickBaseUrl(server);
    try {
      final tokens = await HaAuth.freshTokens(server, base);
      final problem = await _checkPanel(base, tokens.accessToken);
      if (!mounted) {
        return;
      }
      if (problem != null) {
        setState(() => _error = problem);
        return;
      }
      setState(() {
        _base = base;
        _tokens = tokens;
      });
      _link.start();
    } on AuthException catch (e) {
      if (e.signInAgain) {
        _toLogin(_tokens == null ? null : 'Please sign in again.');
      } else if (mounted) {
        setState(() => _error = e.message);
        _scheduleBootRetry();
      }
    } catch (e) {
      // Never leave the loading screen up for ever (no network at start).
      debugPrint('Dashboard start failed: $e');
      if (mounted) {
        setState(() => _error =
            'Could not reach ${server.name}. Check the internet connection.');
        _scheduleBootRetry();
      }
    }
  }

  Timer? _bootRetry;

  /// Tries again by itself while the error is shown (the network may be
  /// coming back), so the user does not have to tap "Try again".
  void _scheduleBootRetry() {
    _bootRetry?.cancel();
    _bootRetry = Timer(const Duration(seconds: 8), () {
      if (mounted && _error != null && _web == null) {
        _boot();
      }
    });
  }

  /// Address of the dashboard on this controller: /intellect since version
  /// 1.138, /quint before that.
  late String _panelPath = appStorage.panelPath(server.id) ?? Brand.panelPath;

  /// Finds the dashboard on the controller and its address. Returns null when
  /// it is installed, otherwise what is wrong.
  Future<String?> _checkPanel(String base, String token) async {
    final c = HaAuth.client(server);
    Future<http.Response> get(String path) => c.get(
          Uri.parse('$base$path'),
          headers: {'Authorization': 'Bearer $token'},
        ).timeout(const Duration(seconds: 10));
    try {
      final found = await Future.wait([
        get('/api/intellect/version'),
        get('/api/quint/version'),
      ]);
      if (found.any((r) => r.statusCode == 401)) {
        await HaAuth.clear(server);
        throw const AuthException('Please sign in again.', signInAgain: true);
      }
      String? path;
      if (found[0].statusCode == 200) {
        path = Brand.panelPath;
      } else if (found[1].statusCode == 200) {
        path = panelPathForVersion(found[1].body);
      } else if (found.every((r) => r.statusCode == 404)) {
        // Very old versions have no version address.
        final old = await get('/api/quint/config');
        if (old.statusCode == 404) {
          return 'The Intellect Dashboard is not installed on this controller '
              'yet. Install it (HACS) and add the "Intellect" integration, '
              'then try again.';
        }
        if (old.statusCode == 200) {
          path = Brand.oldPanelPath;
        }
      }
      if (path != null) {
        _panelPath = path;
        await appStorage.setPanelPath(server.id, path);
      }
      return null;
    } on AuthException {
      rethrow;
    } catch (_) {
      // Network hiccup: let the web view try and show its own error.
      return null;
    } finally {
      c.close();
    }
  }

  void _toLogin(String? message) {
    if (_leaving || !mounted) {
      return;
    }
    _leaving = true;
    _link.stop();
    Navigator.of(context).pushAndRemoveUntil(
      fadeRoute(LoginScreen(server: server, message: message)),
      (route) => false,
    );
  }

  /// Paths of the controller the web view may open: the panel and the files
  /// and API calls it uses. Everything else is a Home Assistant page.
  static const _allowedPrefixes = [
    '/api/',
    '/local/',
    '/media/',
    '/static/',
    '/frontend_',
    '/hacsfiles/',
    '/quint_static',
    '/intellect_static',
  ];

  /// The dashboard, at its new or its old address.
  static bool _isPanelPath(String path) => const [
        Brand.panelPath,
        Brand.oldPanelPath
      ].any((p) => path == p || path.startsWith('$p/'));

  bool _isAllowedPath(String path) =>
      _isPanelPath(path) || _allowedPrefixes.any(path.startsWith);

  /// The page is leaving the panel for a Home Assistant page. If the sign-in
  /// was removed (the panel's "Sign out"), go to our sign-in screen;
  /// otherwise simply go back to the panel.
  Future<void> _leftPanel(InAppWebViewController web, WebUri uri) async {
    if (_handlingLeave) {
      return;
    }
    _handlingLeave = true;
    try {
      await _leftPanelNow(web, uri);
    } finally {
      _handlingLeave = false;
    }
  }

  Future<void> _leftPanelNow(InAppWebViewController web, WebUri uri) async {
    if (uri.path.startsWith('/auth/')) {
      await _signedOut();
      return;
    }
    String? tokens;
    try {
      tokens = (await web.evaluateJavascript(
        source: "localStorage.getItem('hassTokens')",
      ))
          ?.toString();
    } catch (_) {}
    if (tokens == null || tokens.isEmpty || tokens == 'null') {
      await _signedOut();
      return;
    }
    final base = _base;
    if (base != null && mounted) {
      setState(() => _ready = false);
      await web.loadUrl(
          urlRequest: URLRequest(url: WebUri('$base$_panelPath')));
    }
  }

  /// Signed out from inside the panel: forget the sign-in, clear the page's
  /// storage and show the Quinteca sign-in screen.
  Future<void> _signedOut() async {
    if (_leaving) {
      return;
    }
    if (mounted) {
      setState(() => _ready = false);
    }
    await HaAuth.clear(server);
    await AlertService.stop();
    try {
      await WebStorageManager.instance().deleteAllData();
      await CookieManager.instance().deleteAllCookies();
    } catch (_) {}
    _toLogin('You have signed out.');
  }

  List<UserScript> _scripts(HaTokens tokens, String base) => [
        UserScript(
          groupName: 'tokens',
          source: _tokensJs(tokens.toFrontendJson(base)),
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
        ),
        UserScript(
          groupName: 'signout',
          source: _signOutHookJs,
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
        ),
        UserScript(
          groupName: 'shell',
          source: _appShellJs(_panelPath),
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_END,
        ),
        UserScript(
          groupName: 'fit',
          source: _phoneFitJs(android: Platform.isAndroid),
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
        ),
      ];

  // ------------------------------------------------------------ addresses

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.resumed) {
      _onResumed();
    }
  }

  /// Coming back to the app: retry after an error, or switch between the
  /// local and the remote address if the phone changed network.
  Future<void> _onResumed() async {
    _link.sendUpdate();
    if (_error != null) {
      await _retry();
      return;
    }
    if (!server.hasLocalUrl || _checkingNetwork || _web == null) {
      return;
    }
    _checkingNetwork = true;
    try {
      final best = await Connection.pickBaseUrl(server);
      if (mounted && best != _base) {
        await _loadBase(best, keepPath: true);
      }
    } finally {
      _checkingNetwork = false;
    }
  }

  Future<void> _loadBase(String base, {bool keepPath = false}) async {
    final web = _web;
    String? target;
    if (keepPath && web != null) {
      final current = await web.getUrl();
      final path = current?.path ?? '';
      if (current != null && _isPanelPath(path)) {
        target = '$base$path${current.hasQuery ? '?${current.query}' : ''}';
      }
    }
    HaTokens tokens;
    try {
      tokens = await HaAuth.freshTokens(server, base);
      // The dashboard may have been updated (and moved) in the meantime.
      await _checkPanel(base, tokens.accessToken);
    } on AuthException catch (e) {
      if (e.signInAgain) {
        _toLogin('Please sign in again.');
      } else if (mounted) {
        setState(() => _error = e.message);
      }
      return;
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _base = base;
      _tokens = tokens;
      _error = null;
    });
    if (web != null) {
      await web.removeUserScriptsByGroupName(groupName: 'tokens');
      await web.addUserScript(userScript: _scripts(tokens, base).first);
      await web.loadUrl(
          urlRequest: URLRequest(url: WebUri(target ?? '$base$_panelPath')));
    }
  }

  Future<void> _retry() async {
    if (_web == null || _base == null) {
      await _boot();
      return;
    }
    setState(() => _error = null);
    await _loadBase(await Connection.pickBaseUrl(server));
  }

  // ------------------------------------------------------------- helpers

  Future<void> _openExternal(Uri uri) async {
    try {
      await launchUrl(Uri.parse(uri.toString()),
          mode: LaunchMode.externalApplication);
    } catch (_) {
      // No app can open this link - ignore.
    }
  }

  /// Opens the path from a tapped notification (e.g. /intellect).
  void _openPath(String path) {
    final base = _base;
    final web = _web;
    if (base == null || web == null) {
      return;
    }
    final uri = Uri.tryParse(path);
    if (uri != null && uri.hasScheme) {
      if (server.hosts.contains(uri.host)) {
        web.loadUrl(urlRequest: URLRequest(url: WebUri(path)));
      } else {
        _openExternal(uri);
      }
      return;
    }
    var clean = path.startsWith('/') ? path : '/$path';
    if (clean == Brand.oldPanelPath || clean == Brand.panelPath) {
      clean = _panelPath;
    }
    web.loadUrl(urlRequest: URLRequest(url: WebUri('$base$clean')));
  }

  /// Keeps the Quinteca cover up until the panel has really drawn.
  Future<void> _waitForPanel() async {
    final web = _web;
    if (web == null || _ready || _waiting) {
      return;
    }
    _waiting = true;
    final started = DateTime.now();
    try {
      while (mounted &&
          DateTime.now().difference(started) < const Duration(seconds: 12)) {
        try {
          final state = await web.evaluateJavascript(source: _panelStateJs);
          if (state == 'ready') {
            break;
          }
        } catch (_) {}
        await Future<void>.delayed(const Duration(milliseconds: 220));
      }
      await Future<void>.delayed(const Duration(milliseconds: 180));
      if (!mounted) {
        return;
      }
      await _updateChromeColors();
      setState(() => _ready = true);
      // The panel may paint its background a moment later, and the top
      // strip follows what the panel shows (header, camera view, ...).
      _colorTimer?.cancel();
      _colorTimer = Timer.periodic(const Duration(seconds: 2), (_) {
        if (mounted && _ready && _foreground) {
          _updateChromeColors();
        }
      });
    } finally {
      _waiting = false;
    }
  }

  Timer? _colorTimer;
  bool _foreground = true;

  Future<void> _updateChromeColors() async {
    final web = _web;
    if (web == null) {
      return;
    }
    try {
      dynamic data = await web.evaluateJavascript(source: _readColorsJs);
      if (data is String) {
        data = jsonDecode(data);
      }
      if (data is! Map) {
        return;
      }
      final top = parseCssColor(data['top']?.toString());
      final bottom = parseCssColor(data['bottom']?.toString());
      if (!mounted) {
        return;
      }
      final newTop = top ?? _topColor, newBottom = bottom ?? _bottomColor;
      if (newTop == _topColor && newBottom == _bottomColor) {
        return;
      }
      setState(() {
        _topColor = newTop;
        _bottomColor = newBottom;
      });
    } catch (_) {
      // Page not ready - keep current colours.
    }
  }

  Future<void> _handleBack(bool didPop) async {
    if (didPop) {
      return;
    }
    final web = _web;
    // The panel closes its own windows first (camera, intercom, ...).
    if (web != null && _ready) {
      try {
        final closed = await web.evaluateJavascript(
            source:
                '(function(){try{return window.quintBack ? window.quintBack() === true : false}catch(e){return false}})()');
        if (closed == true || closed == 'true') {
          return;
        }
      } catch (_) {}
    }
    if (web != null && await web.canGoBack()) {
      final url = await web.getUrl();
      // Never step back out of the panel into Home Assistant pages.
      if (url != null && !_isPanelPath(url.path)) {
        await web.goBack();
        return;
      }
    }
    // At the start of the panel: a second Back within 2 seconds closes the app.
    final now = DateTime.now();
    final last = _lastBack;
    if (last == null || now.difference(last) > const Duration(seconds: 2)) {
      _lastBack = now;
      HapticFeedback.selectionClick();
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(
            content: Text('Press Back again to close the app'),
            duration: Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
          ));
      }
      return;
    }
    _lastBack = null;
    await BackKey.exitApp();
  }

  DateTime? _lastBack;

  // ---------------------------------------------------------------- menu

  void _openMenu() {
    HapticFeedback.selectionClick();
    final others = appStorage.servers.where((s) => s.id != server.id).toList();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        void close() => Navigator.of(sheetContext).pop();
        return SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const BrandMark(size: 44),
                  title: Text(
                    server.name,
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 17),
                  ),
                  subtitle: Text(
                    _base ?? server.url,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: server.hasLocalUrl
                      ? _ConnectionChip(local: _usingLocal)
                      : null,
                ),
                const Divider(indent: 16, endIndent: 16),
                for (final other in others)
                  ListTile(
                    leading: const Icon(Icons.swap_horiz_rounded),
                    title: Text('Switch to ${other.name}'),
                    onTap: () {
                      close();
                      openServer(context, other);
                    },
                  ),
                ListTile(
                  leading: const Icon(Icons.home_work_outlined),
                  title: const Text('My homes'),
                  onTap: () {
                    close();
                    _openHomes();
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.settings_outlined),
                  title: const Text('App settings'),
                  onTap: () {
                    close();
                    _openSettings();
                  },
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _openHomes() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const HomesScreen()),
    );
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
          builder: (_) => SettingsScreen(server: server, base: _base)),
    );
    if (!mounted) {
      return;
    }
    await applyDisplaySettings();
    await _pullToRefresh?.setEnabled(appStorage.pullToRefresh);
    if (mounted) {
      setState(() {});
    }
  }

  // --------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final showCover = !_ready;
    final top = showCover ? Brand.primary : (_topColor ?? Brand.primary);
    final bottom = showCover ? const Color(0xFF07182B) : (_bottomColor ?? top);
    final topIsDark =
        ThemeData.estimateBrightnessForColor(top) == Brightness.dark;
    final bottomIsDark =
        ThemeData.estimateBrightnessForColor(bottom) == Brightness.dark;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: topIsDark ? Brightness.light : Brightness.dark,
        statusBarBrightness: topIsDark ? Brightness.dark : Brightness.light,
        systemNavigationBarColor: bottom,
        systemNavigationBarIconBrightness:
            bottomIsDark ? Brightness.light : Brightness.dark,
      ),
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) => _handleBack(didPop),
        child: Scaffold(
          backgroundColor: bottom,
          body: Column(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 400),
                height: MediaQuery.paddingOf(context).top,
                color: top,
              ),
              Expanded(
                child: SafeArea(
                  top: false,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (_base != null && _tokens != null) _buildWebView(),
                      IgnorePointer(
                        ignoring: !showCover,
                        child: AnimatedOpacity(
                          opacity: showCover ? 1 : 0,
                          duration: const Duration(milliseconds: 450),
                          curve: Curves.easeOutCubic,
                          child: _LoadingCover(homeName: server.name),
                        ),
                      ),
                      if (_error == null && _ready)
                        FloatingMenuButton(
                          key: const ValueKey('menu-button'),
                          onPressed: _openMenu,
                        ),
                      if (_error != null)
                        _ErrorView(
                          serverName: server.name,
                          message: _error!,
                          onRetry: _retry,
                          onHomes: _openHomes,
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWebView() {
    final base = _base!;
    return InAppWebView(
      key: const ValueKey('dashboard-webview'),
      initialUrlRequest: URLRequest(url: WebUri('$base$_panelPath')),
      initialUserScripts: UnmodifiableListView(_scripts(_tokens!, base)),
      initialSettings: InAppWebViewSettings(
        javaScriptEnabled: true,
        domStorageEnabled: true,
        databaseEnabled: true,
        useShouldOverrideUrlLoading: true,
        mediaPlaybackRequiresUserGesture: false,
        allowsInlineMediaPlayback: true,
        supportMultipleWindows: true,
        javaScriptCanOpenWindowsAutomatically: true,
        supportZoom: false,
        allowsBackForwardNavigationGestures: false,
        disallowOverScroll: true,
        overScrollMode: OverScrollMode.NEVER,
        transparentBackground: true,
        thirdPartyCookiesEnabled: true,
        mixedContentMode: MixedContentMode.MIXED_CONTENT_COMPATIBILITY_MODE,
        // Keeps the web view mark ("; wv"): the panel then uses its app mode,
        // with its own live player and sound for every camera.
        applicationNameForUserAgent: Brand.userAgentSuffix,
        geolocationEnabled: true,
        useOnDownloadStart: true,
        allowFileAccess: true,
        hardwareAcceleration: true,
        isInspectable: kDebugMode,
      ),
      pullToRefreshController: _pullToRefresh,
      onWebViewCreated: (controller) {
        _web = controller;
        controller.addJavaScriptHandler(
          handlerName: 'quintecaSignedOut',
          callback: (_) {
            _signedOut();
            return null;
          },
        );
      },
      onLoadStart: (controller, url) {
        if (url == null || !server.hosts.contains(url.host)) {
          return;
        }
        if (!_isAllowedPath(url.path)) {
          // Safety net if the navigation was not caught below.
          _leftPanel(controller, url);
          return;
        }
        // A full reload of the panel: show the Quinteca cover again.
        if (_ready && mounted) {
          setState(() => _ready = false);
        }
      },
      onProgressChanged: (controller, progress) {
        if (progress >= 100) {
          _pullToRefresh?.endRefreshing();
        }
      },
      onLoadStop: (controller, url) async {
        _pullToRefresh?.endRefreshing();
        await _waitForPanel();
      },
      onReceivedError: (controller, request, error) {
        if (request.isForMainFrame != true) {
          return;
        }
        if (error.type == WebResourceErrorType.CANCELLED ||
            error.description.toLowerCase().contains('interrupted')) {
          return;
        }
        _pullToRefresh?.endRefreshing();
        if (!mounted) {
          return;
        }
        setState(() {
          _error = error.description.isEmpty
              ? 'The controller could not be reached.'
              : error.description;
        });
      },
      onReceivedHttpError: (controller, request, response) {
        final code = response.statusCode ?? 0;
        if (request.isForMainFrame != true || code < 500 || !mounted) {
          return;
        }
        setState(() {
          _error = 'The controller answered with an error (HTTP $code). '
              'It may be restarting - try again in a minute.';
        });
      },
      shouldOverrideUrlLoading: (controller, action) async {
        final uri = action.request.url;
        if (uri == null) {
          return NavigationActionPolicy.ALLOW;
        }
        final scheme = uri.scheme.toLowerCase();
        if (const {'about', 'data', 'blob', 'javascript'}.contains(scheme)) {
          return NavigationActionPolicy.ALLOW;
        }
        // tel:, mailto:, maps:, intent: ... -> other apps
        if (scheme != 'http' && scheme != 'https') {
          await _openExternal(uri);
          return NavigationActionPolicy.CANCEL;
        }
        final ours = server.hosts.contains(uri.host);
        // Any Home Assistant page (its home, its login...): never show it.
        if (ours &&
            action.isForMainFrame == true &&
            !_isAllowedPath(uri.path)) {
          await _leftPanel(controller, uri);
          return NavigationActionPolicy.CANCEL;
        }
        // Links to other websites open in the phone's browser.
        if (action.isForMainFrame == true && !ours) {
          await _openExternal(uri);
          return NavigationActionPolicy.CANCEL;
        }
        return NavigationActionPolicy.ALLOW;
      },
      onCreateWindow: (controller, createWindowAction) async {
        // target="_blank" links
        final uri = createWindowAction.request.url;
        if (uri != null) {
          await _openExternal(uri);
        }
        return false;
      },
      onPermissionRequest: (controller, request) async {
        // Camera / microphone for cameras, intercoms and voice control.
        // Ask the phone first, then pass on only what the user allowed.
        final allowed = <PermissionResourceType>[];
        for (final resource in request.resources) {
          final needed = <Permission>[
            if (resource == PermissionResourceType.CAMERA ||
                resource == PermissionResourceType.CAMERA_AND_MICROPHONE)
              Permission.camera,
            if (resource == PermissionResourceType.MICROPHONE ||
                resource == PermissionResourceType.CAMERA_AND_MICROPHONE)
              Permission.microphone,
          ];
          var ok = true;
          for (final permission in needed) {
            ok = await ensurePermission(permission) && ok;
          }
          if (ok) {
            allowed.add(resource);
          }
        }
        return PermissionResponse(
          resources: allowed.isEmpty ? request.resources : allowed,
          action: allowed.isEmpty
              ? PermissionResponseAction.DENY
              : PermissionResponseAction.GRANT,
        );
      },
      onGeolocationPermissionsShowPrompt: (controller, origin) async {
        final ok = await ensurePermission(Permission.locationWhenInUse);
        return GeolocationPermissionShowPromptResponse(
          origin: origin,
          allow: ok,
          retain: ok,
        );
      },
      onDownloadStartRequest: (controller, request) async {
        // Exported files: hand them to the phone's browser.
        await _openExternal(request.url);
      },
      onReceivedServerTrustAuthRequest: (controller, challenge) async {
        if (server.allowSelfSigned &&
            server.hosts.contains(challenge.protectionSpace.host)) {
          return ServerTrustAuthResponse(
            action: ServerTrustAuthResponseAction.PROCEED,
          );
        }
        return null; // default system handling
      },
    );
  }
}

class _LoadingCover extends StatefulWidget {
  const _LoadingCover({required this.homeName});

  final String homeName;

  @override
  State<_LoadingCover> createState() => _LoadingCoverState();
}

class _LoadingCoverState extends State<_LoadingCover>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BrandBackground(
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ScaleTransition(
              scale: Tween<double>(begin: 0.94, end: 1.04).animate(
                CurvedAnimation(parent: _pulse, curve: Curves.easeInOut),
              ),
              child: const BrandMarkWhite(size: 96),
            ),
            const SizedBox(height: 22),
            Text(
              Brand.appName.toUpperCase(),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 22,
                letterSpacing: 7,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Connecting to ${widget.homeName}',
              style: const TextStyle(color: Colors.white60, fontSize: 14),
            ),
            const SizedBox(height: 28),
            const SizedBox(
              width: 140,
              child: ClipRRect(
                borderRadius: BorderRadius.all(Radius.circular(4)),
                child: LinearProgressIndicator(
                  minHeight: 3,
                  color: Brand.accent,
                  backgroundColor: Color(0x22FFFFFF),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({
    required this.serverName,
    required this.message,
    required this.onRetry,
    required this.onHomes,
  });

  final String serverName;
  final String message;
  final VoidCallback onRetry;
  final VoidCallback onHomes;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return BrandBackground(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  width: 84,
                  height: 84,
                  alignment: Alignment.center,
                  margin: const EdgeInsets.symmetric(horizontal: 120),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                  child: const Icon(Icons.wifi_off_rounded,
                      size: 40, color: Brand.accent),
                ),
                const SizedBox(height: 20),
                Text(
                  "Can't reach $serverName",
                  textAlign: TextAlign.center,
                  style: text.titleLarge?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: text.bodyMedium?.copyWith(color: Colors.white70),
                ),
                const SizedBox(height: 28),
                BrandButton(label: 'Try again', onPressed: onRetry),
                const SizedBox(height: 8),
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: Colors.white70),
                  onPressed: onHomes,
                  child: const Text('My homes'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ConnectionChip extends StatelessWidget {
  const _ConnectionChip({required this.local});

  final bool local;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(local ? Icons.wifi_rounded : Icons.public_rounded,
              size: 14, color: scheme.onSecondaryContainer),
          const SizedBox(width: 4),
          Text(
            local ? 'Local' : 'Remote',
            style: TextStyle(fontSize: 12, color: scheme.onSecondaryContainer),
          ),
        ],
      ),
    );
  }
}
