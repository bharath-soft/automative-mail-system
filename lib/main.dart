import 'package:flutter/material.dart';

void main() => runApp(const AutomatedMailApp());

class MailItem {
  MailItem({
    required this.name,
    required this.email,
    required this.subject,
    required this.body,
    required this.time,
    this.read = false,
    this.starred = false,
    this.category = 'Primary',
  });

  final String name, email, subject, body, time, category;
  bool read, starred;
}

class ScheduledMail {
  ScheduledMail({required this.to, required this.subject, required this.when});
  final String to, subject, when;
}

class MailTemplate {
  MailTemplate(this.title, this.subject, this.body);
  final String title, subject, body;
}

class AutomatedMailApp extends StatefulWidget {
  const AutomatedMailApp({super.key});

  @override
  State<AutomatedMailApp> createState() => _AutomatedMailAppState();
}

class _AutomatedMailAppState extends State<AutomatedMailApp> {
  int index = 0;
  bool autoReplyEnabled = false;
  String autoReplyText =
      "Thank you for your email. I am currently unavailable and will respond soon.";
  final List<MailItem> inbox = [
    MailItem(name: 'Priya Sharma', email: 'priya@example.com',
        subject: 'Project review meeting', body: 'Hi, can we meet tomorrow to review the project progress?',
        time: '10:42 AM', category: 'Primary'),
    MailItem(name: 'College Office', email: 'office@example.edu',
        subject: 'Symposium registration update', body: 'The registration deadline has been extended. Please complete your registration.',
        time: '9:15 AM', category: 'Updates'),
    MailItem(name: 'Arun Kumar', email: 'arun@example.com',
        subject: 'Internship opportunity', body: 'Sharing the internship details for your reference.',
        time: 'Yesterday', category: 'Primary'),
    MailItem(name: 'GitHub', email: 'noreply@github.com',
        subject: 'Your weekly developer digest', body: 'Here are updates from repositories you follow.',
        time: 'Yesterday', category: 'Promotions'),
  ];
  final List<MailItem> sent = [];
  final List<ScheduledMail> scheduled = [];
  final List<String> reminders = [
    'Reply to project review email',
    'Follow up on internship application',
  ];
  final List<MailTemplate> templates = [
    MailTemplate('Internship application', 'Application for Internship',
        'Dear Sir/Madam,\n\nI am writing to express my interest in the internship opportunity. Please find my details attached.\n\nThank you.'),
    MailTemplate('Meeting request', 'Request for a Meeting',
        'Hello,\n\nI would like to request a meeting to discuss the following topic. Please let me know your availability.\n\nRegards,'),
    MailTemplate('Leave request', 'Leave Request',
        'Dear Sir/Madam,\n\nI kindly request leave for the mentioned date due to personal reasons.\n\nThank you.'),
  ];

