import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../app_routes.dart';
import '../brand.dart';
import '../models/home_server.dart';
import '../services/connection.dart';
import '../services/ha_auth.dart';
import '../services/storage.dart';
import '../widgets/brand_background.dart';
import '../widgets/brand_mark.dart';
import 'login_screen.dart';

/// Welcome screen (first run), "Add home" and "Edit home".
class AddServerScreen extends StatefulWidget {
  const AddServerScreen({super.key, this.existing, this.isFirstRun = false});

  final HomeServer? existing;
  final bool isFirstRun;

  @override
  State<AddServerScreen> createState() => _AddServerScreenState();
}

class _AddServerScreenState extends State<AddServerScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _url;
  late final TextEditingController _name;
  late final TextEditingController _localUrl;
  bool _selfSigned = false;
  bool _showAdvanced = false;
  bool _busy = false;

  bool get _editing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final s = widget.existing;
    _url = TextEditingController(text: s?.url ?? '');
    _name = TextEditingController(text: s?.name ?? '');
    _localUrl = TextEditingController(text: s?.localUrl ?? '');
    _selfSigned = s?.allowSelfSigned ?? false;
    _showAdvanced = (s?.hasLocalUrl ?? false) || _selfSigned;
  }

  @override
  void dispose() {
    _url.dispose();
    _name.dispose();
    _localUrl.dispose();
    super.dispose();
  }

  String _defaultName() {
    final count = appStorage.servers.length;
    return count == 0 ? 'My home' : 'Home ${count + 1}';
  }

  Future<void> _connect() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    final url = Connection.normalizeUrl(_url.text);
    final local = _localUrl.text.trim().isEmpty
        ? null
        : Connection.normalizeUrl(_localUrl.text);

    setState(() => _busy = true);
    var result = await Connection.probe(url, allowSelfSigned: _selfSigned);
    if (!result.reachable) {
      // iOS fails the very first local request while it shows the
      // "Local Network" permission prompt - give it one more try.
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      result = await Connection.probe(url, allowSelfSigned: _selfSigned);
    }
    if (!result.isGood && local != null) {
      // The main address may only work from outside - try the local one.
      final localResult =
          await Connection.probe(local, allowSelfSigned: _selfSigned);
      if (localResult.isGood) {
        result = localResult;
      }
    }
    if (!mounted) {
      return;
    }
    setState(() => _busy = false);

    if (!result.isGood) {
      final saveAnyway = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Could not verify the controller'),
          content: Text(result.message ?? 'Unknown error.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Edit'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save anyway'),
            ),
          ],
        ),
      );
      if (saveAnyway != true || !mounted) {
        return;
      }
    }

    final server = HomeServer(
      id: widget.existing?.id ??
          DateTime.now().microsecondsSinceEpoch.toString(),
      name: _name.text.trim().isEmpty ? _defaultName() : _name.text.trim(),
      url: url,
      localUrl: local,
      allowSelfSigned: _selfSigned,
    );
    await appStorage.upsertServer(server);
    if (!mounted) {
      return;
    }
    if (_editing && await HaAuth.isSignedIn(server)) {
      if (mounted) {
        openServer(context, server);
      }
      return;
    }
    if (!mounted) {
      return;
    }
    Navigator.of(context).pushAndRemoveUntil(
      fadeRoute(LoginScreen(server: server)),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    const fieldStyle = TextStyle(color: Colors.white);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: const Color(0xFF07182B),
      ),
      child: Scaffold(
        backgroundColor: Brand.primary,
        extendBodyBehindAppBar: true,
        appBar: widget.isFirstRun
            ? null
            : AppBar(
                backgroundColor: Colors.transparent,
                foregroundColor: Colors.white,
                elevation: 0,
                title: Text(_editing ? 'Edit home' : 'Add home'),
              ),
        body: BrandBackground(
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Center(child: BrandMarkWhite(size: 84)),
                        const SizedBox(height: 18),
                        Text(
                          widget.isFirstRun
                              ? 'Welcome to ${Brand.appName}'
                              : (_editing ? 'Edit home' : 'Add a home'),
                          textAlign: TextAlign.center,
                          style: text.headlineSmall?.copyWith(
                              color: Colors.white, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Enter the address of your home controller.',
                          textAlign: TextAlign.center,
                          style:
                              text.bodyMedium?.copyWith(color: Colors.white70),
                        ),
                        const SizedBox(height: 28),
                        GlassCard(
                          child: AnimatedSize(
                            duration: const Duration(milliseconds: 250),
                            curve: Curves.easeOutCubic,
                            alignment: Alignment.topCenter,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                TextFormField(
                                  controller: _url,
                                  style: fieldStyle,
                                  cursorColor: Brand.accent,
                                  keyboardType: TextInputType.url,
                                  autocorrect: false,
                                  enableSuggestions: false,
                                  textInputAction: TextInputAction.next,
                                  decoration: brandInput(
                                    'Controller address',
                                    Icons.link_rounded,
                                    hint: 'http://192.168.1.10:8123',
                                  ),
                                  validator: (v) =>
                                      Connection.validate(v ?? ''),
                                ),
                                const SizedBox(height: 14),
                                TextFormField(
                                  controller: _name,
                                  style: fieldStyle,
                                  cursorColor: Brand.accent,
                                  textCapitalization: TextCapitalization.words,
                                  textInputAction: TextInputAction.done,
                                  onFieldSubmitted: (_) => _connect(),
                                  decoration: brandInput(
                                    'Name (optional)',
                                    Icons.home_outlined,
                                    hint: 'Home, Office, Beach house',
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: TextButton.icon(
                                    style: TextButton.styleFrom(
                                        foregroundColor: Colors.white70),
                                    onPressed: () => setState(
                                        () => _showAdvanced = !_showAdvanced),
                                    icon: Icon(_showAdvanced
                                        ? Icons.expand_less_rounded
                                        : Icons.expand_more_rounded),
                                    label: const Text('Advanced'),
                                  ),
                                ),
                                if (_showAdvanced) ...[
                                  TextFormField(
                                    controller: _localUrl,
                                    style: fieldStyle,
                                    cursorColor: Brand.accent,
                                    keyboardType: TextInputType.url,
                                    autocorrect: false,
                                    enableSuggestions: false,
                                    decoration: brandInput(
                                      'Local address (optional)',
                                      Icons.wifi_rounded,
                                      hint: 'Used automatically at home',
                                    ),
                                    validator: (v) => Connection.validate(
                                        v ?? '',
                                        required: false),
                                  ),
                                  const SizedBox(height: 6),
                                  SwitchListTile(
                                    contentPadding: EdgeInsets.zero,
                                    activeThumbColor: Brand.accent,
                                    title: const Text(
                                        'Trust self-signed certificate',
                                        style: TextStyle(color: Colors.white)),
                                    subtitle: const Text(
                                      'Only for controllers with their own HTTPS certificate',
                                      style: TextStyle(color: Colors.white60),
                                    ),
                                    value: _selfSigned,
                                    onChanged: (v) =>
                                        setState(() => _selfSigned = v),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 24),
                        BrandButton(
                          label: _editing ? 'Save' : 'Continue',
                          busyLabel: 'Connecting...',
                          busy: _busy,
                          onPressed: _connect,
                        ),
                        if (widget.isFirstRun) ...[
                          const SizedBox(height: 28),
                          Text(
                            '${Brand.company} · ${Brand.tagline}',
                            textAlign: TextAlign.center,
                            style:
                                text.bodySmall?.copyWith(color: Colors.white38),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
