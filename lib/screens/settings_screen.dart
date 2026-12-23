import 'package:flutter/material.dart';

import '../data/event_repository.dart';
import '../data/holiday_repository.dart';
import '../data/settings_repository.dart';
import '../sync/sync_service.dart';
import '../theme/tokens.dart';
import '../widgets/settings_rows.dart';
import 'holidays_screen.dart';
import 'sync_screen.dart';

class SettingsScreen extends StatefulWidget {
  final EventRepository repo;
  final SettingsRepository settings;
  final HolidayRepository holidays;
  final SyncService sync;

  const SettingsScreen({
    super.key,
    required this.repo,
    required this.settings,
    required this.holidays,
    required this.sync,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  SettingsRepository get s => widget.settings;

  @override
  Widget build(BuildContext context) {
    final c = context.c;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: ListView(
          children: [
            sectionLabel(c, 'Appearance'),
            cycleRow<ThemeMode>(
              c,
              title: 'Theme',
              value: s.themeMode,
              options: const {
                ThemeMode.system: 'System',
                ThemeMode.light: 'Light',
                ThemeMode.dark: 'Dark',
              },
              onChanged: (value) async {
                await s.setThemeMode(value);
                if (mounted) setState(() {});
              },
            ),
            sectionLabel(c, 'Calendar'),
            pairRow<bool>(
              c,
              title: 'Week starts on',
              value: s.weekStartsMonday,
              options: const {false: 'Sunday', true: 'Monday'},
              onChanged: (value) async {
                await s.setWeekStartsMonday(value);
                if (mounted) setState(() {});
              },
            ),
            pairRow<bool>(
              c,
              title: 'Months',
              subtitle: s.continuousMonths
                  ? 'Weeks scroll on without breaks'
                  : 'One month at a time',
              value: s.continuousMonths,
              options: const {true: 'Continuous', false: 'Paged'},
              onChanged: (value) async {
                await s.setContinuousMonths(value);
                if (mounted) setState(() {});
              },
            ),
            // Direction only means something when a gesture turns a page;
            // continuous scrolling simply follows the finger or wheel.
            if (!s.continuousMonths)
              pairRow<bool>(
                c,
                title: 'Paging direction',
                subtitle: s.reverseMonthScroll
                    ? 'Scroll up or swipe right for the next month'
                    : 'Scroll down or swipe left for the next month',
                value: s.reverseMonthScroll,
                options: const {false: 'Standard', true: 'Reversed'},
                onChanged: (value) async {
                  await s.setReverseMonthScroll(value);
                  if (mounted) setState(() {});
                },
              ),
            switchRow(
              c,
              title: 'Colour Saturdays and Sundays',
              value: s.colourWeekends,
              onChanged: (value) async {
                await s.setColourWeekends(value);
                if (mounted) setState(() {});
              },
            ),
            cycleRow<bool?>(
              c,
              title: 'Time format',
              value: s.use24HourTime,
              options: const {
                null: 'System',
                true: '24-hour',
                false: '12-hour',
              },
              onChanged: (value) async {
                await s.setUse24HourTime(value);
                if (mounted) setState(() {});
              },
            ),
            tapRow(
              c,
              title: 'Holidays',
              value: switch (widget.holidays.enabledRegions.length +
                  widget.holidays.imported.length) {
                0 => 'None',
                final n => '$n on',
              },
              onTap: () async {
                await Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => HolidaysScreen(holidays: widget.holidays),
                ));
                if (mounted) setState(() {});
              },
            ),
            sectionLabel(c, 'Sync'),
            tapRow(
              c,
              title: 'This device is called',
              value: s.deviceName,
              onTap: _editDeviceName,
            ),
            tapRow(
              c,
              // The same name as the screen it opens.
              title: 'Sync',
              value: '',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => SyncScreen(
                    repo: widget.repo,
                    settings: s,
                    sync: widget.sync,
                  ),
                ),
              ),
            ),
            switchRow(
              c,
              title: 'Automatic sync',
              value: s.autoSync,
              onChanged: (value) async {
                await s.setAutoSync(value);
                if (mounted) setState(() {});
              },
            ),
            sectionLabel(c, 'About'),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  Insets.md, Insets.sm, Insets.md, Insets.xl),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // The asterisk marks a reconstructed word, never attested
                  // in writing. Only here: the main header stays bare.
                  Text(
                    '*kl̥h₁yéti',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      color: c.ink,
                    ),
                  ),
                  const SizedBox(height: Insets.md),
                  Text(
                    'Free software under the GNU General Public License, '
                    'version 3 or later.\n'
                    'github.com/inoihprojects/klhyeti',
                    style: TextStyle(fontSize: 13, color: c.ink2, height: 1.4),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editDeviceName() async {
    final controller = TextEditingController(text: s.deviceName);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Name this device'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'My phone'),
          onSubmitted: (value) => Navigator.of(context).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null) return;
    await s.setDeviceName(name);
    if (mounted) setState(() {});
  }
}