  void refresh() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final pages = [
      DashboardPage(inbox: inbox, sent: sent, scheduled: scheduled, onNavigate: (i) => setState(() => index = i)),
      InboxPage(inbox: inbox, onChanged: refresh),
      ComposePage(templates: templates, onSend: (mail) { setState(() { sent.insert(0, mail); }); _snack('Email saved to Sent (demo mode)'); },
        onSchedule: (mail) { setState(() { scheduled.insert(0, mail); }); _snack('Email added to Scheduled (demo mode)'); }),
      SchedulePage(items: scheduled),
      AutomationPage(enabled: autoReplyEnabled, reply: autoReplyText,
        onEnabled: (v) => setState(() => autoReplyEnabled = v),
        onReplyChanged: (v) => setState(() => autoReplyText = v)),
      TemplatesPage(templates: templates, onUse: (t) => setState(() => index = 2)),
      RemindersPage(reminders: reminders, onChanged: refresh),
      SettingsPage(onAbout: () => showAboutDialog(context: context, applicationName: 'Automated Mail System', applicationVersion: '1.0.0 Prototype')),
    ];

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Automated Mail System',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1769AA), brightness: Brightness.light),
        scaffoldBackgroundColor: const Color(0xFFF5F8FC),
        appBarTheme: const AppBarTheme(backgroundColor: Color(0xFFF5F8FC), surfaceTintColor: Colors.transparent),
        inputDecorationTheme: InputDecorationTheme(
          filled: true, fillColor: Colors.white,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: Colors.blueGrey.shade50)),
        ),
      ),
      home: Scaffold(
        appBar: AppBar(
          title: Row(children: [
            Container(width: 34, height: 34, decoration: BoxDecoration(color: const Color(0xFF1769AA), borderRadius: BorderRadius.circular(11)),
              child: const Icon(Icons.mark_email_unread_rounded, color: Colors.white, size: 20)),
            const SizedBox(width: 10),
            const Text('AutoMail', style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: -.4)),
          ]),
          actions: [IconButton(onPressed: () => _snack('No new notifications'), icon: const Icon(Icons.notifications_none_rounded)), const SizedBox(width: 6)],
        ),
        body: IndexedStack(index: index, children: pages),
        floatingActionButton: index == 1 || index == 0
            ? FloatingActionButton.extended(onPressed: () => setState(() => index = 2),
                icon: const Icon(Icons.edit_rounded), label: const Text('Compose'))
            : null,
        bottomNavigationBar: NavigationBar(
          selectedIndex: index == 7 ? 4 : index,
          onDestinationSelected: (i) => setState(() => index = i == 4 ? 7 : i),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.grid_view_rounded), label: 'Home'),
            NavigationDestination(icon: Icon(Icons.inbox_rounded), label: 'Inbox'),
            NavigationDestination(icon: Icon(Icons.edit_note_rounded), label: 'Compose'),
            NavigationDestination(icon: Icon(Icons.schedule_rounded), label: 'Schedule'),
            NavigationDestination(icon: Icon(Icons.more_horiz_rounded), label: 'More'),
          ],
        ),
      ),
    );
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
  }
}

class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key, required this.inbox, required this.sent, required this.scheduled, required this.onNavigate});
  final List<MailItem> inbox, sent;
  final List<ScheduledMail> scheduled;
  final ValueChanged<int> onNavigate;

  @override
  Widget build(BuildContext context) {
    final unread = inbox.where((m) => !m.read).length;
    return ListView(padding: const EdgeInsets.fromLTRB(18, 8, 18, 24), children: [
      Container(padding: const EdgeInsets.all(22), decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xFF1769AA), Color(0xFF4796D7)]),
        borderRadius: BorderRadius.circular(24)),
        child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Good day 👋', style: TextStyle(color: Colors.white70, fontSize: 14)),
          SizedBox(height: 8),
          Text('Your email,\\nsimplified.', style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800, height: 1.15)),
          SizedBox(height: 10),
          Text('Manage messages and automate routine tasks from one place.', style: TextStyle(color: Colors.white, height: 1.4)),
        ])),
      const SizedBox(height: 20),
      const SectionTitle('Overview'),
      Row(children: [
        Expanded(child: StatCard(label: 'Inbox', value: '${inbox.length}', icon: Icons.inbox_outlined, color: const Color(0xFF1769AA))),
        const SizedBox(width: 10),
        Expanded(child: StatCard(label: 'Unread', value: '$unread', icon: Icons.mark_email_unread_outlined, color: const Color(0xFFE69B32))),
        const SizedBox(width: 10),
        Expanded(child: StatCard(label: 'Scheduled', value: '${scheduled.length}', icon: Icons.schedule, color: const Color(0xFF269A78))),
      ]),
      const SizedBox(height: 22),
      const SectionTitle('Quick actions'),
      GridView.count(crossAxisCount: 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
        crossAxisSpacing: 12, mainAxisSpacing: 12, childAspectRatio: 2.15,
        children: [
          QuickAction(icon: Icons.edit_rounded, title: 'Compose email', onTap: () => onNavigate(2)),
          QuickAction(icon: Icons.schedule_rounded, title: 'Schedule email', onTap: () => onNavigate(3)),
          QuickAction(icon: Icons.auto_awesome_rounded, title: 'Auto reply', onTap: () => onNavigate(4)),
          QuickAction(icon: Icons.description_outlined, title: 'Templates', onTap: () => onNavigate(5)),
          QuickAction(icon: Icons.notifications_active_outlined, title: 'Reminders', onTap: () => onNavigate(6)),
          QuickAction(icon: Icons.settings_outlined, title: 'Settings', onTap: () => onNavigate(7)),
        ]),
      const SizedBox(height: 22),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        const SectionTitle('Recent messages'),
        TextButton(onPressed: () => onNavigate(1), child: const Text('View all')),
      ]),
      ...inbox.take(3).map((m) => MailTile(mail: m, onTap: () => onNavigate(1))),
      const SizedBox(height: 8),
      Container(padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: const Color(0xFFEAF3FB), borderRadius: BorderRadius.circular(16)),
        child: const Row(children: [
          Icon(Icons.info_outline, color: Color(0xFF1769AA)),
          SizedBox(width: 10),
          Expanded(child: Text('Prototype mode: email actions are stored locally and are not delivered.', style: TextStyle(fontSize: 12, color: Color(0xFF31536F)))),
        ])),
    ]);
  }
}

