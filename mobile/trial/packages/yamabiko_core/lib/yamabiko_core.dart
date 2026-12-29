// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import 'package:flutter/services.dart';

/// yamabiko's proxy mode, running inside the application: the calls of the Go
/// package `mobile`, one for one.
class YamabikoCore {
  static const MethodChannel _channel = MethodChannel('yamabiko_core');

  /// Starts the proxy the configuration describes (yamabiko's TOML with
  /// `socks-listen` set) and completes when it is listening. Throws a
  /// [PlatformException] whose message says why when it could not start.
  static Future<void> start(String config) =>
      _channel.invokeMethod<void>('start', config);

  /// Stops the proxy and completes when it has ended.
  static Future<void> stop() => _channel.invokeMethod<void>('stop');

  /// Whether a proxy is running.
  static Future<bool> running() async =>
      await _channel.invokeMethod<bool>('running') ?? false;

  /// The address the proxy listens on (SOCKS5 and HTTP CONNECT), or nothing.
  static Future<String> listening() async =>
      await _channel.invokeMethod<String>('listening') ?? '';

  /// Why the proxy last ended by itself, or nothing.
  static Future<String> lastError() async =>
      await _channel.invokeMethod<String>('lastError') ?? '';

  /// What the client has logged since the last call, a line each.
  static Future<String> logs() async =>
      await _channel.invokeMethod<String>('logs') ?? '';

  /// The release, the wire protocol and what does the error correction's
  /// arithmetic on this processor.
  static Future<String> version() async =>
      await _channel.invokeMethod<String>('version') ?? '';

  /// Raises the system VPN and runs the core in its adapter mode on
  /// [config] (yamabiko's TOML with `tun-addr`, `route.split = "client"` and
  /// no `socks-listen`). The service starts the core, takes what it says the
  /// adapter is to have and raises the system tunnel on it. Completes true
  /// once the tunnel is up; false when the permission was refused; throws a
  /// [PlatformException] whose message says why when it could not come up.
  ///
  /// [perAppMode] is "" (everything), "allow" (only [perApp]) or "block"
  /// (everything but [perApp]).
  static Future<bool> startVpn(
    String config, {
    String perAppMode = '',
    List<String> perApp = const [],
  }) async =>
      await _channel.invokeMethod<bool>('startVpn', {
        'config': config,
        'perAppMode': perAppMode,
        'perApp': perApp,
      }) ??
      false;

  /// The launchable apps as JSON: [{"package", "label", "icon"}] (`icon` is a
  /// PNG path in the cache dir, "" when it could not be rendered).
  static Future<String> listApps() async =>
      await _channel.invokeMethod<String>('listApps') ?? '[]';

  /// Lowers the VPN tunnel.
  static Future<bool> stopVpn() async =>
      await _channel.invokeMethod<bool>('stopVpn') ?? false;

  /// Whether the VPN tunnel is currently up.
  static Future<bool> vpnActive() async =>
      await _channel.invokeMethod<bool>('vpnActive') ?? false;

  /// Whether the tunnel was just lowered by the notification's 断开 action;
  /// true only once (the answer is cleared as it is read).
  static Future<bool> takeUserStop() async =>
      await _channel.invokeMethod<bool>('takeUserStop') ?? false;

  /// The rule book's date and size: `"2026-12-17|8796"` (date `|` count).
  static Future<String> chnrouteInfo() async =>
      await _channel.invokeMethod<String>('chnrouteInfo') ?? '';

  /// Fetch a fresh China IPv4 list from Loyalsoldier/geoip's cn.txt and use
  /// it for the split.
  static Future<void> updateChnroute() =>
      _channel.invokeMethod<void>('updateChnroute');

  /// Whether the adapter-mode tunnel is running.
  static Future<bool> tunnelRunning() async =>
      await _channel.invokeMethod<bool>('tunnelRunning') ?? false;

  /// Asks the running tunnel about itself without a port being opened, as
  /// the control plane's HTTP endpoint would: [method] and [target] are the
  /// request's ("GET", "/status"; "POST", "/switch?exit=NAME"), [body] its
  /// body. Returns JSON: {"status": the HTTP status, "body": the answer as
  /// text}.
  static Future<String> tunnelControl(
    String method,
    String target, [
    String body = '',
  ]) async =>
      await _channel.invokeMethod<String>('tunnelControl', {
        'method': method,
        'target': target,
        'body': body,
      }) ??
      '';

  // ---- self-update ----

  /// The device's primary ABI ("arm64-v8a", "armeabi-v7a", "x86_64").
  static Future<String> abi() async =>
      await _channel.invokeMethod<String>('abi') ?? '';

  /// The app's cache directory (absolute path).
  static Future<String> cacheDir() async =>
      await _channel.invokeMethod<String>('cacheDir') ?? '';

  /// The app's private files directory (absolute path): where a list a rule
  /// names has to live, since the core reads it by path.
  static Future<String> filesDir() async =>
      await _channel.invokeMethod<String>('filesDir') ?? '';

  /// Whether the system lets this app install packages (the "install unknown
  /// apps" switch); always true before Android O.
  static Future<bool> canInstall() async =>
      await _channel.invokeMethod<bool>('canInstall') ?? false;

  /// Opens the system screen where this app may be allowed to install apps.
  static Future<void> openInstallSettings() =>
      _channel.invokeMethod<void>('openInstallSettings');

  /// Hands [path] (an APK in this app's own storage) to the system installer.
  static Future<bool> installApk(String path) async =>
      await _channel.invokeMethod<bool>('installApk', path) ?? false;
}
