
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// Put your own values here (publishable key only, never the secret key)
const projectUrl = 'https://jocjezrhydkzgqgzwyss.supabase.co';
const publishableKey = 'sb_publishable_RBID2jq3ovNZpf93L9vSAQ_bGrAxdVj';

SupabaseClient get db => Supabase.instance.client;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: projectUrl, publishableKey: publishableKey);
  runApp(MaterialApp(
    title: 'TrekFeed',
    theme: ThemeData(colorSchemeSeed: const Color(0xFF1F4D3A)),
    // Shows login or feed depending on whether someone is signed in
    builder: (context, child) => child!,
    home: StreamBuilder<AuthState>(
      stream: db.auth.onAuthStateChange,
      builder: (context, _) =>
          db.auth.currentSession == null ? const LoginPage() : const FeedPage(),
    ),
  ));
}

void show(BuildContext context, String text) {
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final email = TextEditingController();
  final password = TextEditingController();

  Future<void> submit(bool signUp) async {
    try {
      if (signUp) {
        final result = await db.auth
            .signUp(email: email.text.trim(), password: password.text);
        if (result.session == null && mounted) {
          show(context, 'Check your email to confirm, then log in.');
        }
      } else {
        await db.auth.signInWithPassword(
            email: email.text.trim(), password: password.text);
      }
    } catch (e) {
      if (mounted) show(context, '$e');
    }
  }

  Future<void> guest() async {
    try {
      await db.auth.signInAnonymously();
    } catch (e) {
      if (mounted) show(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('TrekFeed')),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          TextField(
              controller: email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Email')),
          TextField(
              controller: password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Password')),
          const SizedBox(height: 20),
          FilledButton(onPressed: () => submit(false), child: const Text('Log in')),
          TextButton(onPressed: () => submit(true), child: const Text('Sign up')),
          OutlinedButton(onPressed: guest, child: const Text('Continue as guest')),
        ]),
      );
}

class FeedPage extends StatefulWidget {
  const FeedPage({super.key});
  @override
  State<FeedPage> createState() => _FeedPageState();
}

class _FeedPageState extends State<FeedPage> {
  late Future<List<Map<String, dynamic>>> posts = load();

  Future<List<Map<String, dynamic>>> load() => db
      .from('posts')
      .select('story, treks(trek_date, distance_km, gain_m, profiles(name))')
      .order('created_at', ascending: false)
      .limit(50);

  bool get isGuest => db.auth.currentUser?.isAnonymous ?? false;

  void reload() => setState(() {
        posts = load();
      });

  Future<void> editName() async {
    final name = TextEditingController();
    final save = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Your name'),
        content: TextField(controller: name, autofocus: true),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save')),
        ],
      ),
    );
    if (save != true || name.text.trim().isEmpty) return;
    try {
      await db
          .from('profiles')
          .update({'name': name.text.trim()}).eq('id', db.auth.currentUser!.id);
      reload();
    } catch (e) {
      if (mounted) show(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('TrekFeed'), actions: [
          if (!isGuest) IconButton(onPressed: editName, icon: const Icon(Icons.person), tooltip: 'Name'),
          IconButton(onPressed: reload, icon: const Icon(Icons.refresh), tooltip: 'Refresh'),
          IconButton(onPressed: () => db.auth.signOut(), icon: const Icon(Icons.logout), tooltip: 'Log out'),
        ]),
        floatingActionButton: isGuest ? null : FloatingActionButton.extended(
          icon: const Icon(Icons.add),
          label: const Text('Log a trek'),
          onPressed: () async {
            await Navigator.push(
                context, MaterialPageRoute(builder: (_) => const NewTrekPage()));
            reload();
          },
        ),
        body: FutureBuilder<List<Map<String, dynamic>>>(
          future: posts,
          builder: (context, snapshot) {
            if (snapshot.hasError) return Center(child: Text('${snapshot.error}'));
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.data!.isEmpty) {
              return const Center(child: Text('No treks yet'));
            }
            return ListView(children: [
              for (final post in snapshot.data!)
                Card(
                  margin: const EdgeInsets.all(8),
                  child: ListTile(
                    title: Text('${post['treks']['profiles']['name']}'),
                    subtitle: Text(
                        '${post['story']}\n${post['treks']['trek_date']}  '
                        '${post['treks']['distance_km'] ?? '-'} km  '
                        '${post['treks']['gain_m'] ?? '-'} m gain'),
                  ),
                ),
            ]);
          },
        ),
      );
}

class NewTrekPage extends StatefulWidget {
  const NewTrekPage({super.key});
  @override
  State<NewTrekPage> createState() => _NewTrekPageState();
}

class _NewTrekPageState extends State<NewTrekPage> {
  final peak = TextEditingController();
  final distance = TextEditingController();
  final gain = TextEditingController();
  final story = TextEditingController();
  String visibility = 'followers';
  bool busy = false;

  Future<void> publish() async {
    if (peak.text.trim().isEmpty) {
      show(context, 'Enter the peak or trail name');
      return;
    }
    setState(() => busy = true);
    try {
      final trek = await db
          .from('treks')
          .insert({
            'distance_km': double.tryParse(distance.text),
            'gain_m': int.tryParse(gain.text),
            'visibility': visibility,
          })
          .select('id')
          .single();
      try {
        await db.from('posts').insert({
          'trek_id': trek['id'],
          'story': '${peak.text.trim()}\n${story.text.trim()}',
        });
      } catch (_) {
        await db.from('treks').delete().eq('id', trek['id']);
        rethrow;
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        show(context, '$e');
        setState(() => busy = false);
      }
    }
  }

  Widget field(TextEditingController c, String label, {int lines = 1}) =>
      TextField(
          controller: c,
          maxLines: lines,
          decoration: InputDecoration(labelText: label));

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Log a trek')),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          field(peak, 'Peak or trail name'),
          field(distance, 'Distance (km)'),
          field(gain, 'Elevation gain (m)'),
          field(story, 'Your experience', lines: 4),
          DropdownButtonFormField<String>(
            initialValue: visibility,
            decoration: const InputDecoration(labelText: 'Who can see it'),
            items: const [
              DropdownMenuItem(value: 'public', child: Text('Everyone')),
              DropdownMenuItem(value: 'followers', child: Text('Followers')),
              DropdownMenuItem(value: 'private', child: Text('Only me')),
            ],
            onChanged: (value) => visibility = value!,
          ),
          const SizedBox(height: 20),
          FilledButton(
              onPressed: busy ? null : publish, child: const Text('Publish')),
        ]),
      );
}