class InboxPage extends StatefulWidget {
  const InboxPage({super.key, required this.inbox, required this.onChanged});
  final List<MailItem> inbox;
  final VoidCallback onChanged;
  @override
  State<InboxPage> createState() => _InboxPageState();
}
class _InboxPageState extends State<InboxPage> {
  String filter = 'All';
  String query = '';
  @override
  Widget build(BuildContext context) {
    final items = widget.inbox.where((m) =>
      (filter == 'All' || (filter == 'Unread' && !m.read) || (filter == 'Starred' && m.starred)) &&
      ('${m.name} ${m.subject} ${m.email}'.toLowerCase().contains(query.toLowerCase()))).toList();
    return Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(18, 8, 18, 10), child: TextField(
        onChanged: (v) => setState(() => query = v),
        decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search emails'))),
      SingleChildScrollView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 18),
        child: Row(children: ['All', 'Unread', 'Starred'].map((f) => Padding(padding: const EdgeInsets.only(right: 8),
          child: ChoiceChip(label: Text(f), selected: filter == f, onSelected: (_) => setState(() => filter = f)))).toList())),
      Expanded(child: items.isEmpty
        ? const EmptyState(icon: Icons.inbox_outlined, title: 'No emails found', subtitle: 'Try another search or filter.')
        : ListView.builder(padding: const EdgeInsets.fromLTRB(18, 12, 18, 20), itemCount: items.length,
          itemBuilder: (context, i) => MailTile(mail: items[i], onTap: () {
            setState(() => items[i].read = true);
            widget.onChanged();
            Navigator.push(context, MaterialPageRoute(builder: (_) => MailDetailPage(mail: items[i])));
          }, onStar: () { setState(() => items[i].starred = !items[i].starred); widget.onChanged(); }))),
    ]);
  }
}

class MailDetailPage extends StatelessWidget {
  const MailDetailPage({super.key, required this.mail});
  final MailItem mail;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Email details')),
    body: Padding(padding: const EdgeInsets.all(20), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(mail.subject, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
      const SizedBox(height: 18),
      ListTile(contentPadding: EdgeInsets.zero, leading: CircleAvatar(child: Text(mail.name[0])),
        title: Text(mail.name, style: const TextStyle(fontWeight: FontWeight.w700)), subtitle: Text(mail.email), trailing: Text(mail.time, style: const TextStyle(fontSize: 11))),
      const Divider(height: 28),
      Text(mail.body, style: const TextStyle(fontSize: 16, height: 1.6)),
      const Spacer(),
      SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: () => Navigator.pop(context),
        icon: const Icon(Icons.reply), label: const Text('Back to inbox'))),
    ])),
  );
}

