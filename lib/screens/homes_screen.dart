import 'package:material_ui/material_ui.dart';

import '../app_routes.dart';
import '../brand.dart';
import '../models/home_server.dart';
import '../theme.dart';
import '../widgets/brand_background.dart';
import '../services/phone_link.dart';
import '../services/storage.dart';
import '../services/alert_service.dart';
import 'add_server_screen.dart';

/// List of saved homes: open, edit, remove, add.
class HomesScreen extends StatefulWidget {
  const HomesScreen({super.key});

  @override
  State<HomesScreen> createState() => _HomesScreenState();
}

class _HomesScreenState extends State<HomesScreen> {
  Future<void> _add() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const AddServerScreen()),
    );
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _edit(HomeServer s) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => AddServerScreen(existing: s)),
    );
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _remove(HomeServer s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove ${s.name}?'),
        content: const Text(
          'The home is removed from this app only. Nothing changes on the controller.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok != true) {
      return;
    }
    final wasCurrent = appStorage.lastServerId == s.id;
    await appStorage.removeServer(s.id);
    await PhoneLink.forget(s);
    if (wasCurrent) {
      await AlertService.stop();
    }
    if (!mounted) {
      return;
    }
    final remaining = appStorage.servers;
    if (remaining.isEmpty) {
      openFirstRun(context);
    } else if (wasCurrent) {
      openServer(context, remaining.first);
    } else {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final servers = appStorage.servers;
    final currentId = appStorage.lastServerId;

    return BrandBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('My homes')),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _add,
          icon: const Icon(Icons.add_rounded),
          label: const Text('Add home',
              style: TextStyle(fontWeight: FontWeight.w700)),
        ),
        body: ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
          itemCount: servers.length,
          separatorBuilder: (_, index) => const SizedBox(height: 12),
          itemBuilder: (context, i) {
            final s = servers[i];
            final isCurrent = s.id == currentId;
            return AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(22),
                gradient: isCurrent
                    ? LinearGradient(
                        colors: [
                          Brand.accent.withValues(alpha: 0.26),
                          Brand.accent.withValues(alpha: 0.08),
                        ],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      )
                    : null,
                color: isCurrent ? null : Colors.white.withValues(alpha: 0.06),
                border: Border.all(
                  color: isCurrent
                      ? Brand.accent.withValues(alpha: 0.4)
                      : Colors.white.withValues(alpha: 0.08),
                ),
              ),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(22),
                  onTap: () => openServer(context, s),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 4, 14),
                    child: Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: isCurrent
                                ? Brand.accent
                                : Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(15),
                          ),
                          child: Icon(
                            Icons.home_rounded,
                            color:
                                isCurrent ? BrandColors.onAccent : Colors.white,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                s.name,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                [
                                  s.url,
                                  if (s.hasLocalUrl) 'Local: ${s.localUrl}'
                                ].join('\n'),
                                style: const TextStyle(
                                    color: Colors.white60, fontSize: 13),
                              ),
                            ],
                          ),
                        ),
                        if (isCurrent)
                          const Padding(
                            padding: EdgeInsets.only(left: 6),
                            child: Icon(Icons.check_circle_rounded,
                                color: Brand.accent),
                          ),
                        PopupMenuButton<String>(
                          iconColor: Colors.white70,
                          onSelected: (value) {
                            if (value == 'edit') {
                              _edit(s);
                            } else if (value == 'remove') {
                              _remove(s);
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 'edit', child: Text('Edit')),
                            PopupMenuItem(
                                value: 'remove', child: Text('Remove')),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