class ComposePage extends StatefulWidget {
  const ComposePage({super.key, required this.templates, required this.onSend, required this.onSchedule});
  final List<MailTemplate> templates;
  final ValueChanged<MailItem> onSend;
  final ValueChanged<ScheduledMail> onSchedule;
  @override
  State<ComposePage> createState() => _ComposePageState();
}
class _ComposePageState extends State<ComposePage> {
  final to = TextEditingController(), subject = TextEditingController(), body = TextEditingController();
  bool validEmail(String s) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(s.trim());
  @override
  void dispose() { to.dispose(); subject.dispose(); body.dispose(); super.dispose(); }
  void send() {
    if (!validEmail(to.text) || subject.text.trim().isEmpty || body.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a valid recipient, subject and message.')));
      return;
    }
    widget.onSend(MailItem(name: to.text.split('@').first, email: to.text, subject: subject.text,
      body: body.text, time: 'Just now', read: true, category: 'Sent'));
    to.clear(); subject.clear(); body.clear();
  }
  Future<void> schedule() async {
    if (!validEmail(to.text) || subject.text.trim().isEmpty || body.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a valid recipient, subject and message first.')));
      return;
    }
    final date = await showDatePicker(context: context, firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 365)), initialDate: DateTime.now());
    if (!mounted || date == null) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.now());
    if (!mounted || time == null) return;
    widget.onSchedule(ScheduledMail(to: to.text, subject: subject.text,
      when: '${date.day}/${date.month}/${date.year} at ${time.format(context)}'));
    to.clear(); subject.clear(); body.clear();
  }
  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.fromLTRB(18, 8, 18, 24), children: [
    const SectionTitle('New message'),
    const SizedBox(height: 12),
    TextField(controller: to, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'To', prefixIcon: Icon(Icons.person_outline))),
    const SizedBox(height: 12),
    TextField(controller: subject, decoration: const InputDecoration(labelText: 'Subject', prefixIcon: Icon(Icons.subject))),
    const SizedBox(height: 12),
    TextField(controller: body, minLines: 8, maxLines: 14, decoration: const InputDecoration(labelText: 'Write your message', alignLabelWithHint: true)),
    const SizedBox(height: 14),
    const Text('Start with a template', style: TextStyle(fontWeight: FontWeight.w700)),
    const SizedBox(height: 8),
    Wrap(spacing: 8, children: widget.templates.map((t) => ActionChip(label: Text(t.title), onPressed: () {
      subject.text = t.subject; body.text = t.body;
    })).toList()),
    const SizedBox(height: 20),
    FilledButton.icon(onPressed: send, icon: const Icon(Icons.send_rounded), label: const Text('Send (demo)')),
    const SizedBox(height: 10),
    OutlinedButton.icon(onPressed: schedule, icon: const Icon(Icons.schedule), label: const Text('Schedule email')),
    const SizedBox(height: 12),
    const Text('Demo only: messages are saved inside this running prototype. No external email is sent.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.blueGrey)),
  ]);
}

class SchedulePage extends StatelessWidget {
  const SchedulePage({super.key, required this.items});
  final List<ScheduledMail> items;
  @override
  Widget build(BuildContext context) => items.isEmpty
    ? const EmptyState(icon: Icons.schedule_outlined, title: 'No scheduled emails', subtitle: 'Compose an email and choose a delivery time.')
    : ListView(padding: const EdgeInsets.all(18), children: [
      const SectionTitle('Scheduled emails'),
      const SizedBox(height: 12),
      ...items.map((m) => CardTile(icon: Icons.schedule, title: m.subject, subtitle: '${m.to}\\n${m.when}', tag: 'Queued')),
    ]);
}

class AutomationPage extends StatelessWidget {
  const AutomationPage({super.key, required this.enabled, required this.reply, required this.onEnabled, required this.onReplyChanged});
  final bool enabled;
  final String reply;
  final ValueChanged<bool> onEnabled;
  final ValueChanged<String> onReplyChanged;
  @override
  Widget build(BuildContext context) {
    final controller = TextEditingController(text: reply);
    return ListView(padding: const EdgeInsets.all(18), children: [
      const SectionTitle('Automatic reply'),
      const SizedBox(height: 8),
      const Text('Set a reply message that can be used when you are away. Provider-side activation is not connected in this prototype.', style: TextStyle(color: Colors.blueGrey, height: 1.4)),
      const SizedBox(height: 18),
      Card(child: SwitchListTile(value: enabled, onChanged: onEnabled, title: const Text('Enable auto reply', style: TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(enabled ? 'Enabled in prototype settings' : 'Currently turned off'), secondary: const Icon(Icons.auto_awesome_outlined))),
      const SizedBox(height: 16),
      const Text('Reply message', style: TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      TextField(controller: controller, minLines: 5, maxLines: 8, decoration: const InputDecoration(hintText: 'Type your automatic reply...')),
      const SizedBox(height: 12),
      FilledButton(onPressed: () { onReplyChanged(controller.text); ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Auto-reply message saved locally.'))); },
        child: const Text('Save reply message')),
      const SizedBox(height: 18),
      const CardTile(icon: Icons.rule, title: 'Automation rules', subtitle: 'Future integration: sender filters, date ranges and out-of-office rules.', tag: 'Planned'),
    ]);
  }
}

class TemplatesPage extends StatelessWidget {
  const TemplatesPage({super.key, required this.templates, required this.onUse});
  final List<MailTemplate> templates;
  final ValueChanged<MailTemplate> onUse;
  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(18), children: [
    const SectionTitle('Email templates'),
    const SizedBox(height: 6),
    const Text('Choose a reusable message format for common tasks.', style: TextStyle(color: Colors.blueGrey)),
    const SizedBox(height: 14),
    ...templates.map((t) => Card(
      child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(t.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        const SizedBox(height: 5),
        Text(t.subject, style: const TextStyle(color: Color(0xFF1769AA))),
        const SizedBox(height: 8),
        Text(t.body, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.blueGrey)),
        Align(alignment: Alignment.centerRight, child: TextButton.icon(onPressed: () {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('"${t.title}" selected. Open Compose to use templates.')));
          onUse(t);
        }, icon: const Icon(Icons.edit_outlined), label: const Text('Use template'))),
      ])),
    )),
  ]);
}

class RemindersPage extends StatefulWidget {
  const RemindersPage({super.key, required this.reminders, required this.onChanged});
  final List<String> reminders;
  final VoidCallback onChanged;
  @override
  State<RemindersPage> createState() => _RemindersPageState();
}
class _RemindersPageState extends State<RemindersPage> {
  final controller = TextEditingController();
  @override
  void dispose() { controller.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(18), children: [
    const SectionTitle('Follow-up reminders'),
    const SizedBox(height: 8),
    const Text('Keep track of messages that need your attention.', style: TextStyle(color: Colors.blueGrey)),
    const SizedBox(height: 14),
    Row(children: [
      Expanded(child: TextField(controller: controller, decoration: const InputDecoration(hintText: 'Add a reminder'))),
      const SizedBox(width: 8),
      IconButton.filled(onPressed: () {
        if (controller.text.trim().isEmpty) return;
        setState(() { widget.reminders.add(controller.text.trim()); controller.clear(); });
        widget.onChanged();
      }, icon: const Icon(Icons.add)),
    ]),
    const SizedBox(height: 12),
    if (widget.reminders.isEmpty) const EmptyState(icon: Icons.task_alt, title: 'All caught up', subtitle: 'No pending reminders.'),
    ...widget.reminders.asMap().entries.map((entry) => Card(
      child: ListTile(leading: const Icon(Icons.notifications_active_outlined, color: Color(0xFF1769AA)),
        title: Text(entry.value), trailing: IconButton(icon: const Icon(Icons.check_circle_outline), onPressed: () {
          setState(() => widget.reminders.removeAt(entry.key)); widget.onChanged();
        }, tooltip: 'Mark complete')),
    )),
  ]);
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.onAbout});
  final VoidCallback onAbout;
  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(18), children: [
    const SectionTitle('More & settings'),
    const SizedBox(height: 12),
const CardTile(
  icon: Icons.account_circle_outlined,
  title: 'Account',
  subtitle: 'Demo user · Not connected to an email provider',
  tag: 'Demo',
),

const CardTile(
  icon: Icons.security_outlined,
  title: 'Privacy & security',
  subtitle: 'OAuth and secure token storage required for live integration',
  tag: 'Secure',
),

const CardTile(
  icon: Icons.notifications_outlined,
  title: 'Notifications',
  subtitle: 'Local prototype notifications are not configured',
  tag: 'Local',
),
    Card(child: ListTile(leading: const Icon(Icons.info_outline), title: const Text('About this prototype'), trailing: const Icon(Icons.chevron_right), onTap: onAbout)),
    const SizedBox(height: 14),
    const Text('Automated Mail System · Flutter prototype v1.0', textAlign: TextAlign.center, style: TextStyle(color: Colors.blueGrey, fontSize: 12)),
  ]);
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key});
  final String title;
  @override
  Widget build(BuildContext context) => Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -.3));
}

class StatCard extends StatelessWidget {
  const StatCard({super.key, required this.label, required this.value, required this.icon, required this.color});
  final String label, value;
  final IconData icon;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(padding: const EdgeInsets.all(13), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, color: color, size: 20), const SizedBox(height: 10),
      Text(value, style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800)),
      Text(label, style: const TextStyle(fontSize: 11, color: Colors.blueGrey)),
    ]));
}

class QuickAction extends StatelessWidget {
  const QuickAction({super.key, required this.icon, required this.title, required this.onTap});
  final IconData icon;
  final String title;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(color: Colors.white, borderRadius: BorderRadius.circular(16),
    child: InkWell(borderRadius: BorderRadius.circular(16), onTap: onTap,
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Row(children: [
        Icon(icon, color: const Color(0xFF1769AA), size: 21), const SizedBox(width: 9),
        Expanded(child: Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700))),
      ]))));
}

class MailTile extends StatelessWidget {
  const MailTile({super.key, required this.mail, required this.onTap, this.onStar});
  final MailItem mail;
  final VoidCallback onTap;
  final VoidCallback? onStar;
  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 9),
    child: ListTile(onTap: onTap, contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      leading: CircleAvatar(backgroundColor: const Color(0xFFE4F0FA), child: Text(mail.name[0].toUpperCase(), style: const TextStyle(color: Color(0xFF1769AA), fontWeight: FontWeight.w800))),
      title: Row(children: [
        Expanded(child: Text(mail.name, style: TextStyle(fontWeight: mail.read ? FontWeight.w500 : FontWeight.w800))),
        Text(mail.time, style: const TextStyle(fontSize: 10, color: Colors.blueGrey)),
      ]),
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: 3),
        Text(mail.subject, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: mail.read ? FontWeight.w400 : FontWeight.w700)),
        Text(mail.body, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Colors.blueGrey)),
      ]),
      trailing: onStar == null ? null : IconButton(onPressed: onStar, icon: Icon(mail.starred ? Icons.star : Icons.star_border, color: mail.starred ? Colors.amber : Colors.blueGrey)),
    ));
}

class CardTile extends StatelessWidget {
  const CardTile({super.key, required this.icon, required this.title, required this.subtitle, required this.tag});
  final IconData icon;
  final String title, subtitle, tag;
  @override
  Widget build(BuildContext context) => Card(child: ListTile(
    leading: CircleAvatar(backgroundColor: const Color(0xFFEAF3FB), child: Icon(icon, color: const Color(0xFF1769AA))),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
    subtitle: Text(subtitle),
    trailing: Text(tag, style: const TextStyle(fontSize: 10, color: Color(0xFF1769AA), fontWeight: FontWeight.w700)),
  ));
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.subtitle});
  final IconData icon;
  final String title, subtitle;
  @override
  Widget build(BuildContext context) => Center(child: Padding(padding: const EdgeInsets.all(28), child: Column(mainAxisSize: MainAxisSize.min, children: [
    Icon(icon, size: 54, color: const Color(0xFF8AA9C2)),
    const SizedBox(height: 12),
    Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
    const SizedBox(height: 5),
    Text(subtitle, textAlign: TextAlign.center, style: const TextStyle(color: Colors.blueGrey)),
  ])));
}
